import 'package:flutter_standards_rules/src/rules/semantic_id_format.dart';
import 'package:test/test.dart';

import '../rule_tester.dart';

const _import = "import 'package:flutter/material.dart';";

void main() {
  final tester = ruleTester(SemanticIdFormat.new);

  for (final id in [
    'pay',
    '',
    'Cart.page.pay',
    'cart.page.payButton',
    'cart.page.pay-button',
    'cart.page.pay button',
    'cart..pay',
    '.cart.pay',
    'cart.pay.',
    'cart.page.l92',
    'cart.l7.pay',
  ]) {
    test("reports '$id'", () async {
      await tester.check('''
$_import
const a = Semantics(identifier: [!'$id'!]);
''', message: "'$id'");
    });
  }

  for (final id in [
    'cart.page.pay',
    'kit.button',
    'cart.page_2.pay_button3',
    'cart.page.l92a',
    'cart.page.label2',
  ]) {
    test("accepts '$id'", () async {
      await tester.check('''
$_import
const a = Semantics(identifier: '$id');
''');
    });
  }

  test('checks every id parameter, in conditions too', () async {
    await tester.check('''
$_import
import 'package:shop_kit/shop_kit.dart';
const a = Text('', semanticsIdentifier: [!'Total'!]);
Widget b(bool paid) => KitButton(
  semanticsIdentifier: paid ? 'cart.page.paid' : [!'Unpaid'!],
);
''');
  });

  test('treats an interpolated value as any valid text', () async {
    await tester.check('''
$_import
Widget a(String prefix, String id) => Column(
  children: [
    Semantics(identifier: '\$prefix.pay'),
    Semantics(identifier: '\${prefix}_pay'),
    Semantics(identifier: 'cart.item_\$id'),
    Semantics(identifier: prefix),
    Semantics(identifier: [!'Cart.\$id'!]),
  ],
);
''');
  });

  test('knows that an int brings no dot', () async {
    await tester.check('''
$_import
Widget a(int index) => Column(
  children: [
    Semantics(identifier: [!'item_\$index'!]),
    Semantics(identifier: 'cart.item_\$index'),
  ],
);
''');
  });

  test('ignores an identifier that is not a semantic id', () async {
    await tester.check('''
class Product {
  const Product({required String identifier});
}
const a = Product(identifier: 'Blue Shirt');
''');
  });

  test('checks an id that is kept in a constant', () async {
    await tester.check('''
$_import
const total = 'Total';
class Ids {
  static const pay = 'CartPay.l92';
  static const add = 'cart.page.add';
  static const page = 'cart.page';
}
const a = Semantics(identifier: [!Ids.pay!]);
const b = Semantics(identifier: [!total!]);
const c = Semantics(identifier: Ids.add);
const d = Semantics(identifier: Ids.page + '.pay');
''');
  });
}
