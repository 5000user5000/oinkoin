import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/records/amount_selector/logic/evaluate_expression.dart';

/// What the user typed on the add-record keypad: numbers joined by operators.
///
/// Holds plain digits and `.` whatever the display locale is, so the value
/// never depends on how grouping or decimal separators are shown.
class AmountEntry {
  AmountEntry({required this.decimalDigits});

  static const _maxIntegerDigits = 10;
  static const _maxTokens = 21;

  int decimalDigits;

  /// Alternating number and operator tokens, starting with a number.
  final List<String> _tokens = [];

  bool get isEmpty => _tokens.isEmpty;
  bool get hasOperator => _tokens.length > 1;
  bool get _endsWithOperator =>
      _tokens.isNotEmpty && CalculatorOperator.fromString(_tokens.last) != null;

  void clear() => _tokens.clear();

  /// Replaces everything with [amount].
  void setValue(double amount) {
    _tokens
      ..clear()
      ..add(_plain(amount.abs()));
  }

  String _plain(double amount) {
    final fixed = amount.toStringAsFixed(decimalDigits);
    return fixed.contains('.')
        ? fixed.replaceFirst(RegExp(r'\.?0+$'), '')
        : fixed;
  }

  void digits(String input) {
    if (_tokens.isEmpty || _endsWithOperator) {
      if (_tokens.length >= _maxTokens) return;
      _tokens.add('');
    }
    var number = _tokens.last;
    for (final digit in input.split('')) {
      final point = number.indexOf('.');
      if (point < 0 && number.length >= _maxIntegerDigits) break;
      if (point >= 0 && number.length - point > decimalDigits) break;
      number = number == '0' ? digit : number + digit;
    }
    // "00" on an empty number is just zero.
    _tokens.last = number.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  }

  void point() {
    if (decimalDigits == 0) return;
    if (_tokens.isEmpty || _endsWithOperator) digits('0');
    if (!_tokens.last.contains('.')) _tokens.last += '.';
  }

  void operator(CalculatorOperator operator) {
    if (_tokens.isEmpty) return;
    if (_endsWithOperator) {
      _tokens.last = operator.symbol;
    } else if (_tokens.length < _maxTokens) {
      _tokens.add(operator.symbol);
    }
  }

  void backspace() {
    if (_tokens.isEmpty) return;
    final last = _tokens.last;
    if (last.length <= 1) {
      _tokens.removeLast();
    } else {
      _tokens.last = last.substring(0, last.length - 1);
    }
  }

  /// The result, or null when there is nothing to save: empty, a division by
  /// zero, or a total that is not a positive amount.
  double? get value {
    final result = _evaluate();
    if (result == null || !result.isFinite) return null;
    final rounded = double.parse(result.toStringAsFixed(decimalDigits));
    return rounded > 0 && rounded < 1e13 ? rounded : null;
  }

  double? _evaluate() {
    final tokens = _endsWithOperator
        ? _tokens.sublist(0, _tokens.length - 1)
        : _tokens;
    if (tokens.isEmpty) return null;
    // Products are folded into [term] first, then added to [total].
    double total = 0;
    double term = double.parse(tokens.first);
    var sign = 1;
    for (var i = 1; i < tokens.length; i += 2) {
      final operator = CalculatorOperator.fromString(tokens[i])!;
      final number = double.parse(tokens[i + 1]);
      switch (operator) {
        case CalculatorOperator.multiply:
          term *= number;
        case CalculatorOperator.divide:
          if (number == 0) return null;
          term /= number;
        case CalculatorOperator.add || CalculatorOperator.subtract:
          total += sign * term;
          term = number;
          sign = operator == CalculatorOperator.add ? 1 : -1;
      }
    }
    return total + sign * term;
  }

  /// The typed expression with local separators, for display.
  String get expression => [
    for (final token in _tokens)
      switch (CalculatorOperator.fromString(token)) {
        CalculatorOperator.add => ' + ',
        CalculatorOperator.subtract => ' − ',
        CalculatorOperator.multiply => ' × ',
        CalculatorOperator.divide => ' ÷ ',
        null => _localized(token),
      },
  ].join();

  static String _localized(String number) {
    final parts = number.split('.');
    final grouped = parts.first.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+$)'),
      (_) => getGroupingSeparator(),
    );
    return parts.length == 1
        ? grouped
        : '$grouped${getDecimalSeparator()}${parts[1]}';
  }
}
