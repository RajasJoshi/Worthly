package io.github.rajasjoshi.worthly

import android.content.Context
import android.os.Build
import io.flutter.plugin.common.MethodChannel

// Hands the app the colour that Android 12 and later take from the
// wallpaper. The app builds its own light and dark colours from it, the
// same way the system does.
object ThemeColours {
    const val CHANNEL = "io.github.rajasjoshi.worthly/colours"

    fun attach(context: Context, channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "wallpaper" -> result.success(wallpaper(context))
                else -> result.notImplemented()
            }
        }
    }

    // The middle shade of the system's first accent palette, as ARGB.
    // Null before Android 12, which has no such palette.
    private fun wallpaper(context: Context): Long? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return null
        val argb = context.getColor(android.R.color.system_accent1_500)
        return argb.toLong() and 0xFFFFFFFFL
    }
}
