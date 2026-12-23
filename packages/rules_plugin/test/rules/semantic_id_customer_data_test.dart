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
    'fullName',
    'beneficiaryName',
    'balance',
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

  test('accepts a constant, which cannot hold customer data', () async {
    await tester.check('''
import 'package:flutter/material.dart';
class Ids {
  static const phone = 'transfer.form.phone';
  static const email = 'email';
}
const a = Semantics(identifier: Ids.phone);
const b = Semantics(identifier: 'transfer.form.\${Ids.email}');
''');
  });

  test('ignores customer data outside an id', () async {
    await tester.check('''
import 'package:flutter/material.dart';
Widget page(String phone) => Semantics(label: 'Call \$phone');
''');
  });

  test('reports a dynamic value', () async {
    await tester.check('''
import 'package:flutter/material.dart';
Widget page(Map<String, dynamic> json) => Column(
  children: [
    Semantics(identifier: 'cart.row.\${[!json['phone']!]}'),
    Semantics(identifier: 'cart.row.\${json['id']}'),
  ],
);
''');
  });

  test('reports what a helper puts in the id', () async {
    await tester.check('''
import 'package:flutter/material.dart';
class Ids {
  static String row(String phone) => 'cart.row.\$phone';
  static String item(String value, {bool? email}) => 'cart.item.\$value';
}
class Account {
  String phone = '';
  String id = '';
}
Widget page(Account account, String x) => Column(
  children: [
    Semantics(identifier: Ids.row([!x!])),
    Semantics(identifier: Ids.item([!account.phone!])),
    Semantics(identifier: Ids.item('row_\${[!account.phone!]}')),
    Semantics(identifier: Ids.item(account.id, email: true)),
  ],
);
''');
  });
}
