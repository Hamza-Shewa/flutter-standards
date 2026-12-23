import 'package:flutter_standards_rules/src/rules/hardcoded_text.dart';
import 'package:test/test.dart';

import '../rule_tester.dart';

const _import = "import 'package:flutter/material.dart';";

void main() {
  final tester = ruleTester(HardcodedText.new);

  test('reports the text widgets, in any script', () async {
    await tester.check('''
$_import
const a = Text([!'Pay now'!]);
const b = SelectableText([!'ادفع الآن'!]);
const c = RichText(text: TextSpan(text: [!'支付'!]));
const d = Text.rich(TextSpan(children: [TextSpan(text: [!'Pay'!])]));
''');
  });

  test('reports named arguments that show text', () async {
    await tester.check('''
$_import
const a = InputDecoration(
  labelText: [!'Name'!],
  hintText: [!'Your name'!],
  helperText: [!'As on your card'!],
  errorText: [!'Too short'!],
);
const b = IconButton(tooltip: [!'Close'!]);
''');
  });

  test('reports text given to a custom widget', () async {
    await tester.check('''
$_import
class EmptyView extends StatelessWidget {
  const EmptyView({super.key, String? title, String? emptyMessage});
}
const a = EmptyView(title: [!'Orders'!], emptyMessage: [!'No orders'!]);
''');
  });

  test('reports text holders, also in the dot shorthand', () async {
    await tester.check('''
$_import
const a = BottomNavigationBarItem(label: [!'Home'!]);
const b = TextField(decoration: .new(hintText: [!'Your name'!]));
''');
  });

  test('looks inside conditions, ?? and interpolations', () async {
    await tester.check('''
$_import
Widget a(bool paid) => Text(paid ? [!'Paid'!] : [!'Not paid'!]);
Widget b(String? name) => Text(name ?? [!'Guest'!]);
Widget c(int count) => Text([!'\$count items'!]);
''');
  });

  test('accepts text with no letters of its own', () async {
    await tester.check('''
$_import
Widget a(String from, String to) => Text('\$from - \$to');
const b = Text('***\\n123');
const c = Text('');
''');
  });

  test('accepts text that is looked up', () async {
    await tester.check('''
$_import
String translate(String key) => key;
final a = Text(translate('Pay now'));
''');
  });

  test('accepts translation keys, assets, routes and ids', () async {
    await tester.check('''
$_import
const a = Text('cart.page.title', key: Key('Title'));
const b = Image.asset('assets/images/Logo.png');
const c = Semantics(identifier: 'Cart button');
const d = Text('/cart/details');
''');
  });

  test('accepts the format of a number and an email address', () async {
    await tester.check('''
$_import
const a = InputDecoration(hintText: ' 05XX XXX XXX');
const b = InputDecoration(hintText: 'name@example.com');
''');
  });

  test('accepts a title of a class that is not a widget', () async {
    await tester.check('''
class LogEntry {
  const LogEntry({required String title});
}
const a = LogEntry(title: 'Started');
''');
  });
}
