// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:mocktail/mocktail.dart';
import 'package:worthly/src/device.dart';

import 'mocks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MockLocalAuth auth;
  late SystemDevice device;

  setUp(() {
    auth = MockLocalAuth();
    device = SystemDevice(auth: auth, canLock: true);
    when(() => auth.isDeviceSupported()).thenAnswer((_) async => true);
  });

  test('unlocks when the system prompt succeeds', () async {
    whenAuthenticate(auth).thenAnswer((_) async => true);
    expect(await device.unlock('Unlock Worthly'), UnlockResult.unlocked);
    verify(
      () => auth.authenticate(
        localizedReason: 'Unlock Worthly',
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      ),
    ).called(1);
  });

  test('stays locked when the user cancels', () async {
    whenAuthenticate(auth).thenAnswer((_) async => false);
    expect(await device.unlock('Unlock Worthly'), UnlockResult.failed);
  });

  test('stays locked when the system prompt fails', () async {
    whenAuthenticate(auth).thenThrow(
      PlatformException(code: 'LockedOut', message: 'Too many tries'),
    );
    expect(await device.unlock('Unlock Worthly'), UnlockResult.failed);
  });

  test('stays locked when checking for support fails', () async {
    when(() => auth.isDeviceSupported())
        .thenThrow(PlatformException(code: 'error'));
    expect(await device.unlock('Unlock Worthly'), UnlockResult.failed);
  });

  test(
    'stays locked when the device has no screen lock or Windows Hello',
    () async {
      when(() => auth.isDeviceSupported()).thenAnswer((_) async => false);
      expect(await device.unlock('Unlock Worthly'), UnlockResult.noScreenLock);
      verifyNever(
        () => auth.authenticate(
          localizedReason: any(named: 'localizedReason'),
          biometricOnly: any(named: 'biometricOnly'),
          persistAcrossBackgrounding: any(named: 'persistAcrossBackgrounding'),
        ),
      );
    },
  );

  test('says so when the prompt finds no screen lock set up', () async {
    whenAuthenticate(auth).thenThrow(
      const LocalAuthException(code: LocalAuthExceptionCode.noCredentialsSet),
    );
    expect(await device.unlock('Unlock Worthly'), UnlockResult.noScreenLock);
  });

  test('stays locked on other errors from the prompt', () async {
    for (final code in [
      LocalAuthExceptionCode.userCanceled,
      LocalAuthExceptionCode.temporaryLockout,
      LocalAuthExceptionCode.noBiometricsEnrolled,
      LocalAuthExceptionCode.uiUnavailable,
    ]) {
      whenAuthenticate(auth).thenThrow(LocalAuthException(code: code));
      expect(
        await device.unlock('Unlock Worthly'),
        UnlockResult.failed,
        reason: code.name,
      );
    }
  });

  group('private screen', () {
    const channel = MethodChannel('io.github.rajasjoshi.worthly/privacy');
    late List<MethodCall> calls;

    setUp(() {
      calls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('is sent to Android', () async {
      final android = SystemDevice(auth: auth, canLock: true, android: true);
      android.setPrivateScreen(true);
      android.setPrivateScreen(false);
      await pumpEventQueue();
      expect(calls.map((c) => (c.method, c.arguments)), [
        ('setPrivate', true),
        ('setPrivate', false),
      ]);
    });

    test('is not sent on other platforms', () async {
      final desktop = SystemDevice(auth: auth, canLock: true, android: false);
      desktop.setPrivateScreen(true);
      await pumpEventQueue();
      expect(calls, isEmpty);
    });

    test('a failure on Android is ignored', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (call) async => throw PlatformException(code: 'nope'),
          );
      final android = SystemDevice(auth: auth, canLock: true, android: true);
      android.setPrivateScreen(true);
      await pumpEventQueue();
    });
  });

  test('platforms without a lock never prompt', () async {
    final noLock = SystemDevice(auth: auth, canLock: false);
    expect(noLock.canLock, isFalse);
    expect(await noLock.unlock('Unlock Worthly'), UnlockResult.unlocked);
    verifyZeroInteractions(auth);
  });
}
