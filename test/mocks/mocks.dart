// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

/// Mocktail mocks for the app's boundaries: storage, the rate source's
/// HTTP client, the device, and the operating system's unlock prompt.
///
/// The hand-written fakes in `test/helpers.dart` stay for happy-path
/// tests. These mocks are for checking calls and for making a boundary
/// fail in ways a fake can't easily: a full disk, a timeout, a platform
/// exception.
library;

import 'package:http/http.dart' as http;
import 'package:local_auth/local_auth.dart';
import 'package:mocktail/mocktail.dart';
import 'package:worthly/src/device.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/rates.dart';
import 'package:worthly/src/storage.dart';

class MockStorage extends Mock implements Storage {}

class MockDevice extends Mock implements Device {}

class MockRateSource extends Mock implements RateSource {}

class MockHttpClient extends Mock implements http.Client {}

class MockLocalAuth extends Mock implements LocalAuthentication {}

/// Call once in `setUpAll`, so `any()` works for these types.
void registerFallbacks() {
  registerFallbackValue(AppData());
  registerFallbackValue(DateTime(2000));
  registerFallbackValue(Uri.parse('https://example.invalid'));
}

/// Stubs the unlock prompt the way SystemDevice calls it.
When<Future<bool>> whenAuthenticate(MockLocalAuth auth) => when(
  () => auth.authenticate(
    localizedReason: any(named: 'localizedReason'),
    biometricOnly: any(named: 'biometricOnly'),
    persistAcrossBackgrounding: any(named: 'persistAcrossBackgrounding'),
  ),
);
