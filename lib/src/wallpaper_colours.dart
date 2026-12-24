// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// Reads the colour that Android 12 and later take from the wallpaper
/// (Material You). Kept behind an interface so tests can replace it.
abstract class WallpaperColours {
  /// The wallpaper's main colour as 0xAARRGGBB, or null where the system
  /// has none: other platforms, and Android 11 and earlier.
  Future<int?> seed();
}

/// Android's system palette, through the app's own code (see
/// ThemeColours.kt).
class SystemWallpaperColours implements WallpaperColours {
  SystemWallpaperColours({bool? android})
    : _android = android ?? Platform.isAndroid;

  final bool _android;

  static const _channel = MethodChannel('io.github.rajasjoshi.worthly/colours');

  @override
  Future<int?> seed() async {
    if (!_android) return null;
    try {
      return await _channel.invokeMethod<int>('wallpaper');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
