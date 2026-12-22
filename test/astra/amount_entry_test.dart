import 'package:flutter_test/flutter_test.dart';
import 'package:piggybank/records/amount_selector/logic/amount-entry.dart';
import 'package:piggybank/records/amount_selector/logic/evaluate_expression.dart';

void main() {
  AmountEntry type(String keys, {int decimals = 2}) {
    final entry = AmountEntry(decimalDigits: decimals);
    for (final key in keys.split('')) {
      switch (key) {
        case '.':
          entry.point();
        case '+':
          entry.operator(CalculatorOperator.add);
        case '-':
          entry.operator(CalculatorOperator.subtract);
        case '*':
          entry.operator(CalculatorOperator.multiply);
        case '/':
          entry.operator(CalculatorOperator.divide);
        case '<':
          entry.backspace();
        default:
          entry.digits(key);
      }
    }
    return entry;
  }

  test('adds up what was typed', () {
    expect(type('120').value, 120);
    expect(type('120+30').value, 150);
    expect(type('100/4').value, 25);
    expect(type('12<5').value, 15);
    expect(type('1.5+1.5').value, 3);
  });

  test('never yields an amount that cannot be saved', () {
    expect(type('').value, isNull);
    expect(type('0').value, isNull);
    expect(type('5/0').value, isNull);
    expect(type('5-9').value, isNull);
  });

  test('a dangling operator does not break the amount', () {
    expect(type('50+').value, 50);
    expect(type('50+*2').value, 100);
  });

  test('a dangling point does not break the amount', () {
    expect(type('12.').value, 12);
    expect(type('.5').value, .5);
  });

  test('multiplies before adding', () => expect(type('2+3*4').value, 14));

  test('whole currencies take no fractions', () {
    expect(type('12.5', decimals: 0).value, 125);
    expect(type('10/3', decimals: 0).value, 3);
  });

  test('typing without end stays bounded', () {
    expect(type('9' * 200).value, 9999999999);
    expect(type('1+' * 200).value, lessThan(1e11));
  });
}
