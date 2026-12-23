import 'package:flutter_standards_rules/src/rules/semantic_id_missing.dart';
import 'package:test/test.dart';

import '../rule_tester.dart';

const _import = "import 'package:flutter/material.dart';";

void main() {
  final tester = ruleTester(SemanticIdMissing.new);

  test('reports taps, presses and text fields without an id', () async {
    await tester.check('''
$_import
void go() {}
const a = [!GestureDetector!](onTap: go);
const b = [!GestureDetector!](onLongPress: go);
const c = [!IconButton!](onPressed: go);
const d = [!TextField!]();
''');
    await tester.check('''
$_import
const a = [!IconButton!](onPressed: go);
void go() {}
''', message: "'IconButton'");
  });

  test('accepts a widget that nobody can use', () async {
    await tester.check('''
$_import
void go() {}
const a = IconButton(onPressed: null);
const b = GestureDetector(child: Text(''));
const c = TextField(enabled: false);
const d = GestureDetector(onTap: go, excludeFromSemantics: true);
const e = IgnorePointer(child: IconButton(onPressed: go));
const f = ExcludeSemantics(child: IconButton(onPressed: go));
''');
  });

  test('reports a control that is hidden only sometimes', () async {
    await tester.check('''
$_import
void go() {}
Widget a(bool busy) =>
    IgnorePointer(ignoring: busy, child: [!IconButton!](onPressed: go));
''');
  });

  test('accepts a tap that only closes the keyboard', () async {
    await tester.check('''
$_import
Widget a(BuildContext context) =>
    GestureDetector(onTap: () => FocusScope.of(context).unfocus());
Widget b(BuildContext context) => GestureDetector(
  onTap: () {
    FocusScope.of(context).requestFocus(FocusNode());
  },
);
''');
  });

  test('reports a tap that closes the keyboard and does more', () async {
    await tester.check('''
$_import
void go() {}
Widget a(BuildContext context) => [!GestureDetector!](
  onTap: () {
    go();
    FocusScope.of(context).unfocus();
  },
);
''');
  });

  test('accepts an id on Semantics around the control', () async {
    await tester.check('''
$_import
void go() {}
final a = Semantics(
  identifier: 'cart.page.pay',
  child: Builder(builder: (_) => Column(children: [IconButton(onPressed: go)])),
);
''');
  });

  test('accepts an id on Semantics that is the direct child', () async {
    await tester.check('''
$_import
void go() {}
const a = GestureDetector(
  onTap: go,
  child: Semantics(identifier: 'cart.page.pay'),
);
''');
  });

  test('reports Semantics that has no id', () async {
    await tester.check('''
$_import
void go() {}
const a = Semantics(label: '', child: [!IconButton!](onPressed: go));
const b = Semantics(identifier: null, child: [!IconButton!](onPressed: go));
''');
  });

  test('gives an outer id to the outer control only', () async {
    await tester.check('''
$_import
void go() {}
const a = Semantics(
  identifier: 'cart.page.item',
  child: GestureDetector(onTap: go, child: [!IconButton!](onPressed: go)),
);
''');
  });

  test('reports a custom widget whose id parameter is not passed', () async {
    await tester.check('''
import 'package:shop_kit/shop_kit.dart';
void go() {}
const a = [!KitButton!](onPressed: go);
const b = [!KitButton!](onPressed: go, semanticsIdentifier: null);
const c = KitButton(onPressed: go, semanticsIdentifier: 'cart.page.pay');
const d = KitButton();
''');
  });

  test('reports a widget of another package that takes no id', () async {
    await tester.check('''
$_import
import 'package:shop_kit/shop_kit.dart';
void go() {}
const a = [!KitChip!](onTap: go);
const b = Semantics(identifier: 'cart.page.chip', child: KitChip(onTap: go));
''');
  });

  test('reports a widget of this package inside it, not where used', () async {
    await tester.check('''
$_import
class PayButton extends StatelessWidget {
  const PayButton({super.key, this.onTap});
  final VoidCallback? onTap;
  Widget build(BuildContext context) => [!GestureDetector!](onTap: onTap);
}
void go() {}
const a = PayButton(onTap: go);
''');
  });

  test('accepts a wrapper that forwards its own id', () async {
    await tester.check('''
$_import
import 'package:shop_kit/shop_kit.dart';
class PayButton extends StatelessWidget {
  const PayButton({super.key, this.onTap, required this.semanticsIdentifier});
  final VoidCallback? onTap;
  final String semanticsIdentifier;
  Widget build(BuildContext context) =>
      KitButton(onPressed: onTap, semanticsIdentifier: semanticsIdentifier);
}
class PayBox extends StatelessWidget {
  const PayBox({super.key, this.onTap, required this.semanticsIdentifier});
  final VoidCallback? onTap;
  final String semanticsIdentifier;
  Widget build(BuildContext context) {
    final box = GestureDetector(onTap: onTap);
    return Semantics(identifier: semanticsIdentifier, child: box);
  }
}
''');
  });

  test('follows a helper method to where it is used', () async {
    await tester.check('''
$_import
void go() {}
class Page extends StatelessWidget {
  Widget build(BuildContext context) => Column(
    children: [
      Semantics(identifier: 'cart.page.pay', child: _always()),
      Semantics(identifier: 'cart.page.add', child: _sometimes()),
      _sometimes(),
    ],
  );
  Widget _always() => IconButton(onPressed: go);
  Widget _sometimes() => [!IconButton!](onPressed: go);
}
''');
  });

  test('stops at helper methods that call each other', () async {
    await tester.check('''
$_import
void go() {}
class Page extends StatelessWidget {
  Widget _a() => Column(children: [_b(), [!IconButton!](onPressed: go)]);
  Widget _b() => _a();
}
''');
  });

  test('accepts a form, because its fields have their own ids', () async {
    await tester.check('''
$_import
void go() {}
const a = Form(onChanged: go, child: Text(''));
''');
  });

  test('treats a widget that takes a text controller as a field', () async {
    await tester.check('''
$_import
class CodeField extends StatelessWidget {
  const CodeField({
    super.key,
    required TextEditingController controller,
    String? semanticId,
  });
}
final a = [!CodeField!](controller: TextEditingController());
''');
  });
}
