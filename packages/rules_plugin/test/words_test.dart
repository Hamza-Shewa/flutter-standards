import 'package:flutter_standards_rules/src/words.dart';
import 'package:test/test.dart';

void main() {
  test('splits camelCase, snake_case, acronyms and digits', () {
    expect(wordsOf('totalAmount'), ['total', 'amount']);
    expect(wordsOf('_card_number2'), ['card', 'number', '2']);
    expect(wordsOf('customerIBANCode'), ['customer', 'iban', 'code']);
  });
}
