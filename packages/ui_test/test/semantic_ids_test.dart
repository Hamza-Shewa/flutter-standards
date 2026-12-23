import 'package:flutter/widgets.dart';
import 'package:flutter_standards_ui_test/flutter_standards_ui_test.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pumpIds(WidgetTester tester, List<String> ids) =>
    tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            for (final id in ids)
              Semantics(
                identifier: id,
                container: true,
                child: const Text('Text'),
              ),
          ],
        ),
      ),
    );

Matcher _failsWith(List<String> messages) => throwsA(
  isA<TestFailure>().having(
    (e) => e.message,
    'message',
    allOf(messages.map(contains).toList()),
  ),
);

void main() {
  testWidgets('accepts well formed, unique identifiers', (tester) async {
    await _pumpIds(tester, [
      'login.form.submit',
      'login.form.otp_box.1',
      'shared.back',
      'login.l92_plan.open',
    ]);
    checkSemanticIds(tester);
  });

  testWidgets('rejects an identifier that is used twice', (tester) async {
    await _pumpIds(tester, ['login.form.a', 'login.form.b', 'login.form.a']);
    expect(
      () => checkSemanticIds(tester),
      _failsWith(['"login.form.a" is used more than once.']),
    );
  });

  for (final id in [
    'submit',
    'Login.form.submit',
    'login.form-submit',
    'login..submit',
    'login.form.',
    'login.form submit',
    'دخول.form.submit',
  ]) {
    testWidgets('rejects the format of "$id"', (tester) async {
      await _pumpIds(tester, [id]);
      expect(
        () => checkSemanticIds(tester),
        _failsWith(['"$id" must look like area.screen.element']),
      );
    });
  }

  for (final id in ['login.form.l92', 'login.l7.submit', 'l1.form.submit']) {
    testWidgets('rejects the line number in "$id"', (tester) async {
      await _pumpIds(tester, [id]);
      expect(
        () => checkSemanticIds(tester),
        _failsWith(['"$id" contains a line number']),
      );
    });
  }

  testWidgets('reports every problem at once', (tester) async {
    await _pumpIds(tester, ['submit', 'a.b.l1']);
    expect(
      () => checkSemanticIds(tester),
      _failsWith(['"submit" must look like', '"a.b.l1" contains a line']),
    );
  });

  testWidgets('sees an identifier once when its children are merged', (
    tester,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MergeSemantics(
          child: Semantics(
            identifier: 'login.form.row',
            child: Semantics(
              identifier: 'login.form.label',
              container: true,
              child: const Text('Text'),
            ),
          ),
        ),
      ),
    );
    checkSemanticIds(tester);
  });

  testWidgets('fails when semantics are off', (tester) async {
    await _pumpIds(tester, ['login.form.submit']);
    expect(() => checkSemanticIds(tester), _failsWith(['Semantics are off']));
  }, semanticsEnabled: false);
}
