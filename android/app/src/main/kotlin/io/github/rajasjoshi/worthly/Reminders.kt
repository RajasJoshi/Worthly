package io.github.rajasjoshi.worthly

import android.Manifest
import android.app.Activity
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel

/**
 * The Dart side of the reminder (lib/src/reminders.dart) talks to this on
 * [CHANNEL]: "access" and "requestAccess" answer "allowed" or "off", and
 * "schedule" sets the one reminder notification, or cancels it when "at"
 * is null.
 */
class Reminders(private val activity: Activity, private val channel: MethodChannel) {
    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "access" -> result.success(answer(ReminderNotifier.allowed(activity)))
                "requestAccess" -> requestAccess(result)
                "schedule" -> {
                    val args = call.arguments as? Map<*, *>
                    ReminderNotifier.save(
                        activity,
                        (args?.get("at") as? Number)?.toLong(),
                        args?.get("title") as? String ?: "",
                        args?.get("body") as? String ?: "",
                    )
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private var pending: MethodChannel.Result? = null

    fun detach() {
        channel.setMethodCallHandler(null)
        pending?.success("off")
        pending = null
    }

    /**
     * Android 13 and later ask the user before an app may notify. The
     * system shows that question until the user has said no twice, so
     * after the first try, or on older versions where the user turned
     * notifications off, this opens Worthly's notification settings.
     */
    private fun requestAccess(result: MethodChannel.Result) {
        if (ReminderNotifier.allowed(activity)) {
            result.success("allowed")
            return
        }
        if (pending != null) {
            result.success("off")
            return
        }
        val prefs = ReminderNotifier.prefs(activity)
        val canAsk = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            (!prefs.getBoolean(ASKED, false) ||
                activity.shouldShowRequestPermissionRationale(
                    Manifest.permission.POST_NOTIFICATIONS,
                ))
        if (canAsk) {
            prefs.edit().putBoolean(ASKED, true).apply()
            pending = result
            activity.requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                REQUEST_CODE,
            )
            return
        }
        // The answer comes when the app is back in front, where the Dart
        // side asks "access" again.
        val settings = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
            .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
        runCatching { activity.startActivity(settings) }
        result.success("off")
    }

    /** Called by [MainActivity] with the answer to the system's question. */
    fun onPermissionResult(requestCode: Int): Boolean {
        if (requestCode != REQUEST_CODE) return false
        pending?.success(answer(ReminderNotifier.allowed(activity)))
        pending = null
        return true
    }

    private fun answer(allowed: Boolean) = if (allowed) "allowed" else "off"

    companion object {
        const val CHANNEL = "io.github.rajasjoshi.worthly/reminders"
        private const val REQUEST_CODE = 4711
        private const val ASKED = "askedForNotifications"
    }
}

/**
 * Keeps the time and words of the next reminder, sets an alarm for it, and
 * shows the notification when the alarm goes off. The alarm is inexact,
 * so Android may send it a little late to save battery; that needs no
 * permission to set exact alarms.
 */
object ReminderNotifier {
    private const val PREFS = "worthly_reminders"
    private const val AT = "at"
    private const val TITLE = "title"
    private const val BODY = "body"
    private const val NOTIFICATION_CHANNEL = "reminders"
    private const val NOTIFICATION_ID = 1
    const val ACTION_SHOW = "io.github.rajasjoshi.worthly.SHOW_REMINDER"

    fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** On Android 13 and later this is false until the user allows notifications. */
    fun allowed(context: Context): Boolean =
        context.getSystemService(NotificationManager::class.java)
            ?.areNotificationsEnabled() == true

    /** Saves the next reminder, or forgets it when [at] is null, and arms the alarm. */
    fun save(context: Context, at: Long?, title: String, body: String) {
        val edit = prefs(context).edit()
        if (at == null) {
            edit.remove(AT).remove(TITLE).remove(BODY)
        } else {
            edit.putLong(AT, at).putString(TITLE, title).putString(BODY, body)
        }
        edit.apply()
        arm(context, at)
    }

    /** Sets the alarm for the saved reminder again, as after a restart. */
    fun rearm(context: Context) {
        val at = prefs(context).getLong(AT, -1)
        arm(context, if (at < 0) null else at)
    }

    private fun arm(context: Context, at: Long?) {
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        val intent = alarmIntent(context)
        if (at == null) {
            alarms.cancel(intent)
        } else {
            // A time that has passed, as after the phone was off, goes off
            // at once.
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
        }
    }

    private fun alarmIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            0,
            Intent(context, ReminderReceiver::class.java).setAction(ACTION_SHOW),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    /** Shows the saved reminder, once. The app sets the next one when it opens. */
    fun show(context: Context) {
        val prefs = prefs(context)
        val title = prefs.getString(TITLE, null)
        val body = prefs.getString(BODY, null)
        prefs.edit().remove(AT).apply()
        if (title.isNullOrEmpty() || !allowed(context)) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        createChannel(manager)
        val open = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val tap = open?.let {
            PendingIntent.getActivity(
                context,
                0,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        // The words never hold amounts, so the notification is safe to
        // show on the lock screen.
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
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(tap)
            .setAutoCancel(true)
            .setCategory(Notification.CATEGORY_REMINDER)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .build()
        try {
            manager.notify(NOTIFICATION_ID, notification)
        } catch (_: SecurityException) {
            // Notifications were turned off in between; the app still
            // shows the reminder.
        }
    }

    private fun createChannel(manager: NotificationManager) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            NOTIFICATION_CHANNEL,
            "Reminders",
            NotificationManager.IMPORTANCE_DEFAULT,
        )
        channel.description = "Reminders to log your balances"
        manager.createNotificationChannel(channel)
    }
}

/**
 * Shows the reminder when its alarm goes off, and sets the alarm again
 * after a restart or an app update, which clear alarms. After an update,
 * it also says when Worthly updated itself.
 */
class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ReminderNotifier.ACTION_SHOW -> ReminderNotifier.show(context)
            Intent.ACTION_BOOT_COMPLETED -> ReminderNotifier.rearm(context)
            Intent.ACTION_MY_PACKAGE_REPLACED -> {
                ReminderNotifier.rearm(context)
                AutoUpdates.onReplaced(context)
            }
        }
    }
}
