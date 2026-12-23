import 'package:flutter_standards_rules/src/rules/semantic_id_customer_data.dart';
import 'package:test/test.dart';

import '../rule_tester.dart';

String _page(String fields, String id) =>
    '''
import 'package:flutter/material.dart';
enum Mobile { ios, android }
class Card {
  String number = '';
  String id = '';
}
class Model {
$fields
}
Widget page(Model model) => Semantics(identifier: $id);
''';

void main() {
  final tester = ruleTester(SemanticIdCustomerData.new);

  for (final name in [
    'accountNumber',
    'accNumber',
    'iban',
    'cardNumber',
    'pan',
    'userPhone',
    'mobileNumber',
    'msisdn',
    'nationalId',
    'emailAddress',
    'customer_name',
  ]) {
    test('reports $name', () async {
      await tester.check(
        _page("  String $name = '';", "'cart.item.\${[!model.$name!]}'"),
        message: "'model.$name'",
      );
    });
  }

  for (final (type, name) in [
    ('String', 'id'),
    ('int', 'phoneIndex'),
    ('String', 'accountId'),
    ('String', 'accountType'),
    ('String', 'company'),
    ('bool', 'isMobile'),
    ('Mobile', 'mobile'),
  ]) {
    test('accepts $type $name', () async {
      await tester.check(
        _page('  late $type $name;', "'cart.item.\${model.$name}'"),
      );
    });
  }

  test('reads the object together with its property', () async {
    await tester.check(
      _page('  Card card = Card();', "'cart.item.\${[!model.card.number!]}'"),
    );
    await tester.check(
      _page('  Card card = Card();', "'cart.item.\${model.card.id}'"),
    );
  });

  test('looks through string methods, ! and ??', () async {
    await tester.check(
      _page(
        '  String? phone;',
        "'cart.item.\${[!model.phone!.substring(4)!]}'",
      ),
    );
    await tester.check(
      _page('  String? phone;', "'cart.item.\${[!model.phone!] ?? ''}'"),
    );
  });

  test('reports a value that is the whole id', () async {
    await tester.check(_page("  String phone = '';", '[!model.phone!]'));
  });

  test('ignores customer data outside an id', () async {
    await tester.check('''
import 'package:flutter/material.dart';
Widget page(String phone) => Semantics(label: 'Call \$phone');
''');
  });
}
