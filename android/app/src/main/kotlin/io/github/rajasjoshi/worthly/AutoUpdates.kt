package io.github.rajasjoshi.worthly

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URI
import java.security.MessageDigest
import java.util.concurrent.TimeUnit

/**
 * Whether a Worthly screen exists in this process, and whether one is on
 * screen. Set by [MainActivity].
 */
object AppVisibility {
    @Volatile
    var open = 0

    @Volatile
    var visible = 0

    val onScreen: Boolean get() = visible > 0
}

/**
 * Downloads updates ahead of time on Android: once a day, on an unmetered
 * network and with the battery not low, [AutoUpdateJob] asks GitHub for
 * the latest release, downloads a newer APK and checks it against the
 * release's SHA256SUMS.txt. It never installs: a notification says the
 * update is ready, and the app asks the user before it installs.
 *
 * It doesn't run while a Worthly screen is open, since the app may be
 * downloading the same file itself.
 */
object AutoUpdates {
    private const val PREFS = "worthly_updates"
    private const val ENABLED = "downloadAhead"

    /** The version the app is installing, so a notification can say it's done. */
    private const val INSTALLING = "installing"
    private const val NOTIFIED = "notifiedReady"
    private const val DAILY_JOB = 41
    private const val RETRY_JOB = 42
    private const val NOTIFICATION_CHANNEL = "updates"
    private const val NOTIFICATION_ID = 2

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun enabled(context: Context): Boolean = prefs(context).getBoolean(ENABLED, false)

    /** Turns the daily job on or off. The Dart side calls this on each start. */
    fun setEnabled(context: Context, on: Boolean) {
        prefs(context).edit().putBoolean(ENABLED, on).apply()
        val jobs = context.getSystemService(JobScheduler::class.java) ?: return
        if (!on) {
            jobs.cancel(DAILY_JOB)
            jobs.cancel(RETRY_JOB)
            return
        }
        // Scheduling again would restart the day's wait, so a job that is
        // already set stays as it is.
        if (jobs.getPendingJob(DAILY_JOB) != null) return
        jobs.schedule(
            job(context, DAILY_JOB)
                .setPersisted(true)
                .setPeriodic(TimeUnit.HOURS.toMillis(24))
                .build(),
        )
    }

    /** Tries again in [delayMinutes], as when the job found a Worthly screen open. */
    fun retryLater(context: Context, delayMinutes: Long = 60) {
        if (!enabled(context)) return
        val jobs = context.getSystemService(JobScheduler::class.java) ?: return
        jobs.schedule(
            job(context, RETRY_JOB)
                .setMinimumLatency(TimeUnit.MINUTES.toMillis(delayMinutes))
                .build(),
        )
    }

    private fun job(context: Context, id: Int): JobInfo.Builder {
        val builder = JobInfo.Builder(id, ComponentName(context, AutoUpdateJob::class.java))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_UNMETERED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            builder.setRequiresBatteryNotLow(true)
        }
        return builder
    }

    /** One run of the job. Network failures throw; the next run tries again. */
    fun run(context: Context, stopped: () -> Boolean) {
        if (!enabled(context)) return
        if (AppVisibility.open > 0) {
            retryLater(context)
            return
        }
        val installed = installedVersion(context) ?: return
        val release = Releases.latest()
        if (!Versions.newer(release.tag, installed)) return
        val apk = release.apk ?: return
        val sums = release.sums ?: return
        val expected = Releases.parseChecksums(Releases.fetchText(sums))[apk.name] ?: return
        // The same folder and name as the Dart side, so either can use a
        // file the other checked.
        val file = File(File(context.cacheDir, "worthly-update"), apk.name)
        if (!Releases.matches(file, apk.size, expected)) {
            Releases.download(apk, file, expected, stopped)
        }
        if (stopped()) return
        notifyReady(context, release.tag.removePrefix("v"))
    }

    /** Called just before the app hands [version] to Android's installer. */
    fun installing(context: Context, version: String) {
        prefs(context).edit().putString(INSTALLING, version).apply()
    }

    /**
     * Android wants the user to confirm the update, but Worthly is no longer
     * on screen to show the prompt. A notification brings them back.
     */
    fun installNeedsYou(context: Context) {
        val version = prefs(context).getString(INSTALLING, null) ?: return
        prefs(context).edit().remove(INSTALLING).remove(NOTIFIED).apply()
        notifyReady(context, version)
    }

    fun installFailed(context: Context) {
        prefs(context).edit().remove(INSTALLING).apply()
    }

    /**
     * Called after Android replaced the app. Installing closed Worthly, and
     * Android doesn't let it reopen itself, so a notification says the
     * update is done and opens the app on a tap.
     */
    fun onReplaced(context: Context) {
        val prefs = prefs(context)
        val version = prefs.getString(INSTALLING, null) ?: return
        prefs.edit().remove(INSTALLING).remove(NOTIFIED).apply()
        if (version != installedVersion(context)) return
        notify(context, "Worthly updated to $version", "Tap to open Worthly and see what's new.")
    }

    /** Once per version, so a daily run doesn't repeat it. Tapping it opens the app, which asks. */
    private fun notifyReady(context: Context, version: String) {
        val prefs = prefs(context)
        if (prefs.getString(NOTIFIED, null) == version) return
        prefs.edit().putString(NOTIFIED, version).apply()
        notify(context, "Worthly $version is ready to install", "Tap to open Worthly and install it.")
    }

    private fun installedVersion(context: Context): String? = try {
        context.packageManager.getPackageInfo(context.packageName, 0).versionName
    } catch (_: PackageManager.NameNotFoundException) {
        null
    }

    private fun notify(context: Context, title: String, body: String) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (!manager.areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                NOTIFICATION_CHANNEL,
                "Updates",
                NotificationManager.IMPORTANCE_LOW,
            )
            channel.description = "When an update is downloaded and ready, or has been installed"
            manager.createNotificationChannel(channel)
        }
        val open = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val tap = open?.let {
            PendingIntent.getActivity(
                context,
                NOTIFICATION_ID,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, NOTIFICATION_CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val notification = builder
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(body)
            .setContentIntent(tap)
            .setAutoCancel(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .build()
        try {
            manager.notify(NOTIFICATION_ID, notification)
        } catch (_: SecurityException) {
            // Notifications were turned off in between.
        }
    }
}

/** Runs [AutoUpdates.run] off the main thread. */
class AutoUpdateJob : JobService() {
    @Volatile
    private var stopped = false

    override fun onStartJob(params: JobParameters): Boolean {
        stopped = false
        Thread {
            try {
                AutoUpdates.run(applicationContext) { stopped }
            } catch (_: Exception) {
                // No network, GitHub busy, a bad download: the next run
                // tries again.
            }
            jobFinished(params, false)
        }.start()
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        // Wi-Fi went away or the battery got low. The daily job runs again
        // on its own.
        stopped = true
        return false
    }
}

/** Compares versions such as 1.2.0 and v1.3.0-beta.1 the way the Dart side does. */
object Versions {
    private val pattern = Regex(
        """^v?(\d{1,9})\.(\d{1,9})\.(\d{1,9})(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$""",
    )

    /** Whether [a] is a later version than [b]. False if either isn't a version. */
    fun newer(a: String, b: String): Boolean {
        val x = pattern.matchEntire(a.trim()) ?: return false
        val y = pattern.matchEntire(b.trim()) ?: return false
        for (i in 1..3) {
            val d = x.groupValues[i].toInt().compareTo(y.groupValues[i].toInt())
            if (d != 0) return d > 0
        }
        return comparePre(x.groupValues[4], y.groupValues[4]) > 0
    }

    private fun comparePre(a: String, b: String): Int {
        if (a == b) return 0
        if (a.isEmpty()) return 1
        if (b.isEmpty()) return -1
        val p = a.split('.')
        val q = b.split('.')
        for (i in 0 until minOf(p.size, q.size)) {
            val m = p[i].toIntOrNull()
            val n = q[i].toIntOrNull()
            val d = when {
                m != null && n != null -> m.compareTo(n)
                m != null -> -1
                n != null -> 1
                else -> p[i].compareTo(q[i])
            }
            if (d != 0) return d
        }
        return p.size.compareTo(q.size)
    }
}

/** GitHub's latest release, read the way lib/src/updates.dart reads it. */
object Releases {
    private const val API = "https://api.github.com/repos/RajasJoshi/Worthly/releases/latest"

    /** Downloads are only taken from here. GitHub ignores case in names. */
    private const val DOWNLOADS = "https://github.com/rajasjoshi/worthly/releases/download/"
    private const val MAX_TEXT = 1024 * 1024
    private const val MAX_DOWNLOAD = 300L * 1024 * 1024

    class Asset(val name: String, val url: String, val size: Long)
    class Release(val tag: String, val apk: Asset?, val sums: Asset?)

    fun latest(): Release = parse(String(get(API, json = true).use { read(it, MAX_TEXT) }))

    fun parse(body: String): Release {
        val j = JSONObject(body)
        val tag = j.getString("tag_name")
        var apk: Asset? = null
        var sums: Asset? = null
        val assets = j.optJSONArray("assets")
        for (i in 0 until (assets?.length() ?: 0)) {
            val a = assets!!.getJSONObject(i)
            val url = a.optString("browser_download_url")
            if (!url.lowercase().startsWith(DOWNLOADS)) continue
            val asset = Asset(a.getString("name"), url, a.optLong("size"))
            when (asset.name) {
                "worthly-$tag-android.apk" -> apk = asset
                "SHA256SUMS.txt" -> sums = asset
            }
        }
        return Release(tag, apk, sums)
    }

    fun fetchText(asset: Asset): String {
        if (asset.size > MAX_TEXT) throw IOException("${asset.name} is too large")
        return String(get(asset.url).use { read(it, MAX_TEXT) })
    }

    /** `<hash>  <name>` per line, as sha256sum writes it. */
    fun parseChecksums(text: String): Map<String, String> {
        val line = Regex("""^([0-9a-fA-F]{64}) [ *]?(.+)$""")
        val out = HashMap<String, String>()
        for (raw in text.lines()) {
            val m = line.matchEntire(raw.trim()) ?: continue
            out[m.groupValues[2].trim()] = m.groupValues[1].lowercase()
        }
        return out
    }

    /** Whether [file] is there with the right size and SHA-256. */
    fun matches(file: File, size: Long, sha256: String): Boolean =
        file.isFile && file.length() == size && file.inputStream().use { hex(it) } == sha256

    /**
     * Downloads [asset] next to [to], checks its size and SHA-256, and only
     * then moves it to [to]. Anything that fails leaves nothing behind.
     */
    fun download(asset: Asset, to: File, sha256: String, stopped: () -> Boolean) {
        if (asset.size <= 0 || asset.size > MAX_DOWNLOAD) throw IOException("unexpected size")
        to.parentFile?.mkdirs()
        val part = File(to.path + ".part")
        var ok = false
        try {
            val digest = MessageDigest.getInstance("SHA-256")
            var received = 0L
            get(asset.url).use { input ->
                part.outputStream().use { out ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        if (stopped()) throw IOException("stopped")
                        val n = input.read(buffer)
                        if (n < 0) break
                        received += n
                        if (received > asset.size) throw IOException("too large")
                        digest.update(buffer, 0, n)
                        out.write(buffer, 0, n)
                    }
                }
            }
            if (received != asset.size) throw IOException("cut off")
            if (toHex(digest.digest()) != sha256) throw IOException("checksum differs")
            to.delete()
            if (!part.renameTo(to)) throw IOException("could not save")
            ok = true
        } finally {
            if (!ok) part.delete()
        }
    }

    private fun get(url: String, json: Boolean = false): InputStream {
        val c = URI(url).toURL().openConnection() as HttpURLConnection
        c.connectTimeout = 30_000
        c.readTimeout = 60_000
        c.instanceFollowRedirects = true
        c.setRequestProperty("User-Agent", "Worthly")
        if (json) {
            c.setRequestProperty("Accept", "application/vnd.github+json")
            c.setRequestProperty("X-GitHub-Api-Version", "2022-11-28")
        }
        if (c.responseCode != 200) {
            c.disconnect()
            throw IOException("HTTP ${c.responseCode}")
        }
        // A redirect must not leave https.
        if (c.url.protocol != "https") {
            c.disconnect()
            throw IOException("not https")
        }
        return c.inputStream
    }

    private fun read(input: InputStream, max: Int): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        val buffer = ByteArray(16 * 1024)
        while (true) {
            val n = input.read(buffer)
            if (n < 0) break
            if (out.size() + n > max) throw IOException("too large")
            out.write(buffer, 0, n)
        }
        return out.toByteArray()
    }

    private fun hex(input: InputStream): String {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(64 * 1024)
        while (true) {
            val n = input.read(buffer)
            if (n < 0) break
            digest.update(buffer, 0, n)
        }
        return toHex(digest.digest())
    }

    private fun toHex(bytes: ByteArray): String =
        bytes.joinToString("") { "%02x".format(it) }
}
