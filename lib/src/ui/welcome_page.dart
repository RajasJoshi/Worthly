// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';

import 'flows.dart';
import 'theme.dart';
import 'widgets.dart';

class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key});

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> {
  String? home;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = context.colors;
    final value = home ?? _guessHome(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Image.asset(
                      'assets/icon/app_icon.png',
                      width: 56,
                      height: 56,
                      semanticLabel: 'Worthly',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Track your net worth',
                    style: Theme.of(context).textTheme.headlineMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Record what you own and owe, in any major currency, and see how '
                    'your net worth changes. Free and open source.',
                    style: TextStyle(color: c.muted, fontSize: 16),
                  ),
                  const SizedBox(height: 24),
                  CurrencyField(
                    label: 'Home currency',
                    value: value,
                    onChanged: (v) => setState(() => home = v),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => state.finishWelcome(value),
                    child: const Text('Get started'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () => restoreBackup(context),
                    child: const Text('Restore from a backup'),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.lock_outline, size: 18, color: c.muted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'No sign-up. Your entries stay on this device. Only dates and '
                          'currency codes are sent to fetch rates.',
                          style: TextStyle(color: c.muted, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A first guess from the device's region.
  static String _guessHome(BuildContext context) {
    final region =
        Localizations.maybeLocaleOf(context)?.countryCode ??
        WidgetsBinding.instance.platformDispatcher.locale.countryCode;
    return _byRegion[region] ?? 'USD';
  }

  static const _byRegion = {
    'IN': 'INR', 'GB': 'GBP', 'JP': 'JPY', 'CN': 'CNY', 'CH': 'CHF', //
    'CA': 'CAD', 'AU': 'AUD', 'HK': 'HKD', 'SG': 'SGD', 'NZ': 'NZD',
    'SE': 'SEK', 'NO': 'NOK', 'DK': 'DKK', 'ZA': 'ZAR', 'BR': 'BRL',
    'MX': 'MXN', 'KR': 'KRW', 'PL': 'PLN', 'CZ': 'CZK', 'HU': 'HUF',
    'ID': 'IDR', 'IL': 'ILS', 'IS': 'ISK', 'MY': 'MYR', 'PH': 'PHP',
    'RO': 'RON', 'TH': 'THB', 'TR': 'TRY',
    'DE': 'EUR', 'FR': 'EUR', 'IT': 'EUR', 'ES': 'EUR', 'NL': 'EUR',
    'BE': 'EUR', 'AT': 'EUR', 'IE': 'EUR', 'PT': 'EUR', 'FI': 'EUR',
    'GR': 'EUR',
  };
}
