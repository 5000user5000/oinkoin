import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/records/amount_selector/logic/amount-entry.dart';
import 'package:piggybank/records/amount_selector/logic/evaluate_expression.dart';
import 'package:piggybank/theme/astra-colors.dart';

/// Calculator-style keypad of the add-record page. Edits [entry] in place and
/// reports every change.
class AmountKeypad extends StatelessWidget {
  const AmountKeypad({
    super.key,
    required this.entry,
    required this.onChanged,
    this.keyHeight = 48,
  });

  final AmountEntry entry;
  final VoidCallback onChanged;
  final double keyHeight;

  static const _rows = [
    ['7', '8', '9', '÷'],
    ['4', '5', '6', 'X'],
    ['1', '2', '3', '-'],
    ['00', '0', '<', '+'],
  ];

  void _press(String key) {
    HapticFeedback.selectionClick();
    final operator = CalculatorOperator.fromString(key);
    if (operator != null) {
      entry.operator(operator);
    } else if (key == '<') {
      entry.backspace();
    } else if (key == '00' && entry.decimalDigits > 0) {
      entry.point();
    } else {
      entry.digits(key);
    }
    onChanged();
  }

  String _label(String key) => switch (key) {
    'X' => '×',
    '-' => '−',
    '00' when entry.decimalDigits > 0 => getDecimalSeparator(),
    _ => key,
  };

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: colors.pad,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (r, row) in _rows.indexed)
            Padding(
              padding: EdgeInsets.only(top: r == 0 ? 0 : 6),
              child: Row(
                children: [
                  for (final (c, key) in row.indexed)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(left: c == 0 ? 0 : 6),
                        child: _key(colors, key),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _key(AstraColors colors, String key) {
    final erase = key == '<';
    final action = erase || CalculatorOperator.fromString(key) != null;
    return Semantics(
      button: true,
      label: erase ? 'Delete'.i18n : null,
      child: Material(
        color: action ? colors.accentSoft : colors.key,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _press(key),
          onLongPress: erase
              ? () {
                  entry.clear();
                  onChanged();
                }
              : null,
          child: SizedBox(
            height: keyHeight,
            child: Center(
              child: erase
                  ? Icon(Icons.backspace_outlined, size: 21, color: colors.ink)
                  : Text(
                      _label(key),
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontSize: 22,
                        color: colors.ink,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
