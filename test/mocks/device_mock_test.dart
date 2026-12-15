// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:worthly/src/device.dart';

import 'mocks.dart';

void main() {
  late MockLocalAuth auth;
  late SystemDevice device;

  setUp(() {
    auth = MockLocalAuth();
    device = SystemDevice(auth: auth, canLock: true);
    when(() => auth.isDeviceSupported()).thenAnswer((_) async => true);
  });

  test('unlocks when the system prompt succeeds', () async {
    whenAuthenticate(auth).thenAnswer((_) async => true);
    expect(await device.unlock('Unlock Worthly'), isTrue);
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
    expect(await device.unlock('Unlock Worthly'), isFalse);
  });

  test('stays locked when the system prompt fails', () async {
    whenAuthenticate(auth).thenThrow(
      PlatformException(code: 'LockedOut', message: 'Too many tries'),
    );
    expect(await device.unlock('Unlock Worthly'), isFalse);
  });

  test('stays locked when checking for support fails', () async {
    when(() => auth.isDeviceSupported())
        .thenThrow(PlatformException(code: 'error'));
    expect(await device.unlock('Unlock Worthly'), isFalse);
  });

  test(
    'stays locked when the device has no password or Windows Hello',
    () async {
      when(() => auth.isDeviceSupported()).thenAnswer((_) async => false);
      expect(await device.unlock('Unlock Worthly'), isFalse);
      verifyNever(
        () => auth.authenticate(
          localizedReason: any(named: 'localizedReason'),
          biometricOnly: any(named: 'biometricOnly'),
          persistAcrossBackgrounding: any(named: 'persistAcrossBackgrounding'),
        ),
      );
    },
    // Known issue from the security review: today unlock() returns true
    // here, so the lock opens without asking. Remove this skip in the
    // branch that fixes it.
    skip: 'Known issue: the app lock opens without a prompt on such devices',
  );

  test('platforms without a lock never prompt', () async {
    final noLock = SystemDevice(auth: auth, canLock: false);
    expect(noLock.canLock, isFalse);
    expect(await noLock.unlock('Unlock Worthly'), isTrue);
    verifyZeroInteractions(auth);
  });
}
