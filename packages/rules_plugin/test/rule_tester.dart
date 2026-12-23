import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:flutter_standards_rules/src/standard_rule.dart';
import 'package:test/test.dart';

/// Creates a tester for one rule that is reset for every test in the file.
RuleTester ruleTester(StandardRule Function() create) {
  final tester = RuleTester(create);
  setUp(tester.setUp);
  tearDown(tester.tearDown);
  return tester;
}

/// Stubs of packages that store or load data; each has a class `Store`.
const storePackages = [
  'flutter_secure_storage',
  'hive',
  'hive_ce',
  'hive_ce_flutter',
  'hive_flutter',
  'http',
  'shared_preferences',
  'sqflite',
];

/// Runs one rule over small sources, with stubs in place of the real packages.
class RuleTester extends AnalysisRuleTest {
  RuleTester(this.create);

  final StandardRule Function() create;

  @override
  void setUp() {
    rule = create();
    newPackage('flutter')
      ..addFile('lib/material.dart', _flutter)
      ..addFile('lib/widgets.dart', "export 'material.dart';");
    newPackage('bloc').addFile('lib/bloc.dart', _bloc);
    newPackage('dio').addFile('lib/dio.dart', 'class Dio {}');
    for (final name in storePackages) {
      newPackage(name).addFile('lib/$name.dart', 'class Store {}');
    }
    newPackage('shop_kit')
      ..addFile('lib/data_sources/shop_api.dart', 'class ShopApi {}')
      ..addFile('lib/shop_kit.dart', _shopKit);
    super.setUp();
  }

  /// Expects a diagnostic on each part of [code] between `[!` and `!]`, and
  /// nothing else. A [message] must be part of each of them.
  Future<void> check(String code, {String? path, String? message}) async {
    final plain = StringBuffer();
    var start = 0;
    final expected = [
      for (final match in _marker.allMatches(code))
        () {
          plain.write(code.substring(start, match.start));
          final offset = plain.length;
          plain.write(match[1]);
          start = match.end;
          return lint(
            offset,
            match[1]!.length,
            messageContainsAll: [?message],
            correctionContains: RegExp('.'),
          );
        }(),
    ];
    plain.write(code.substring(start));
    final file = newFile(
      path == null ? testFilePath : '$testPackageRootPath/$path',
      plain.toString(),
    );
    await assertDiagnosticsInFile(file.path, expected);
  }
}

final _marker = RegExp(r'\[!(.*?)!\]', dotAll: true);

const _bloc = '''
abstract class BlocBase<State> {
  BlocBase(this.state);
  final State state;
}
abstract class Bloc<Event, State> extends BlocBase<State> {
  Bloc(super.state);
}
abstract class Cubit<State> extends BlocBase<State> {
  Cubit(super.state);
}
''';

/// A package of shared widgets, like the ones that apps depend on.
const _shopKit = '''
import 'package:flutter/material.dart';

class KitButton extends StatelessWidget {
  const KitButton({super.key, this.onPressed, this.semanticsIdentifier});
  final VoidCallback? onPressed;
  final String? semanticsIdentifier;
}
class KitChip extends StatelessWidget {
  const KitChip({super.key, this.onTap});
  final VoidCallback? onTap;
}
''';

const _flutter = '''
typedef VoidCallback = void Function();
typedef ValueChanged<T> = void Function(T value);

class Key {
  const Key(String value);
}
abstract class BuildContext {}
class GlobalKey {
  BuildContext? get currentContext => null;
}
abstract class Widget {
  const Widget({this.key});
  final Key? key;
}
abstract class StatelessWidget extends Widget {
  const StatelessWidget({super.key});
}
abstract class StatefulWidget extends Widget {
  const StatefulWidget({super.key});
}
abstract class State<T extends StatefulWidget> {
  late T widget;
}

class FocusNode {}
class FocusScopeNode {
  void unfocus() {}
  void requestFocus(FocusNode node) {}
}
class FocusScope {
  static FocusScopeNode of(BuildContext context) => FocusScopeNode();
}
class TextEditingController {
  TextEditingController({String? text});
}

abstract class InlineSpan {
  const InlineSpan({this.semanticsIdentifier});
  final String? semanticsIdentifier;
}
class TapGestureRecognizer {
  VoidCallback? onTap;
}
class TextSpan extends InlineSpan {
  const TextSpan({
    this.text,
    this.children,
    TapGestureRecognizer? recognizer,
    super.semanticsIdentifier,
  });
  final String? text;
  final List<InlineSpan>? children;
}
class Text extends StatelessWidget {
  const Text(String this.data, {super.key, this.semanticsIdentifier});
  const Text.rich(InlineSpan span, {super.key, this.semanticsIdentifier})
    : data = null;
  final String? data;
  final String? semanticsIdentifier;
}
class SelectableText extends StatelessWidget {
  const SelectableText(this.data, {super.key});
  final String data;
}
class RichText extends StatelessWidget {
  const RichText({super.key, required InlineSpan text});
}
class InputDecoration {
  const InputDecoration({
    String? labelText,
    String? hintText,
    String? helperText,
    String? errorText,
  });
}
class BottomNavigationBarItem {
  const BottomNavigationBarItem({String? label});
}
class Image extends StatelessWidget {
  const Image.asset(String name, {super.key, String? semanticLabel});
}

class Column extends StatelessWidget {
  const Column({super.key, List<Widget> children = const []});
}
class Builder extends StatelessWidget {
  const Builder({super.key, required Widget Function(BuildContext) builder});
}
class Semantics extends StatelessWidget {
  const Semantics({super.key, String? identifier, String? label, Widget? child});
}
class ExcludeSemantics extends StatelessWidget {
  const ExcludeSemantics({super.key, bool excluding = true, Widget? child});
}
class IgnorePointer extends StatelessWidget {
  const IgnorePointer({super.key, bool ignoring = true, Widget? child});
}
class AbsorbPointer extends StatelessWidget {
  const AbsorbPointer({super.key, bool absorbing = true, Widget? child});
}
class Focus extends StatelessWidget {
  const Focus({super.key, String? debugLabel, Widget? child});
}
class WidgetsApp extends StatefulWidget {
  const WidgetsApp({super.key, String? title});
}
class MaterialApp extends StatefulWidget {
  const MaterialApp({super.key, String? title});
}
class CupertinoApp extends StatefulWidget {
  const CupertinoApp({super.key, String? title});
}
class Form extends StatefulWidget {
  const Form({super.key, VoidCallback? onChanged, required Widget child});
}
class GestureDetector extends StatelessWidget {
  const GestureDetector({
    super.key,
    VoidCallback? onTap,
    VoidCallback? onLongPress,
    void Function(Object details)? onHorizontalDragEnd,
    bool excludeFromSemantics = false,
    Widget? child,
  });
}
class IconButton extends StatelessWidget {
  const IconButton({super.key, VoidCallback? onPressed, String? tooltip});
}
class TextField extends StatefulWidget {
  const TextField({
    super.key,
    TextEditingController? controller,
    InputDecoration? decoration,
    ValueChanged<String>? onChanged,
    bool? enabled,
  });
}
class TextFormField extends StatefulWidget {
  const TextFormField({super.key, String? Function(String?)? validator});
}
class EditableText extends StatefulWidget {
  const EditableText({super.key});
}
class CupertinoTextField extends StatefulWidget {
  const CupertinoTextField({super.key, String? placeholder});
}
class RadioGroup<T> extends StatefulWidget {
  const RadioGroup({super.key, ValueChanged<T?>? onChanged, Widget? child});
}
class Radio<T> extends StatefulWidget {
  const Radio({super.key, ValueChanged<T?>? onChanged, bool? enabled});
}
class RadioListTile<T> extends StatefulWidget {
  const RadioListTile({super.key, ValueChanged<T?>? onChanged});
}
class SelectionArea extends StatefulWidget {
  const SelectionArea({
    super.key,
    ValueChanged<String?>? onSelectionChanged,
    Widget? child,
  });
}
class BackButton extends IconButton {
  const BackButton({super.key, super.onPressed});
}
class CloseButton extends IconButton {
  const CloseButton({super.key, super.onPressed});
}
class Dismissible extends StatefulWidget {
  const Dismissible({super.key, Widget? child});
}
class DropdownMenu<T> extends StatefulWidget {
  const DropdownMenu({super.key});
}
class ExpansionTile extends StatefulWidget {
  const ExpansionTile({super.key, List<Widget> children = const []});
}
class PopupMenuButton<T> extends StatefulWidget {
  const PopupMenuButton({super.key, bool enabled = true});
}
class TabBar extends StatefulWidget {
  const TabBar({super.key});
}
''';
