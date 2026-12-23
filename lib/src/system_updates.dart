// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// The real [UpdateInstaller]: Android's installer through the app's own
/// platform channel, and the browser for release pages.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'updates.dart';

class SystemUpdateInstaller implements UpdateInstaller {
  SystemUpdateInstaller() {
    _channel.setMethodCallHandler(_onCall);
  }

  static const _channel = MethodChannel('io.github.rajasjoshi.worthly/updates');

  final _outcomes = StreamController<InstallOutcome>.broadcast();

  Future<Object?> _onCall(MethodCall call) async {
    if (call.method == 'installOutcome') {
      final name = call.arguments is String ? call.arguments as String : '';
      _outcomes.add(
        InstallOutcome.values.firstWhere(
          (o) => o.name == name,
          orElse: () => InstallOutcome.failed,
        ),
      );
    }
    return null;
  }

  @override
  Stream<InstallOutcome> get outcomes => _outcomes.stream;

  @override
  Future<bool> canInstall() async {
    if (!Platform.isAndroid) return false;
    return await _channel.invokeMethod<bool>('canInstall') ?? false;
  }

  @override
  Future<InstallStart> install(String path) async {
    final answer = await _channel.invokeMethod<String>('install', path);
    return answer == 'needsPermission'
        ? InstallStart.needsPermission
        : InstallStart.started;
  }

  @override
  Future<bool> meteredNetwork() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _channel.invokeMethod<bool>('metered') ?? true;
    } on PlatformException {
      return true;
    } on MissingPluginException {
      return true;
    }
  }

  @override
  Future<void> setBackgroundDownloads(bool on) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('downloadAhead', on);
    } on PlatformException {
      // The job stays as it was; the app still downloads while open.
    } on MissingPluginException {
      // Same.
    }
  }

  @override
  Future<void> openPage(Uri page) async {
    await launchUrl(page, mode: LaunchMode.externalApplication);
  }

  @override
  Future<Directory> downloadDir() async {
    final tmp = await getTemporaryDirectory();
    return Directory('${tmp.path}${Platform.pathSeparator}worthly-update');
  }
}
