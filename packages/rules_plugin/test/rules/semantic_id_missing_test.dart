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

  for (final name in [
    'onChanged',
    'onDateChanged',
    'onDismissed',
    'onDoubleTap',
    'onExpansionChanged',
    'onFieldSubmitted',
    'onHorizontalDragEnd',
    'onLongPress',
    'onPressed',
    'onSelected',
    'onSelectionChanged',
    'onSubmitted',
    'onTap',
    'onTapDown',
    'onTapUp',
    'onVerticalDragEnd',
  ]) {
    test('knows that $name reacts to the user', () async {
      await tester.check('''
$_import
class Box extends StatelessWidget {
  const Box({super.key, VoidCallback? $name, String? semanticId});
}
void go() {}
const a = [!Box!]($name: go);
const b = Box($name: null);
''');
    });
  }

  for (final name in [
    'BackButton',
    'CloseButton',
    'CupertinoTextField',
    'Dismissible',
    'DropdownMenu',
    'EditableText',
    'ExpansionTile',
    'PopupMenuButton',
    'Radio',
    'RadioListTile',
    'TabBar',
    'TextField',
    'TextFormField',
  ]) {
    test('reports $name without a callback', () async {
      await tester.check('''
$_import
const a = [!$name!]();
const b = Semantics(identifier: 'cart.page.item', child: $name());
''');
    });
  }

  for (final (name, argument) in [
    ('AbsorbPointer', 'absorbing'),
    ('ExcludeSemantics', 'excluding'),
    ('IgnorePointer', 'ignoring'),
  ]) {
    test('knows that $name hides a control', () async {
      await tester.check('''
$_import
void go() {}
const a = $name(child: IconButton(onPressed: go));
const b = $name($argument: true, child: IconButton(onPressed: go));
const c = $name($argument: false, child: [!IconButton!](onPressed: go));
''');
    });
  }

  test('reports the options of a RadioGroup, not the group', () async {
    await tester.check('''
$_import
void go(int? value) {}
const a = RadioGroup<int>(onChanged: go, child: [!Radio<int>!]());
const b = Radio<int>(onChanged: null);
const c = Radio<int>(enabled: false);
''');
  });

  test('accepts an area where text can be selected', () async {
    await tester.check('''
$_import
void go(String? text) {}
const a = SelectionArea(onSelectionChanged: go, child: Text(''));
''');
  });

  test('reports a link in a text', () async {
    await tester.check('''
$_import
void go() {}
final a = Text.rich([!TextSpan!](recognizer: TapGestureRecognizer()..onTap = go));
final b = Text.rich(
  TextSpan(
    recognizer: TapGestureRecognizer()..onTap = go,
    semanticsIdentifier: 'cart.page.terms',
  ),
);
final c = Semantics(
  identifier: 'cart.page.terms',
  child: Text.rich(TextSpan(recognizer: TapGestureRecognizer()..onTap = go)),
);
const d = Text.rich(TextSpan(text: '', recognizer: null));
''');
  });

  test('accepts unfocus as the callback itself', () async {
    await tester.check('''
$_import
void go() {}
Widget a(BuildContext context) =>
    GestureDetector(onTap: FocusScope.of(context).unfocus);
Widget b(BuildContext context, bool open) => [!GestureDetector!](
  onTap: open ? go : FocusScope.of(context).unfocus,
);
''');
  });

  test('accepts a helper that is used twice below one id', () async {
    await tester.check('''
$_import
void go() {}
class Page extends StatelessWidget {
  Widget build(BuildContext context) => Semantics(
    identifier: 'cart.page.pay',
    child: _row(),
  );
  Widget _row() => Column(children: [_button(), _button()]);
  Widget _button() => IconButton(onPressed: go);
}
''');
  });

  test('follows a local function to where it is used', () async {
    await tester.check('''
$_import
void go() {}
Widget a() {
  Widget button() => IconButton(onPressed: go);
  return Semantics(identifier: 'cart.page.pay', child: button());
}
Widget b() {
  Widget button() => [!IconButton!](onPressed: go);
  return Column(
    children: [
      Semantics(identifier: 'cart.page.pay', child: button()),
      button(),
    ],
  );
}
''');
  });

  test('follows a variable or field that is set later', () async {
    await tester.check('''
$_import
void go() {}
Widget a(bool paid) {
  Widget button;
  if (paid) {
    button = IconButton(onPressed: go);
  } else {
    button = GestureDetector(onTap: go);
  }
  return Semantics(identifier: 'cart.page.pay', child: button);
}
Widget b() {
  Widget? button;
  void fill() {
    button = IconButton(onPressed: go);
  }
  fill();
  return Semantics(identifier: 'cart.page.pay', child: button);
}
Widget c() {
  Widget button;
  button = [!IconButton!](onPressed: go);
  return button;
}
class PageState extends State<StatefulWidget> {
  Widget? _button;
  final _other = IconButton(onPressed: go);
  void initState() {
    _button = IconButton(onPressed: go);
  }
  Widget build(BuildContext context) => Column(
    children: [
      Semantics(identifier: 'cart.page.pay', child: _button),
      Semantics(identifier: 'cart.page.other', child: _other),
    ],
  );
}
''');
  });

  test('accepts a wrapper that gives its child an id', () async {
    await tester.check('''
$_import
void go() {}
class TestId extends StatelessWidget {
  const TestId({super.key, String? semanticId, Widget? child, Widget? trailing});
}
const a = TestId(
  semanticId: 'cart.page.pay',
  child: Column(children: [IconButton(onPressed: go)]),
);
const b = TestId(child: [!IconButton!](onPressed: go));
const c = TestId(
  semanticId: 'cart.page.row',
  trailing: [!IconButton!](onPressed: go),
);
''');
  });

  test('accepts an extension call that gives an id', () async {
    await tester.check('''
$_import
void go() {}
extension on Widget {
  Widget withId(String? semanticId) => this;
  Widget named({String? identifier}) => this;
  Widget padded(String size) => this;
}
final a = IconButton(onPressed: go).withId('cart.page.pay');
final b = IconButton(onPressed: go).named(identifier: 'cart.page.pay');
final c = [!IconButton!](onPressed: go).padded('small');
final d = [!IconButton!](onPressed: go).withId(null);
''');
  });
}
