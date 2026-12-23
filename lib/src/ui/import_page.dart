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
    if (none != null)
      DropdownMenuItem(
        value: -1,
        child: Text(none, overflow: TextOverflow.ellipsis),
      ),
    for (var i = 0; i < widget.table.headers.length; i++)
      DropdownMenuItem(
        value: i,
        child: Text(widget.table.headers[i], overflow: TextOverflow.ellipsis),
      ),
  ];

  /// With large text or a narrow window, labels go above their fields and
  /// a field's second part goes under its first.
  bool get _narrow =>
      MediaQuery.sizeOf(context).width < 560 * textFactor(context);

  Widget _field(String label, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: _narrow
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [Text(label), const SizedBox(height: 4), child],
          )
        : Row(
            children: [
              SizedBox(width: 130 * textFactor(context), child: Text(label)),
              Expanded(child: child),
            ],
          ),
  );

  /// A dropdown and, when it's set to one value for all rows, that value.
  Widget _pair(Widget first, Widget? second) {
    if (second == null) return first;
    if (_narrow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [first, const SizedBox(height: 8), second],
      );
    }
    return Row(
      children: [
        Expanded(child: first),
        const SizedBox(width: 8),
        second,
      ],
    );
  }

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
              isExpanded: true,
              initialValue: m.name,
              items: _columns(none: 'Choose a column'),
              onChanged: (v) => setState(() => m = m.copyWith(name: v)),
            ),
          ),
          _field(
            'Value',
            DropdownButtonFormField<int>(
              isExpanded: true,
              initialValue: m.value,
              items: _columns(none: 'Choose a column'),
              onChanged: (v) => setState(() => m = m.copyWith(value: v)),
            ),
          ),
          _field(
            'Currency',
            _pair(
              DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: m.currency,
                items: _columns(none: 'Same for all rows'),
                onChanged: (v) => setState(() => m = m.copyWith(currency: v)),
              ),
              m.currency < 0
                  ? SizedBox(
                      width: 110 * textFactor(context),
                      child: CurrencyField(
                        value: m.fixedCurrency ?? state.home,
                        dense: true,
                        onChanged: (v) =>
                            setState(() => m = m.copyWith(fixedCurrency: v)),
                      ),
                    )
                  : null,
            ),
          ),
          _field(
            'Date',
            _pair(
              DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: m.date,
                items: _columns(none: 'One date for all'),
                onChanged: (v) => setState(() => m = m.copyWith(date: v)),
              ),
              m.date < 0
                  ? OutlinedButton(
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
                    )
                  : null,
            ),
          ),
          _field(
            'I owe this',
            DropdownButtonFormField<int>(
              isExpanded: true,
              initialValue: m.owed,
              items: _columns(none: 'Not in file'),
              onChanged: (v) => setState(() => m = m.copyWith(owed: v)),
            ),
          ),
          _field(
            'Type',
            DropdownButtonFormField<int>(
              isExpanded: true,
              initialValue: m.type,
              items: _columns(none: 'Not in file'),
              onChanged: (v) => setState(() => m = m.copyWith(type: v)),
            ),
          ),
          _field(
            'Account type',
            DropdownButtonFormField<int>(
              isExpanded: true,
              initialValue: m.kind,
              items: _columns(none: 'Not in file'),
              onChanged: (v) => setState(() => m = m.copyWith(kind: v)),
            ),
          ),
          _field(
            'Money added',
            DropdownButtonFormField<int>(
              isExpanded: true,
              initialValue: m.added,
              items: _columns(none: 'Not in file'),
              onChanged: (v) => setState(() => m = m.copyWith(added: v)),
            ),
          ),
          if (m.added >= 0)
            _field(
              'Money added currency',
              _pair(
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: m.addedCurrency,
                  items: _columns(none: 'Same for all rows'),
                  onChanged: (v) =>
                      setState(() => m = m.copyWith(addedCurrency: v)),
                ),
                m.addedCurrency < 0
                    ? SizedBox(
                        width: 110 * textFactor(context),
                        child: CurrencyField(
                          value:
                              m.fixedAddedCurrency ??
                              m.fixedCurrency ??
                              state.home,
                          dense: true,
                          onChanged: (v) => setState(
                            () => m = m.copyWith(fixedAddedCurrency: v),
                          ),
                        ),
                      )
                    : null,
              ),
            ),
          _field(
            'Quantity',
            DropdownButtonFormField<int>(
              isExpanded: true,
              initialValue: m.quantity,
              items: _columns(none: 'Not in file'),
              onChanged: (v) => setState(() => m = m.copyWith(quantity: v)),
            ),
          ),
          if (m.quantity >= 0) ...[
            _field(
              'Unit',
              DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: m.unit,
                items: _columns(none: 'Units for all rows'),
                onChanged: (v) => setState(() => m = m.copyWith(unit: v)),
              ),
            ),
            _field(
              'Price per unit',
              DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: m.price,
                items: _columns(none: 'Choose a column'),
                onChanged: (v) => setState(() => m = m.copyWith(price: v)),
              ),
            ),
          ],
          Text(
            'A negative value, yes in the “I owe this” column, or a debt type such as Mortgage is read as something you owe. '
            'Types are matched by words like Savings, Stocks, Gold or Home loan, and account types by names like FD, PPF, Cash ISA or 401(k). Anything else becomes Other. '
            'Money added is the new money put in since the entry before, and any row of a date can give it. '
            'A quantity and a price, such as 20 grams of gold at 7,500 a gram, are kept for gold, crypto, stocks and other types that can be entered that way, and the value is worked out from them. Units can be grams, kilograms, troy ounces, tolas or units.',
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
                  if (m.added >= 0 && n > 0)
                    Text(switch (check.datesWithAdded.length) {
                      0 => 'None of the entries has money added.',
                      1 => 'One entry has money added.',
                      final k => '$k entries have money added.',
                    }, style: TextStyle(color: c.muted)),
                  if (m.quantity >= 0 && n > 0)
                    Text(switch (check.rows
                        .where((r) => r.item.holding != null)
                        .length) {
                      0 => 'No item has a weight or units.',
                      1 => 'One item has a weight or units.',
                      final k => '$k items have a weight or units.',
                    }, style: TextStyle(color: c.muted)),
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
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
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
