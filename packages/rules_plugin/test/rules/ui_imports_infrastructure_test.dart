import 'package:flutter_standards_rules/src/rules/ui_imports_infrastructure.dart';
import 'package:test/test.dart';

import '../rule_tester.dart';

const _page = '''
class Page extends StatelessWidget {
  Widget build(BuildContext context) => const Text('');
}
''';

void main() {
  final tester = ruleTester(UiImportsInfrastructure.new);

  test('reports a network package in a file with a widget', () async {
    await tester.check('''
import [!'package:dio/dio.dart'!];
import 'package:flutter/material.dart';
final dio = Dio();
$_page
''', message: "'package:dio/dio.dart'");
  });

  test('reports an infrastructure folder in a file with a State', () async {
    await tester.check('''
import 'package:flutter/material.dart';
import [!'package:shop_kit/data_sources/shop_api.dart'!];
final api = ShopApi();
class PageState extends State<StatefulWidget> {}
''');
  });

  test('reports a relative import of an infrastructure folder', () async {
    tester.newFile(
      '${tester.testPackageLibPath}/infrastructure/store.dart',
      'class Store {}',
    );
    await tester.check('''
import 'package:flutter/material.dart';
import [!'infrastructure/store.dart'!];
final store = Store();
$_page
''');
  });

  test('reports a file in a UI folder that has no widget', () async {
    await tester.check('''
import [!'package:dio/dio.dart'!];
final dio = Dio();
''', path: 'lib/cart/widgets/helpers.dart');
  });

  test('accepts a bloc that lives in the folder of its page', () async {
    await tester.check('''
import 'package:bloc/bloc.dart';
import 'package:dio/dio.dart';
class CartCubit extends Cubit<Dio> {
  CartCubit() : super(Dio());
}
''', path: 'lib/pages/cart/cart_cubit.dart');
  });

  test('accepts a network package outside UI code', () async {
    await tester.check('''
import 'package:dio/dio.dart';
final dio = Dio();
''');
  });

  test('accepts dart:io for files', () async {
    await tester.check('''
import 'dart:io';
import 'package:flutter/material.dart';
final file = File('a');
$_page
''');
  });

  test('reports the HttpClient of dart:io', () async {
    // The SDK stub of the test framework has no HttpClient.
    final io = tester.getFile('${tester.sdkRoot.path}/lib/io/io.dart');
    io.writeAsStringSync('${io.readAsStringSync()}\nclass HttpClient {}');
    await tester.check('''
import 'dart:io';
import 'package:flutter/material.dart';
final client = [!HttpClient!]();
$_page
''', message: "'HttpClient'");
  });

  for (final name in storePackages) {
    test('knows the package $name', () async {
      await tester.check('''
import [!'package:$name/$name.dart'!];
final store = Store();
''', path: 'lib/widgets/store.dart');
    });
  }

  for (final folder in ['infrastructure', 'data_sources', 'datasources']) {
    test('knows the infrastructure folder $folder', () async {
      tester.newFile(
        '${tester.testPackageLibPath}/$folder/store.dart',
        'class Store {}',
      );
      await tester.check('''
import [!'../$folder/store.dart'!];
final store = Store();
''', path: 'lib/widgets/store.dart');
    });
  }

  for (final folder in ['pages', 'screens', 'widgets']) {
    test('knows the UI folder $folder', () async {
      await tester.check('''
import [!'package:dio/dio.dart'!];
final dio = Dio();
''', path: 'lib/cart/$folder/helpers.dart');
    });
  }

  test('accepts the library that starts the app', () async {
    await tester.check('''
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
final dio = Dio();
void main() {}
$_page
''');
  });

  test('reports a page that has a method named main', () async {
    await tester.check('''
import [!'package:dio/dio.dart'!];
import 'package:flutter/material.dart';
final dio = Dio();
class Page extends StatelessWidget {
  void main() {}
}
''');
  });
}
