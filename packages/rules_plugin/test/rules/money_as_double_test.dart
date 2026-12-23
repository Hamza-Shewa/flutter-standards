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
}
