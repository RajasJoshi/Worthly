// Copyright 2026 The Worthly authors.
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';

import '../import.dart';
import '../money.dart';
import 'theme.dart';
import 'widgets.dart';

/// Matches a spreadsheet's columns to the app's fields, then imports.
class ImportPage extends StatefulWidget {
  const ImportPage({super.key, required this.table, required this.fileName});
  final ImportTable table;
  final String fileName;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  late ImportMapping m;
  bool _started = false;
  bool busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final state = AppScope.read(context);
    m = guessMapping(
      widget.table.headers,
      homeCurrency: state.home,
      today: state.today,
    );
  }

  List<DropdownMenuItem<int>> _columns({String? none}) => [
    if (none != null) DropdownMenuItem(value: -1, child: Text(none)),
    for (var i = 0; i < widget.table.headers.length; i++)
      DropdownMenuItem(value: i, child: Text(widget.table.headers[i])),
  ];

  Widget _field(String label, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        SizedBox(width: 130, child: Text(label)),
        Expanded(child: child),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = context.colors;
    final existing = {for (final e in state.entries) e.date};
    final check = checkImport(widget.table, m, existing: existing);
    final n = check.rows.length;

    return Scaffold(
      appBar: AppBar(title: const Text('Import a spreadsheet')),
      body: PageBody(
        maxWidth: 640,
        children: [
          Text(widget.fileName, style: TextStyle(color: c.muted)),
          const SectionTitle('Match the columns'),
          _field(
            'Item name',
            DropdownButtonFormField<int>(
              initialValue: m.name,
              items: _columns(none: 'Choose a column'),
              onChanged: (v) => setState(() => m = m.copyWith(name: v)),
            ),
          ),
          _field(
            'Value',
            DropdownButtonFormField<int>(
              initialValue: m.value,
              items: _columns(none: 'Choose a column'),
              onChanged: (v) => setState(() => m = m.copyWith(value: v)),
            ),
          ),
          _field(
            'Currency',
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: m.currency,
                    items: _columns(none: 'Same for all rows'),
                    onChanged: (v) =>
                        setState(() => m = m.copyWith(currency: v)),
                  ),
                ),
                if (m.currency < 0) ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 110,
                    child: CurrencyField(
                      value: m.fixedCurrency ?? state.home,
                      dense: true,
                      onChanged: (v) =>
                          setState(() => m = m.copyWith(fixedCurrency: v)),
                    ),
                  ),
                ],
              ],
            ),
          ),
          _field(
            'Date',
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: m.date,
                    items: _columns(none: 'One date for all'),
                    onChanged: (v) => setState(() => m = m.copyWith(date: v)),
                  ),
                ),
                if (m.date < 0) ...[
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: m.fixedDate ?? state.today,
                        firstDate: DateTime(1970),
                        lastDate: state.today,
                      );
                      if (d != null) {
                        setState(() => m = m.copyWith(fixedDate: d));
                      }
                    },
                    child: Text(formatDate(m.fixedDate ?? state.today)),
                  ),
                ],
              ],
            ),
          ),
          _field(
            'I owe this',
            DropdownButtonFormField<int>(
              initialValue: m.owed,
              items: _columns(none: 'Not in file'),
              onChanged: (v) => setState(() => m = m.copyWith(owed: v)),
            ),
          ),
          _field(
            'Type',
            DropdownButtonFormField<int>(
              initialValue: m.type,
              items: _columns(none: 'Not in file'),
              onChanged: (v) => setState(() => m = m.copyWith(type: v)),
            ),
          ),
          _field(
            'Account type',
            DropdownButtonFormField<int>(
              initialValue: m.kind,
              items: _columns(none: 'Not in file'),
              onChanged: (v) => setState(() => m = m.copyWith(kind: v)),
            ),
          ),
          Text(
            'A negative value, yes in the “I owe this” column, or a debt type such as Mortgage is read as something you owe. '
            'Types are matched by words like Savings, Stocks, Gold or Home loan, and account types by names like FD, PPF, Cash ISA or 401(k). Anything else becomes Other.',
            style: TextStyle(color: c.muted, fontSize: 13),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$n of ${check.total} rows can be imported',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (n > 0)
                    Text(
                      'They make ${check.dates.length} ${check.dates.length == 1 ? 'entry' : 'entries'}, one per date.',
                      style: TextStyle(color: c.muted),
                    ),
                  if (check.skippedExisting > 0)
                    Text(
                      '${check.skippedExisting} rows are left out because their date already has an entry.',
                      style: TextStyle(color: c.warning),
                    ),
                  if (n < check.total - check.skippedExisting)
                    Text(
                      'Rows without a name, a number, a date or a known currency code are left out.',
                      style: TextStyle(color: c.muted),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: n == 0 || busy
                    ? null
                    : () async {
                        setState(() => busy = true);
                        await state.importEntries(
                          entriesFromImport(check, state.home),
                        );
                        final filled = await state.fillMissingRates();
                        if (!context.mounted) return;
                        Navigator.pop(context);
                        showSnack(
                          context,
                          filled < check.dates.length
                              ? 'Imported $n rows. Some entries still need rates.'
                              : 'Imported $n rows.',
                        );
                      },
                child: Text(busy ? 'Importing…' : 'Import $n rows'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
