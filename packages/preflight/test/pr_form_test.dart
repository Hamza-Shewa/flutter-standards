import 'dart:io';

import 'package:flutter_standards_preflight/src/pr_form.dart';
import 'package:test/test.dart';

void main() {
  final template = File(
    '../../templates/pull_request_template.md',
  ).readAsStringSync();
  final commit = 'a' * 40;
  final report =
      '# Preflight: PASSED\n\n- Commit: `$commit` on `feature/x`\n- Compared with: `origin/dev` at `12345678`\n\n| Step | Result |';

  String filled() {
    var body = template.replaceFirst('- [ ] Feature', '- [x] Feature');
    for (final name in parseSections(template).keys) {
      if (name == 'Type') continue;
      body = replaceSection(
        body,
        name,
        name == 'Preflight' ? report : 'Enough words to say something.',
      );
    }
    return body;
  }

  List<String> check(String body, {List<String> screens = const []}) =>
      checkForm(
        body,
        template: template,
        commit: commit,
        base: 'dev',
        screens: screens,
      );

  test('a complete form passes', () => expect(check(filled()), isEmpty));

  test('the empty template fails in every section', () {
    expect(check(template), hasLength(parseSections(template).length));
  });

  test('an empty body fails in every section', () {
    expect(check(''), hasLength(parseSections(template).length));
  });

  for (final name in parseSections(template).keys) {
    test('"$name" cannot be left out or left empty', () {
      expect(
        check(filled().replaceFirst('## $name', '## Other')),
        contains('$name: the section is missing.'),
      );
      expect(
        check(replaceSection(filled(), name, '<!-- later -->')),
        contains('$name: not filled in.'),
      );
    });
  }

  test('a report that compared with another branch fails', () {
    expect(check(filled().replaceFirst('origin/dev', 'origin/mine')), [
      'Preflight: it did not compare with dev.',
    ]);
  });

  test('a forgotten placeholder fails', () {
    final body = replaceSection(
      filled(),
      'Tests',
      '- `a_test.dart`: _Write here: what it proves._',
    );
    expect(check(body), ['Tests: not filled in.']);
  });

  test('a form that credits a tool fails', () {
    expect(check('${filled()}\nGenerated with Codex\n'), [
      contains('Do not credit a tool'),
    ]);
  });

  test('exactly one type', () {
    final body = filled();
    expect(check(body.replaceFirst('- [x]', '- [ ]')), hasLength(1));
    expect(check(body.replaceFirst('- [ ] Fix', '- [X] Fix')), hasLength(1));
  });

  test('"Not applicable" needs a reason', () {
    String risk(String text) =>
        replaceSection(filled(), 'Risk and rollback', text);
    expect(check(risk('Not applicable, because only docs changed.')), isEmpty);
    expect(check(risk('Not applicable.')), hasLength(1));
    expect(check(risk('Not applicable, because no.')), hasLength(1));
    expect(check(risk('- -')), hasLength(1));
    expect(check(risk('لا يوجد خطر هنا')), isEmpty);
  });

  test('a changed screen needs an image', () {
    expect(check(filled(), screens: ['HomePage']).single, contains('HomePage'));
    final body = replaceSection(
      filled(),
      'Screens',
      'Home page, Arabic and English: ![](https://example.com/a.png)',
    );
    expect(check(body, screens: ['HomePage']), isEmpty);
  });

  test('the report must be a pass, complete, and for this commit', () {
    List<String> with_(String text) =>
        check(replaceSection(filled(), 'Preflight', text));
    expect(with_(report.replaceFirst('PASSED', 'FAILED')), hasLength(1));
    expect(with_(report.replaceFirst(commit, 'b' * 40)), hasLength(1));
    expect(with_('$report\n**uncommitted changes**'), hasLength(1));
    expect(with_('$report\n**Incomplete run**'), hasLength(1));
  });

  test('replacing a section keeps the others', () {
    final body = replaceSection('## A\n\none\n\n## B\n\ntwo\n', 'A', r'$1 new');
    expect(parseSections(body), {'A': r'$1 new', 'B': 'two'});
    expect(parseSections(replaceSection(body, 'C', 'three')), {
      'A': r'$1 new',
      'B': 'two',
      'C': 'three',
    });
  });
}
