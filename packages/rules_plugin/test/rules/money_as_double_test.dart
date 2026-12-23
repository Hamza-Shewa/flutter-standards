import 'package:flutter_standards_rules/src/rules/money_as_double.dart';
import 'package:test/test.dart';

import '../rule_tester.dart';

void main() {
  final tester = ruleTester(MoneyAsDouble.new);

  test('reports fields, parameters, variables and return types', () async {
    await tester.check('''
class Order {
  Order(this.totalPrice);
  final double [!totalPrice!];
  double? [!deliveryFee!];
  double get [!balance!] => 0;
  Future<double> [!fetchBalance!]() async => 0;
  void pay(double [!amount!], {double? [!tip_amount!]}) {}
}
double [!commissionFor!](int count) {
  final [!price!] = 1.5;
  return price;
}
''', message: 'money stored as a double');
  });

  test('reports total only next to a money word', () async {
    await tester.check('''
double [!totalPaid!] = 0;
double totalTime = 0;
double paidHours = 0;
double total = 0;
''');
  });

  test('accepts money in another type', () async {
    await tester.check('''
int amount = 0;
String price = '';
List<int> fees = [];
''');
  });

  test('accepts sizes, effects and rates', () async {
    await tester.check('''
double blurAmount = 0;
double priceFontSize = 0;
double balanceCardHeight = 0;
double feePercentage = 0;
''');
  });

  test('matches whole words only', () async {
    await tester.check('''
double feedback = 0;
double coffee = 0;
double paramount = 0;
''');
  });

  test('reports collections, streams and records of doubles', () async {
    await tester.check('''
import 'dart:async';
List<double> [!prices!] = [];
Set<double> [!fees!] = {};
Iterable<double> [!costs!] = [];
Map<String, double> [!balanceByDay!] = {};
Future<List<double>> [!fetchPrices!]() async => [];
FutureOr<double> [!fetchPrice!]() => 0;
Stream<double> [!balances!](Stream<double> source) => source;
({double [!amount!], int count}) order() => throw '';
(double [!price!], int) item() => throw '';
''');
  });

  test('accepts collections whose values are not doubles', () async {
    await tester.check('''
Map<double, String> priceLabels = {};
List<int> prices = [];
({int amount, double width}) order() => throw '';
''');
  });

  for (final name in [
    'amountColumn',
    'priceTop',
    'priceBottom',
    'balanceTurns',
    'amountInLiters',
    'amountInKg',
  ]) {
    test('accepts $name', () => tester.check('double $name = 0;'));
  }
}
