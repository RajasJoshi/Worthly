package io.github.rajasjoshi.worthly

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream

/**
 * Hands an update that the app downloaded and checked to Android's own
 * installer. Android checks that the update is signed with the same key
 * as the installed app, and refuses it otherwise.
 *
 * The Dart side calls "canInstall", "install", "metered" and "downloadAhead"
 * on [CHANNEL]. What the installer reports later comes back as
 * "installOutcome".
 */
class UpdateInstaller(private val activity: Activity, private val channel: MethodChannel) {
    init {
        current = this
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "canInstall" -> result.success(SelfInstall.allowed(activity))
                "install" -> install(call.arguments as? String, result)
                "metered" -> result.success(metered())
                "downloadAhead" -> {
                    AutoUpdates.setEnabled(activity, call.arguments == true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun detach() {
        channel.setMethodCallHandler(null)
        if (current === this) current = null
    }

    /** Whether the network in use may cost money, such as mobile data. */
    private fun metered(): Boolean =
        activity.getSystemService(ConnectivityManager::class.java)
            ?.isActiveNetworkMetered ?: true

    private fun install(path: String?, result: MethodChannel.Result) {
        val apk = path?.let(::File)
        // Only a file in the app's own cache, where the Dart side saves the
        // checked download.
        if (apk == null || !SelfInstall.inCache(activity, apk)) {
            result.error("bad_file", "The update file is missing.", null)
            return
        }
        if (!SelfInstall.allowed(activity)) {
            activity.startActivity(
                Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${activity.packageName}"),
                ),
            )
            result.success("needsPermission")
            return
        }
        AutoUpdates.installing(
            activity,
            apk.name.removePrefix("worthly-v").removeSuffix("-android.apk"),
        )
        val main = Handler(Looper.getMainLooper())
        // Copying the APK into the session can take a moment, so it runs
        // off the main thread.
        Thread {
            try {
                SelfInstall.commit(activity, apk)
                main.post { result.success("started") }
            } catch (e: Exception) {
                main.post { result.error("install_failed", e.message, null) }
            }
        }.start()
    }

    internal fun report(outcome: String) {
        channel.invokeMethod("installOutcome", outcome)
    }

    companion object {
        const val CHANNEL = "io.github.rajasjoshi.worthly/updates"

        /** The installer of the running activity, to send outcomes to. */
        internal var current: UpdateInstaller? = null
    }
}

/** Installs a checked update of Worthly over itself. */
object SelfInstall {
    /** Android 8 and later ask the user to let each app install apps. */
    fun allowed(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            context.packageManager.canRequestPackageInstalls()

    fun inCache(context: Context, apk: File): Boolean =
        apk.isFile &&
            apk.canonicalPath.startsWith(context.cacheDir.canonicalPath + File.separator)

    /**
     * Starts the install through Android's standard update confirmation:
     * Android answers that the user has to confirm, [UpdateStatusReceiver]
     * opens the system's "update this app?" dialog, and Android installs
     * only once the user taps Update there.
     */
    fun commit(context: Context, apk: File) {
        val installer = context.packageManager.packageInstaller
        // A session left from an earlier try would only take space.
        for (old in installer.mySessions) {
            runCatching { installer.abandonSession(old.sessionId) }
        }
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(context.packageName)
        params.setSize(apk.length())
        // Always Android's own dialog, even where it could be skipped.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_REQUIRED)
        }
        val id = installer.createSession(params)
        installer.openSession(id).use { session ->
            FileInputStream(apk).use { input ->
                session.openWrite("worthly.apk", 0, apk.length()).use { out ->
                    input.copyTo(out)
                    session.fsync(out)
                }
            }
            // The installer fills in the result, so the intent must be
            // mutable on Android 12 and later. It names its receiver, so
            // only this app gets it.
            val intent = Intent(context, UpdateStatusReceiver::class.java)
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
            val pending = PendingIntent.getBroadcast(context, id, intent, flags)
            session.commit(pending.intentSender)
        }
    }
}

/** Receives what Android's installer reports for an update. */
class UpdateStatusReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                // Android shows its prompt only while Worthly is on screen.
                // If the user left in the meantime, a notification brings
                // them back to finish.
                if (!AppVisibility.onScreen) {
                    AutoUpdates.installNeedsYou(context)
                    return
                }
                val confirm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_INTENT)
                }
                if (confirm == null) {
                    UpdateInstaller.current?.report("failed")
                    return
                }
                confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(confirm)
            }
            // On success Android replaces the app, so nothing is left to do.
            PackageInstaller.STATUS_SUCCESS -> Unit
            else -> {
                AutoUpdates.installFailed(context)
                UpdateInstaller.current?.report(outcomeName(status))
            }
        }
    }

    private fun outcomeName(status: Int): String = when (status) {
        PackageInstaller.STATUS_FAILURE_ABORTED -> "cancelled"
        PackageInstaller.STATUS_FAILURE_CONFLICT -> "conflict"
        PackageInstaller.STATUS_FAILURE_STORAGE -> "storage"
        PackageInstaller.STATUS_FAILURE_INCOMPATIBLE -> "incompatible"
        PackageInstaller.STATUS_FAILURE_BLOCKED -> "blocked"
        else -> "failed"
    }
}
