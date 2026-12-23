import 'package:flutter_standards_rules/src/rules/money_as_double.dart';
import 'package:test/test.dart';

import 'rule_tester.dart';

const _bad = 'double [!amount!] = 0;';
const _ignored = 'double amount = 0;';

// Any rule will do: these checks are shared by all of them.
void main() {
  final tester = ruleTester(MoneyAsDouble.new);

  test('runs on lib', () => tester.check(_bad, path: 'lib/src/order.dart'));

  for (final path in [
    'test/order_test.dart',
    'integration_test/order_test.dart',
    'tool/order.dart',
    'lib/order.g.dart',
    'lib/order.freezed.dart',
  ]) {
    test('skips $path', () => tester.check(_ignored, path: path));
  }

  test('skips a file whose header says it is generated', () async {
    await tester.check('// GENERATED CODE - DO NOT MODIFY BY HAND\n$_ignored');
  });

  test('runs on a library that has a generated part', () async {
    tester.newFile(
      '${tester.testPackageLibPath}/order.g.dart',
      "part of 'order.dart';\ndouble price = 0;",
    );
    await tester.check("part 'order.g.dart';\n$_bad", path: 'lib/order.dart');
  });
}
