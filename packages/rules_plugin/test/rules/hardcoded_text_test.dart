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

  test('accepts the format of a number, a date and an email address', () async {
    await tester.check('''
$_import
const a = InputDecoration(hintText: ' 05XX XXX XXX');
const b = InputDecoration(hintText: ' X XXXX XXX');
const c = InputDecoration(hintText: 'DD/MM/YYYY');
const d = InputDecoration(hintText: 'yyyy-MM-dd');
const e = InputDecoration(hintText: 'name@example.com');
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

  for (final name in [
    'description',
    'hint',
    'label',
    'message',
    'subtitle',
    'text',
    'title',
    'tooltip',
    'placeholder',
    'caption',
    'heading',
    'body',
    'content',
  ]) {
    test('knows that $name shows text', () async {
      await tester.check('''
$_import
class Box extends StatelessWidget {
  const Box({super.key, String? $name});
}
const a = Box($name: [!'Pay now'!]);
''');
    });
  }

  test('looks inside switch and +', () async {
    await tester.check('''
$_import
Widget a(int step) => Text(switch (step) {
  0 => [!'Start'!],
  _ => [!'End'!],
});
Widget b(String name) => Text([!'Hello '!] + name);
''');
  });

  test('reports text given to code that gets a BuildContext', () async {
    await tester.check('''
$_import
void showErrorDialog(BuildContext context, {String? title, String? code}) {}
class Toast {
  static void show(BuildContext? context, String message) {}
}
void a(BuildContext context) {
  showErrorDialog(context, title: [!'Transfer failed'!], code: 'Not text');
  Toast.show(context, [!'Try again'!]);
}
''');
  });

  test('reports text given to an extension on BuildContext', () async {
    await tester.check('''
$_import
extension on BuildContext {
  void showError(String message) {}
  String translate(String text) => text;
}
void a(BuildContext context) {
  context.showError([!'Transfer failed'!]);
  context.showError(context.translate('Transfer failed'));
}
''');
  });

  test('accepts text that a function with a context looks up', () async {
    await tester.check('''
$_import
String translate(BuildContext context, String text) => text;
Widget a(BuildContext context) => Text(translate(context, 'Pay now'));
''');
  });

  test('accepts text given to other functions', () async {
    await tester.check('''
$_import
void log(String message) {}
void copy(BuildContext context, String data) {}
void a(BuildContext context) {
  log('Page opened');
  copy(context, 'Some data');
}
''');
  });

  test('reports what a validator returns', () async {
    await tester.check('''
$_import
final a = TextFormField(
  validator: (v) => v!.isEmpty ? [!'Enter an amount'!] : null,
);
final b = TextFormField(
  validator: (v) {
    if (v == null) return [!'Enter a name'!];
    final parts = [v].map((e) {
      return 'Not shown';
    });
    return parts.isEmpty ? [!'Too short'!] : null;
  },
);
''');
  });

  test('accepts a validator that looks its text up or is no UI', () async {
    await tester.check('''
$_import
String translate(String key) => key;
class Rule {
  const Rule({String? Function(String)? validator});
}
final a = TextFormField(validator: (v) => translate('Enter an amount'));
final b = TextFormField(validator: (v) => v == 'Old value' ? '' : null);
final c = Rule(validator: (v) => 'Not on a screen');
''');
  });

  test('reports a constant where it is shown', () async {
    await tester.check('''
$_import
const payNow = 'Pay now';
class Labels {
  static const pay = 'Pay';
  static const key = 'cart.page.pay';
  static final now = 'Pay now';
}
const a = Text([!payNow!]);
const b = Text([!Labels.pay!]);
const c = Text(Labels.key);
final d = Text(Labels.now);
Widget e() {
  const text = 'Pay';
  return const Text([!text!]);
}
''');
  });

  test('reports the default value of a text parameter', () async {
    await tester.check('''
$_import
class NameField extends StatelessWidget {
  const NameField({
    super.key,
    this.hintText = [!'Type your name'!],
    String title = [!'Name'!],
    this.route = 'Name page',
  });
  final String hintText;
  final String route;
}
class CityField extends NameField {
  const CityField({super.hintText = [!'Type your city'!]});
}
Widget a({String title = 'Name'}) => Text(title);
class LogEntry {
  const LogEntry({this.title = 'Started now'});
  final String title;
}
''');
  });

  test('accepts names that only developers or the system see', () async {
    await tester.check('''
$_import
const a = Focus(debugLabel: 'Card');
const b = MaterialApp(title: 'Shop');
const c = CupertinoApp(title: 'Shop');
const d = WidgetsApp(title: 'Shop');
''');
  });

  test('accepts one Latin letter next to a value', () async {
    await tester.check('''
$_import
Widget a(int count) => Text('x\$count');
Widget b(String version) => Text('v\$version (\$version)');
const c = Text('v1.2');
''');
  });

  test('reports one letter alone, and words of one letter', () async {
    await tester.check('''
$_import
const a = Text([!'A'!]);
Widget b(String x, String y) => Text([!'\$x و \$y'!]);
Widget c(int count) => Text([!'\$count kg'!]);
''');
  });
}
