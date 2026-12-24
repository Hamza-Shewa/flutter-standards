import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_standards_preflight/src/analysis.dart';
import 'package:flutter_standards_preflight/src/audit.dart';
import 'package:flutter_standards_preflight/src/baseline.dart';
import 'package:flutter_standards_preflight/src/coverage.dart';
import 'package:flutter_standards_preflight/src/preflight.dart';
import 'package:flutter_standards_preflight/src/repo.dart';
import 'package:flutter_standards_preflight/src/screens.dart';
import 'package:flutter_standards_preflight/src/secrets.dart';
import 'package:flutter_standards_preflight/src/test_run.dart';
import 'package:flutter_standards_preflight/src/translations.dart';
import 'package:test/test.dart';

import 'support.dart';

final throwsProblem = throwsA(isA<StandardsError>());

Issue issue(String path, String code, {String severity = 'INFO'}) =>
    Issue(path, 1, code, severity, 'message');

void main() {
  test('files in any encoding are searched for secrets', () {
    final box = Sandbox();
    final secret = 'token = AKIA${'A' * 16}';
    for (final (name, bytes) in [
      ('utf8', utf8.encode('مفتاح $secret')),
      ('latin1', latin1.encode('clé $secret')),
      ('binary', latin1.encode('key\x00${secret.split(' ').last}\x00next')),
      (
        'utf16',
        [
          255,
          254,
          for (final c in secret.codeUnits) ...[c, 0],
        ],
      ),
    ]) {
      File('${box.root}/$name.txt').writeAsBytesSync(bytes);
      expect(
        scanForSecrets(name, box.repo().readRaw('$name.txt')).single.rule,
        'aws-access-key',
        reason: name,
      );
    }
  });

  test('the report names every change to a list of exceptions', () {
    final box = Sandbox()
      ..write(allowlistPath, '# About\nlib/a.dart sentry-dsn # fake\n')
      ..write(risksPath, 'id: a\nby: Sam\nid: b\nby: PENDING\n');
    final base = box.commit();
    expect(changedExceptions(box.repo(base: base)), isEmpty);
    box
      ..write(
        allowlistPath,
        '# More\nlib/a.dart sentry-dsn # fake\nlib/** gitlab-token # x\n',
      )
      ..write(knownFailuresPath, 'test/a_test.dart::a\n')
      // The new line exists already, for another risk.
      ..write(risksPath, 'id: a\nby: Sam\nid: b\nby: Sam\n')
      ..commit();
    expect(changedExceptions(box.repo(base: base)), [
      (allowlistPath, 1),
      (risksPath, 1),
      (knownFailuresPath, 1),
    ]);
    // An approval that moves from one risk to another.
    box.write(risksPath, 'id: a\nby: PENDING\nid: b\nby: Sam\n');
    expect(changedExceptions(box.repo(base: base)), contains((risksPath, 0)));
  });

  test('a table cell of the report stays on one line', () {
    expect(tableCell('one | two\n\n  three\n'), r'one \| two three');
  });

  group('analysis', () {
    test('reads the JSON after other output', () {
      final output =
          'Downloading...\n${jsonEncode({
            'version': 1,
            'diagnostics': [
              {
                'code': 'avoid_print',
                'severity': 'INFO',
                'problemMessage': 'No print.',
                'location': {
                  'file': '/r/lib/a.dart',
                  'range': {
                    'start': {'line': 7},
                  },
                },
              },
            ],
          })}';
      expect(
        '${parseAnalysis(output, '/r').single}',
        'lib/a.dart:7 avoid_print: No print.',
      );
    });

    test('output without a result is an error, not a pass', () {
      expect(() => parseAnalysis('crashed', '/r'), throwsProblem);
      expect(
        () => parseAnalysis(
          'An unexpected error was encountered by the Analysis Server.\n'
              '{"version":1,"diagnostics":[]}',
          '/r',
        ),
        throwsProblem,
      );
    });

    final baseline = Baseline(
      issues: {
        'lib/a.dart': {'avoid_print': 1},
      },
      coverage: null,
    );
    test('an old issue passes, one more of it fails', () {
      final old = issue('lib/a.dart', 'avoid_print');
      expect(newIssues([old], baseline), isEmpty);
      expect(newIssues([old, old], baseline), hasLength(2));
    });
    test('the same issue in another file fails', () {
      expect(
        newIssues([issue('lib/b.dart', 'avoid_print')], baseline),
        hasLength(1),
      );
    });
    test('an error never enters the baseline', () {
      expect(countIssues([issue('a', 'x', severity: 'ERROR')]), isEmpty);
    });
    test('old text and semantic ID issues count on a changed screen only', () {
      final issues = [
        issue('lib/a_page.dart', 'hardcoded_text'),
        issue('lib/a_page.dart', 'avoid_print'),
        issue('lib/b_page.dart', 'semantic_id_missing'),
      ];
      expect(screenIssues(issues, {'lib/a_page.dart'}), [issues.first]);
    });

    test('a new ignore needs a reason, an old one does not', () {
      final box = Sandbox()
        ..write('lib/a.dart', '// ignore: old\nint a = 1;\n');
      final base = box.commit();
      box.write(
        'lib/a.dart',
        '// ignore: old\nint a = 1;\n// ignore: x\nint b = 1;\n'
            'int c = 1; // ignore: x, because it is generated\n',
      );
      expect(newIgnores(box.repo(base: base)), [
        ('lib/a.dart:3 // ignore: x', hasReason: false),
        ('lib/a.dart:5 // ignore: x, because it is generated', hasReason: true),
      ]);
    });
  });

  group('baseline', () {
    final old = Baseline(
      issues: {
        'a': {'x': 2, 'y': 1},
        'b': {'x': 1},
      },
      coverage: 40,
    );
    test('survives being written and read', () {
      final copy = Baseline.parse(old.encode());
      expect(copy.issues, old.issues);
      expect(copy.coverage, 40);
      expect(copy.issueCount, 4);
    });
    test('names every way it grew', () {
      final grown = Baseline(
        issues: {
          'a': {'x': 3},
          'c': {'x': 1},
        },
        coverage: 39.9,
      );
      expect(grown.growthSince(old), hasLength(3));
      expect(old.growthSince(old), isEmpty);
    });
    test('shrinks, and never takes in new issues', () {
      final now = old.shrunkTo({
        'a': {'x': 1, 'z': 5},
        'c': {'x': 1},
      }, 35);
      expect(now.issues, {
        'a': {'x': 1},
      });
      expect(now.coverage, 40);
      expect(old.shrunkTo({}, 50).coverage, 50);
    });
    test('follows a renamed file', () {
      expect(old.renamed({'new': 'b', 'a': 'a', 'z': null}).issues, {
        'a': {'x': 2, 'y': 1},
        'new': {'x': 1},
      });
    });
  });

  group('test run', () {
    String report(
      List<(String, String)> tests, {
      bool? success = true,
      List<Map<String, Object?>> extra = const [],
      bool done = true,
    }) => [
      {
        'type': 'suite',
        'suite': {'id': 0, 'path': '/r/test/a_test.dart'},
      },
      for (final (i, (name, _)) in tests.indexed)
        {
          'type': 'testStart',
          'test': {'id': i, 'suiteID': 0, 'name': name},
        },
      for (final (i, (_, result)) in tests.indexed)
        if (result != 'running')
          {
            'type': 'testDone',
            'testID': i,
            'result': result == 'skipped' ? 'success' : result,
            'skipped': result == 'skipped',
            'hidden': false,
          },
      ...extra,
      if (done) {'type': 'done', 'success': success},
    ].map(jsonEncode).join('\n');

    test('sorts tests by result, with paths from the root', () {
      final run = TestRun.parse(
        report([
          ('p', 'success'),
          ('f', 'failure'),
          ('s', 'skipped'),
        ], success: false),
        '/r',
      );
      expect(run.passed, {'test/a_test.dart::p'});
      expect(run.failed, {'test/a_test.dart::f'});
      expect(run.skipped, {'test/a_test.dart::s'});
    });
    test('an error after the end of a test fails it', () {
      final run = TestRun.parse(
        report(
          [('p', 'success')],
          extra: [
            {'type': 'error', 'testID': 0},
          ],
        ),
        '/r',
      );
      expect(run.failed, {'test/a_test.dart::p'});
      expect(run.passed, isEmpty);
    });
    test('the file that preflight adds does not count, unless it fails', () {
      TestRun parse(List<(String, String)> tests) =>
          TestRun.parse(report(tests), '/r', loader: 'test/a_test.dart');
      expect(() => parse([('p', 'success')]), throwsProblem);
      expect(parse([('p', 'error')]).failed, {'test/a_test.dart::p'});
    });
    for (final (name, text) in [
      ('stopped early', report([('p', 'success')], done: false)),
      ('was closed', report([('p', 'success')], success: null)),
      ('left a test open', report([('p', 'success'), ('q', 'running')])),
      ('has no tests', report([])),
      ('failed without a name', report([('p', 'success')], success: false)),
    ]) {
      test('a run that $name is an error', () {
        expect(() => TestRun.parse(text, '/r'), throwsProblem);
      });
    }

    test('known failures skip comments and keep "#" in a name', () {
      expect(parseKnownFailures('# why\n\n t.dart::issue #4 \n'), {
        't.dart::issue #4',
      });
    });

    test('finds the regression tag in each form', () {
      for (final source in [
        "@Tags(['regression'])",
        "@Tags(const ['slow', 'regression'])",
        "test('a', f, tags: 'regression');",
        "test('a', f, tags: ['x', \"regression\"]);",
      ]) {
        expect(hasRegressionTag(source), isTrue, reason: source);
      }
      expect(hasRegressionTag("test('regression', f)"), isFalse);
      expect(hasRegressionTag("  // @Tags(['regression'])"), isFalse);
    });

    test('knows a bug fix by branch or commit', () {
      expect(isFix('fix/login', []), isTrue);
      expect(isFix('feature/fix-login', []), isTrue);
      expect(isFix('feature/x', ['docs: a', 'fix(login): b']), isTrue);
      expect(isFix('feature/prefix-cards', ['feat: fixture']), isFalse);
    });
  });

  group('coverage', () {
    final hits = parseLcov(
      'SF:lib/a.dart\nDA:1,1\nDA:2,0\nDA:3,2\nend_of_record\n'
      'SF:lib/a.g.dart\nDA:1,0\nend_of_record\n',
    );
    test('counts lines that ran, without generated files', () {
      expect(totalCoverage(hits), 66.6);
      expect(totalCoverage({}), 0);
    });
    test('needs 80 percent of the changed lines that can run', () {
      LineHits file(int hit) => {
        'lib/a.dart': {for (var i = 1; i <= 10; i++) i: i <= hit ? 1 : 0},
      };
      final all = {
        'lib/a.dart': {for (var i = 1; i <= 12; i++) i},
      };
      expect(ChangedCoverage.of(file(8), all).ok, isTrue);
      final low = ChangedCoverage.of(file(7), all);
      expect(low.ok, isFalse);
      expect(low.missed, {
        'lib/a.dart': [8, 9, 10],
      });
    });
    test('a change without such lines passes', () {
      final none = ChangedCoverage.of(hits, {
        'README.md': {1},
      });
      expect(none.ok, isTrue);
      expect(none.total, 0);
    });
    test('the loader imports libraries, not parts or web-only code', () {
      final source = loaderSource('app', {
        'lib/b.dart': '',
        'lib/a.dart': "// part of the app\nimport 'dart:io';",
        'lib/part.dart': "part of 'a.dart';",
        'lib/web.dart': "import 'dart:html';",
      });
      expect(source, contains("import 'package:app/a.dart' as f0;"));
      expect(source, contains("import 'package:app/b.dart' as f1;"));
      expect(source, isNot(contains('part.dart')));
      expect(source, isNot(contains('web.dart')));
    });
  });

  group('changed screens', () {
    const page = 'class HomePage extends StatelessWidget {}\n';
    late Sandbox box;
    late String base;
    setUp(() {
      box = Sandbox()
        ..write('lib/home/home_page.dart', "part 'parts/title.dart';\n$page")
        ..write('lib/home/parts/title.dart', "part of '../home_page.dart';\n")
        ..write('lib/home/widgets/row.dart', 'class Row1 extends Widget {}\n')
        ..write('lib/shared/button.dart', 'class Button extends Widget {}\n')
        ..write('test/x_page.dart', page);
      base = box.commit();
    });
    ChangedScreens change(String path, {String kind = 'app'}) {
      box.write(path, '${box.repo().read(path)}// changed\n');
      return ChangedScreens.of(box.repo(kind: kind, base: base));
    }

    for (final path in [
      'lib/home/home_page.dart',
      'lib/home/parts/title.dart',
      'lib/home/widgets/row.dart',
    ]) {
      test('$path belongs to HomePage', () {
        final screens = change(path);
        expect(screens.classes, {'HomePage'});
        expect(screens.files, {path, 'lib/home/home_page.dart'});
      });
    }
    test('a shared widget belongs to no screen of an app', () {
      expect(change('lib/shared/button.dart').classes, isEmpty);
    });
    for (final (source, isScreen) in [
      ('class NewPage<T> extends StatefulWidget {}', true),
      ('class NewPage\n    extends BasePage<int> {}', true),
      ('class NewScreen extends GetView<Controller> {}', true),
      ('class NewPage extends Page<void> {}', false),
      ('class NewPage {}', false),
    ]) {
      test('"$source" ${isScreen ? 'is' : 'is not'} a screen', () {
        box.write('lib/new/new_page.dart', '$source\n');
        final screens = ChangedScreens.of(box.repo(base: base));
        expect(screens.classes, hasLength(isScreen ? 1 : 0));
      });
    }
    test('every widget of a UI package is a screen', () {
      expect(change('lib/shared/button.dart', kind: 'ui_package').classes, {
        'Button',
      });
    });
    test('test code is not a screen', () {
      expect(change('test/x_page.dart').classes, isEmpty);
    });

    String record({
      List<String> locales = const ['ar', 'en_US'],
      List<String> sizes = const ['normal', 'small'],
      bool goldens = true,
    }) => jsonEncode({
      'screen': 'HomePage',
      'locales': locales,
      'sizes': sizes,
      'goldensCompared': goldens,
    });
    List<String> check(String? text, {bool goldens = true}) =>
        checkScreenRecord(
          'HomePage',
          text,
          languages: {'ar', 'en'},
          goldensExpected: goldens,
        );
    test('a full record passes', () => expect(check(record()), isEmpty));
    test('a missing or partial record fails', () {
      expect(check(null), hasLength(1));
      expect(check(record(locales: ['ar'])).single, contains('en'));
      expect(check(record(sizes: ['normal'])), hasLength(1));
      expect(check(record(goldens: false)), hasLength(1));
      expect(check(record(goldens: false), goldens: false), isEmpty);
    });
  });

  group('translations', () {
    test('a key that one language lacks is missing, also when nested', () {
      expect(
        missingTranslations({
          'ar.json': '{"a": "x", "b": {"c": "x"}, "@a": {}}',
          'en.json': '{"a": "", "b": {}}',
        }),
        {'en.json: a', 'en.json: b.c'},
      );
    });
    test('only a newly missing key is reported', () {
      final box = Sandbox()
        ..write('i18n/ar.json', '{"old": "x"}')
        ..write('i18n/en.json', '{}');
      final base = box.commit();
      final repo = box.repo(base: base, languages: 'i18n');
      expect(newMissingTranslations(repo), isEmpty);
      box.write('i18n/ar.json', '{"old": "x", "new": "x"}');
      expect(newMissingTranslations(box.repo(base: base, languages: 'i18n')), [
        'i18n/en.json: new',
      ]);
    });
    test('files of different modules are not compared', () {
      expect(
        missingTranslations({
          'l/home_ar.json': '{"a": "x"}',
          'l/home_en.json': '{"a": "x"}',
          'l/pay_ar.json': '{"b": "x"}',
          'l/pay_en.json': '{}',
        }),
        {'l/pay_en.json: b'},
      );
    });
    test('knows the language of common file names', () {
      expect(languageOf('l/app_zh_Hant.arb'), 'zh');
      expect(languageOf('l/fil.json'), 'fil');
      expect(languageOf('l10n/app_en.arb'), 'en');
      expect(languageOf('l/ar-LY.json'), 'ar');
      expect(languageOf('l/config.json'), isNull);
    });
  });

  group('secrets', () {
    // Built from pieces, so that this file does not look like a leak.
    final samples = {
      'private-key': '-----BEGIN RSA ${'PRIVATE'} KEY-----',
      'aws-access-key': 'AKIA${'A' * 16}',
      'google-api-key': 'AIza${'a' * 35}',
      'github-token': 'ghp_${'a' * 36}',
      'github-fine-grained-token': 'github_pat_${'a' * 60}',
      'gitlab-token': 'glpat-${'a' * 20}',
      'slack-token': 'xoxb-${'1' * 12}',
      'stripe-key': 'sk_live_${'a' * 20}',
      'sentry-dsn': 'https://${'a' * 32}@o1.example.com/1',
      'bearer-token': "'Bearer ${'a' * 24}.${'b' * 10}'",
      'password-in-url': 'https://user:${'p' * 8}@example.com',
    };
    test('there is a sample for every rule', () {
      expect(samples.keys, unorderedEquals(secretRules.keys));
    });
    samples.forEach((rule, text) {
      test('finds $rule and does not print it', () {
        final found = scanForSecrets('lib/a.dart', 'x\nfinal a = $text;');
        expect(found.map((f) => '$f'), ['lib/a.dart:2: $rule']);
      });
    });
    test('leaves ordinary code alone', () {
      expect(
        scanForSecrets(
          'lib/a.dart',
          "'Bearer \$token' 'https://example.com:8080/a@b' "
              r"'https://${user}:${password}@example.com' 'AIzaShort'",
        ),
        isEmpty,
      );
    });
    test('some files must never be in git', () {
      for (final path in [
        '.env',
        'a/.env.production',
        'prod.env',
        '.envrc',
        'app-envs.zip',
        'k/release.jks',
        'android/key.properties',
        'ios/GoogleService-Info.plist',
      ]) {
        expect(scanForSecrets(path, null), hasLength(1), reason: path);
      }
      for (final path in ['.env.example', 'lib/env.dart', 'docs/key.md']) {
        expect(scanForSecrets(path, null), isEmpty, reason: path);
      }
    });
    test('an exception covers its path and rule only', () {
      final allowed = SecretAllowance.parse(
        '# header\nlib/*.dart  sentry-dsn  # fake\ntest/**  # fixtures\nx\n',
      );
      bool allows(String path, String rule) =>
          allowed.any((a) => a.allows(SecretFinding(path, 1, rule)));
      expect(allows('lib/a.dart', 'sentry-dsn'), isTrue);
      expect(allows('lib/a.dart', 'private-key'), isFalse);
      expect(allows('lib/b/a.dart', 'sentry-dsn'), isFalse);
      expect(allows('test/b/a.dart', 'private-key'), isTrue);
      expect(allowed.map((a) => a.hasReason), [true, true, false]);
    });
  });

  group('dependency audit', () {
    test('reports withdrawn and abandoned packages', () {
      String answer({bool retracted = false, String more = ''}) =>
          '{"versions":[{"version":"1.0.0"},{"version":"2.0.0"'
          '${retracted ? ',"retracted":true' : ''}}]$more}';
      List<String> ids(String version, String json) => [
        for (final f in parsePubDev('a', version, json)) f.id,
      ];
      expect(ids('2.0.0', answer()), isEmpty);
      expect(ids('2.0.0', answer(retracted: true)), ['retracted:a']);
      expect(ids('1.0.0', answer(retracted: true)), isEmpty);
      final old = answer(more: ',"isDiscontinued":true,"replacedBy":"d"');
      expect(ids('1.0.0', old), ['discontinued:a']);
      expect(
        parsePubDev('a', '1.0.0', old).single.summary,
        contains('replaced by d'),
      );
      expect(() => ids('3.0.0', answer()), throwsProblem);
    });
    test(
      'an answer that is not a result is an error, not "no risks"',
      () async {
        final server = await HttpServer.bind('localhost', 0);
        addTearDown(server.close);
        server.listen((request) {
          request.response
            ..statusCode = 503
            ..write('{"results":[{}],"versions":[{"version":"1.0.0"}]}')
            ..close();
        });
        await expectLater(
          queryPubDev({'a': '1.0.0'}, url: 'http://localhost:${server.port}'),
          throwsProblem,
        );
        await expectLater(
          queryOsv({'a': '1.0.0'}, url: 'http://localhost:${server.port}'),
          throwsProblem,
        );
      },
    );
    group('pub.dev:', () {
      Future<List<RiskFinding>> ask(void Function(HttpResponse) answer) async {
        final server = await HttpServer.bind('localhost', 0);
        addTearDown(() => server.close(force: true));
        server.listen((request) {
          expect(request.uri.path, '/a');
          answer(request.response);
        });
        return queryPubDev(
          {'a': '1.0.0'},
          url: 'http://localhost:${server.port}',
          timeout: const Duration(seconds: 1),
        );
      }

      test('a finding in the answer is returned', () async {
        final found = await ask(
          (r) => r
            ..write('{"versions":[{"version":"1.0.0","retracted":true}]}')
            ..close(),
        );
        expect(found.single.id, 'retracted:a');
      });
      test('an answer that stops halfway is an error', () async {
        await expectLater(
          ask((r) {
            r.write('{"versions":');
            unawaited(r.flush());
          }),
          throwsProblem,
        );
      });
      test('JSON without versions is an error', () async {
        await expectLater(
          ask(
            (r) => r
              ..write('{}')
              ..close(),
          ),
          throwsProblem,
        );
      });
      test('no connection is an error', () async {
        await expectLater(
          queryPubDev({'a': '1.0.0'}, url: 'http://127.0.0.1:1'),
          throwsProblem,
        );
      });
    });
    test('an unexpected answer of osv.dev is an error', () {
      for (final answer in [
        '{}',
        '{"results":[null]}',
        '{"results":[{"next_page_token":"x"}]}',
        '{"results":[{"error":"internal"}]}',
      ]) {
        expect(() => parseOsv(['a'], answer), throwsProblem, reason: answer);
      }
    });
    test('a service that accepts the connection and is silent is an error', () {
      // An encrypted connection waits for a greeting that never comes.
      return Future.wait([
        for (final ask in [queryOsv, queryPubDev])
          () async {
            final server = await ServerSocket.bind('127.0.0.1', 0);
            addTearDown(server.close);
            server.listen((_) {});
            await expectLater(
              ask(
                {'a': '1.0.0'},
                url: 'https://127.0.0.1:${server.port}',
                timeout: const Duration(seconds: 1),
              ),
              throwsProblem,
            );
          }(),
      ]);
    }, timeout: const Timeout(Duration(seconds: 10)));
    test('a flag of pub.dev that is not true or false is an error', () {
      expect(
        () => parsePubDev(
          'a',
          '1.0.0',
          '{"isDiscontinued":"true","versions":[{"version":"1.0.0"}]}',
        ),
        throwsProblem,
      );
    });
    test('matches vulnerabilities to packages', () {
      final found = parseOsv([
        'a',
        'b',
      ], '{"results":[{},{"vulns":[{"id":"GHSA-1"}]}]}');
      expect((found.single.id, found.single.package), ('GHSA-1', 'b'));
      expect(() => parseOsv(['a', 'b'], '{"results":[{}]}'), throwsProblem);
    });
    test('looks up pub.dev packages only', () {
      expect(
        parseHostedPackages(
          '{"packages":[{"name":"a","version":"1.0.0","source":"hosted"},'
          '{"name":"b","version":"1.0.0","source":"git"}]}',
        ),
        {'a': '1.0.0'},
      );
    });

    final risk = RiskFinding('discontinued:js', 'js', 'Old.');
    ({List<String> open, List<String> accepted}) judge(
      String? approvedBy,
      String reviewBy, {
      String reason = 'Not used on phones.',
    }) => applyAcceptedRisks(
      [risk],
      jsonEncode({
        'accepted': [
          {
            'id': 'discontinued:js',
            'approvedBy': approvedBy,
            'reviewBy': reviewBy,
            'reason': reason,
          },
        ],
      }),
      DateTime(2027, 1, 31, 15),
    );
    test('a named approval counts up to and on its last day', () {
      expect(judge('A. Person', '2027-01-31').open, isEmpty);
      expect(judge('A. Person', '2027-01-31').accepted, hasLength(1));
      expect(judge('A. Person', '2027-01-30').open, hasLength(1));
    });
    test('no approval, or a pending one, does not count', () {
      expect(judge('PENDING', '2027-12-31').open, hasLength(1));
      expect(judge(null, '2027-12-31').open, hasLength(1));
      expect(judge('A. Person', '2027-12-31', reason: ' ').open, hasLength(1));
      expect(applyAcceptedRisks([risk], null, DateTime(2027)).open, [
        contains('discontinued:js'),
      ]);
    });
  });
}
