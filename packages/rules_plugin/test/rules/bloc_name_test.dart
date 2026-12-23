import 'package:flutter_standards_rules/src/rules/bloc_name.dart';
import 'package:test/test.dart';

import '../rule_tester.dart';

void main() {
  final tester = ruleTester(BlocName.new);

  test('reports a Bloc and a Cubit with another ending', () async {
    await tester.check('''
import 'package:bloc/bloc.dart';
class [!CartManager!] extends Bloc<int, int> {
  CartManager() : super(0);
}
class [!CartBloc!] extends Cubit<int> {
  CartBloc() : super(0);
}
''');
  });

  test('says which ending the name needs', () async {
    await tester.check('''
import 'package:bloc/bloc.dart';
class [!CartBloc!] extends Cubit<int> {
  CartBloc() : super(0);
}
''', message: "does not end in 'Cubit'");
  });

  test('reports an indirect subclass', () async {
    await tester.check('''
import 'package:bloc/bloc.dart';
abstract class BaseBloc extends Bloc<int, int> {
  BaseBloc() : super(0);
}
class [!CartLogic!] extends BaseBloc {}
''');
  });

  test('accepts the right endings', () async {
    await tester.check('''
import 'package:bloc/bloc.dart';
class CartBloc extends Bloc<int, int> {
  CartBloc() : super(0);
}
class CartCubit extends Cubit<int> {
  CartCubit() : super(0);
}
''');
  });

  test('ignores a class named Bloc from another library', () async {
    await tester.check('''
class Bloc {}
class City extends Bloc {}
''');
  });

  test('reports a name that has the word in another place', () async {
    await tester.check('''
import 'package:bloc/bloc.dart';
class [!CartBlocBase!] extends Bloc<int, int> {
  CartBlocBase() : super(0);
}
class [!CubitOfCart!] extends Cubit<int> {
  CubitOfCart() : super(0);
}
''');
  });
}
