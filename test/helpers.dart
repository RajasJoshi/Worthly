// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'dart:convert';
import 'dart:typed_data';

import 'package:worthly/src/app_state.dart';
import 'package:worthly/src/device.dart';
import 'package:worthly/src/live_prices.dart';
import 'package:worthly/src/model.dart';
import 'package:worthly/src/rates.dart';
import 'package:worthly/src/storage.dart';
import 'package:worthly/src/updates.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Frankfurter-style answers: units of each currency per 1 USD.
const usdRates = {'EUR': 0.925926, 'INR': 92.0, 'GBP': 0.8};

http.Client fakeRates({bool fail = false, List<Uri>? log}) =>
    MockClient((req) async {
      log?.add(req.url);
      if (fail) throw const SocketExceptionLike();
      final base = req.url.queryParameters['base'] ?? 'EUR';
      final path = req.url.pathSegments.last;
      final date = path == 'latest' ? '2026-12-11' : path;
      // Rebase the USD table on the requested base.
      final usd = {'USD': 1.0, ...usdRates};
      final perBase = usd[base]!;
      final rates = {
        for (final e in usd.entries)
          if (e.key != base) e.key: e.value / perBase,
      };
      return http.Response(
        jsonEncode({'amount': 1.0, 'base': base, 'date': date, 'rates': rates}),
        200,
      );
    });

class SocketExceptionLike implements Exception {
  const SocketExceptionLike();
}

class FakeDevice implements Device {
  FakeDevice({this.canLock = true, this.unlockResult = UnlockResult.unlocked});

  @override
  bool canLock;
  UnlockResult unlockResult;
  int unlockCalls = 0;
  PickedFile? nextPick;
  final saved = <String, Uint8List>{};

  /// When set, saving a file throws this, as a full disk or a refused
  /// folder would.
  Exception? saveError;

  @override
  Future<PickedFile?> pickFile(List<String> extensions) async => nextPick;

  @override
  Future<bool> saveFile(
    String name,
    Uint8List bytes, {
    String mime = '',
  }) async {
    if (saveError != null) throw saveError!;
    saved[name] = bytes;
    return true;
  }

  @override
  Future<UnlockResult> unlock(String reason) async {
    unlockCalls++;
    return unlockResult;
  }

  /// Every value passed to [setPrivateScreen], in order.
  final privateScreen = <bool>[];

  @override
  void setPrivateScreen(bool on) => privateScreen.add(on);
}

AppState makeState({
  AppData? data,
  bool failRates = false,
  FakeDevice? device,
  DateTime? now,
  Updater? updates,
  PriceSource? prices,
  PriceKeyStore? priceKeys,
}) => AppState(
  storage: MemoryStorage(data),
  rates: RateSource(client: fakeRates(fail: failRates)),
  device: device ?? FakeDevice(),
  clock: () => now ?? DateTime(2026, 12, 14, 10),
  updates: updates,
  prices: prices,
  priceKeys: priceKeys,
);

/// Rates with USD as base: 1 EUR = 1.08 USD, 1 INR = 1/92 USD.
Rates usdBase({double eur = 1.08, double inr = 1 / 92}) =>
    Rates(base: 'USD', values: {'EUR': eur, 'INR': inr, 'GBP': 1.25});

Entry entry(
  DateTime d,
  List<Item> items, {
  Rates? rates,
  String? id,
  MoneyAdded? added,
}) => Entry(
  id: id ?? 'e${d.millisecondsSinceEpoch}',
  date: d,
  rates: rates ?? usdBase(),
  items: items,
  added: added,
);
