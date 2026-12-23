import 'package:flutter_standards_rules/src/rules/context_in_bloc.dart';
import 'package:test/test.dart';

import '../rule_tester.dart';

const _imports = '''
import 'package:bloc/bloc.dart';
import 'package:flutter/material.dart';
''';

void main() {
  final tester = ruleTester(ContextInBloc.new);

  test('reports a parameter and a field', () async {
    await tester.check('''
$_imports
class CartBloc extends Bloc<int, int> {
  CartBloc(this.context) : super(0);
  final [!BuildContext!] context;
  void open([!BuildContext?!] other) {}
}
''');
  });

  test('reports an indirect subclass of Cubit', () async {
    await tester.check('''
$_imports
abstract class BaseCubit extends Cubit<int> {
  BaseCubit() : super(0);
}
class CartCubit extends BaseCubit {
  void open([!BuildContext!] context) {}
}
''');
  });

  test('reports a context that is read from a key', () async {
    await tester.check('''
$_imports
final key = GlobalKey();
class CartCubit extends Cubit<int> {
  CartCubit() : super(0);
  void open() {
    final current = key.[!currentContext!];
    print(current);
  }
}
''');
  });

  test('reports the bloc\'s own field once, not each use', () async {
    await tester.check('''
$_imports
class CartCubit extends Cubit<int> {
  CartCubit(this.context) : super(0);
  final [!BuildContext!] context;
  void open() => print(context);
}
''');
  });

  test('accepts a context in a widget and in another class', () async {
    await tester.check('''
$_imports
class Page extends StatelessWidget {
  Widget build(BuildContext context) => const Text('');
}
class Opener {
  void open(BuildContext context) {}
}
class CartCubit extends Cubit<int> {
  CartCubit() : super(0);
}
''');
  });

  test('reports an extension on a bloc or a cubit', () async {
    await tester.check('''
$_imports
class CartBloc extends Bloc<int, int> {
  CartBloc() : super(0);
}
extension CartNavigation on CartBloc {
  void open([!BuildContext!] context) {}
}
extension on Cubit<int> {
  void open([!BuildContext!] context) {
    void close([!BuildContext!] other) {}
    close(context);
  }
}
''');
  });

  test('names the bloc that the extension is on', () async {
    await tester.check('''
$_imports
extension on Cubit<int> {
  void open([!BuildContext!] context) {}
}
''', message: "'Cubit'");
  });

  test('reports a mixin on a bloc or a cubit', () async {
    await tester.check('''
$_imports
mixin Navigation on Cubit<int> {
  void open([!BuildContext!] context) {}
}
mixin Closing<S> on BlocBase<S> {
  void close([!BuildContext!] context) {}
}
''');
  });

  test(
    'reports a field or getter once, not each use in an extension',
    () async {
      await tester.check('''
$_imports
class CartCubit extends Cubit<int> {
  CartCubit(this.context) : super(0);
  final [!BuildContext!] context;
}
extension on CartCubit {
  [!BuildContext!] get other => context;
  void open() => print([context, other]);
}
''');
    },
  );

  test('accepts other extensions and mixins', () async {
    await tester.check('''
import 'package:flutter/material.dart';
extension on BuildContext {
  void open(BuildContext other) {}
}
extension on Widget {
  void open(BuildContext context) {}
}
mixin Navigation {
  void open(BuildContext context) {}
}
mixin PageNavigation on StatelessWidget {
  void open(BuildContext context) {}
}
''');
  });
}
