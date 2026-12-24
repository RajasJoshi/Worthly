package io.github.rajasjoshi.worthly

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// local_auth (the app lock) needs a FragmentActivity.
class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Android 13 and later: show a blank card in the recent apps
        // instead of a picture of the screen, so amounts never show there.
        // Screenshots still work.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(false)
        }
        AppVisibility.open++
    }

    override fun onStart() {
        super.onStart()
        AppVisibility.visible++
    }

    override fun onStop() {
        AppVisibility.visible--
        super.onStop()
    }

    override fun onDestroy() {
        AppVisibility.open--
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        updates = UpdateInstaller(
            this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UpdateInstaller.CHANNEL),
        )
        reminders = Reminders(
            this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, Reminders.CHANNEL),
        )
        ThemeColours.attach(
            this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ThemeColours.CHANNEL),
        )
        backups = BackupFolders(
            this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BackupFolders.CHANNEL),
        )
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PRIVACY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setPrivate" -> {
                        setPrivate(call.arguments == true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        updates?.detach()
        updates = null
        reminders?.detach()
        reminders = null
        backups?.detach()
        backups = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private var updates: UpdateInstaller? = null
    private var reminders: Reminders? = null
    private var backups: BackupFolders? = null

    // The folder picker's answer, for automatic backups.
    @Deprecated("Still how a FragmentActivity hears the answer.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (backups?.onActivityResult(requestCode, resultCode, data) == true) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    // The answer to Android 13's question about notifications.
    @Deprecated("Still how a FragmentActivity hears the answer.")
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        reminders?.onPermissionResult(requestCode)
    }

    // Older Android versions can only keep the screen out of the recent
    // apps with FLAG_SECURE, which also blocks screenshots and screen
    // sharing. The app turns it on only while the app lock or "Hide
    // amounts on opening" is on.
    private fun setPrivate(on: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) return
        if (on) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    private companion object {
        const val PRIVACY_CHANNEL = "io.github.rajasjoshi.worthly/privacy"
    }
}
