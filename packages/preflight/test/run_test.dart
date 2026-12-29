@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_standards_preflight/src/baseline.dart';
import 'package:flutter_standards_preflight/src/preflight.dart';
import 'package:flutter_standards_preflight/src/standard.dart';
import 'package:test/test.dart' hide setUp;
import 'package:test/test.dart' as t show setUp;

import 'support.dart';

/// Runs the real scripts in a repository with a remote. Only `flutter`, `dart`
/// and `gh` are stand-ins, which answer with the files in [answers].
class Project {
  Project() {
    for (final folder in ['bin', 'lib']) {
      Process.runSync('mkdir', ['-p', '${release.root}/packages/preflight']);
      Process.runSync('cp', [
        '-R', folder, '${release.root}/packages/preflight/', //
      ]);
    }
    standard = releasedStandard(release);
    final cache = '${tools.root}/cache/flutter-standards';
    Directory(cache).createSync(recursive: true);
    Process.runSync('cp', ['-R', release.root, '$cache/${standard.sha}']);

    _tool('flutter', r'''
[ ! -d "$ANSWERS/${PWD##*/}" ] || ANSWERS="$ANSWERS/${PWD##*/}"
case "$1" in
--version) cat "$ANSWERS/flutter.json" ;;
pub)
  [ ! -f "$ANSWERS/pub_fails" ] || { echo "no such package" >&2; exit 1; }
  mkdir -p .dart_tool && echo '{}' >.dart_tool/package_config.json
  [ ! -f "$ANSWERS/new_lock" ] || cp "$ANSWERS/new_lock" pubspec.lock ;;
test)
  echo "$*" >"$ANSWERS/test.log"
  for arg in "$@"; do
    case "$arg" in
    --file-reporter=json:*) cp "$ANSWERS/tests.json" "${arg#*json:}" ;;
    --coverage-path=*) [ ! -f "$ANSWERS/lcov" ] || cp "$ANSWERS/lcov" "${arg#*=}" ;;
    esac
  done ;;
esac''');
    _tool('dart', '''
[ ! -d "\$ANSWERS/\${PWD##*/}" ] || ANSWERS="\$ANSWERS/\${PWD##*/}"
case "\$1 \$2" in
"analyze "*)
  folder="\${*##*--packages=}"; folder="\${folder%/.dart_tool/package_config.json}"
  if [ -f lib/canary.dart ]; then cat "\$ANSWERS/canary.json"
  elif [ -f "\$ANSWERS/\${folder##*/}/analyze.json" ]; then cat "\$ANSWERS/\${folder##*/}/analyze.json"
  else cat "\$ANSWERS/analyze.json"; fi ;;
"format "*) cat "\$ANSWERS/format" ;;
"run build_runner") sh "\$ANSWERS/build" ;;
"pub deps") cat "\$ANSWERS/deps.json" ;;
"pub get") ;;
*) exec '${Platform.resolvedExecutable}' "\$@" ;;
esac''');
    _tool('gh', r'''
echo "$*" >>"$ANSWERS/gh.log"
case "$1 $2" in
"repo view") echo owner/name ;;
"pr view") cat "$ANSWERS/pr.json" ;;
"pr list") [ ! -f "$ANSWERS/open" ] || cat "$ANSWERS/open" ;;
"pr create") echo https://example.com/1 ;;
esac''');
    answer('flutter.json', '{"frameworkVersion":"3.47.5"}');
    answer('canary.json', _analysis([('lib/canary.dart', 'money_as_double')]));
    answer('analyze.json', _analysis([]));
    answer('format', '');
    answer('deps.json', '{"packages":[]}');
    answer('build', '');
    tests([('test/a_test.dart', 'adds', 'success')]);
    answer('lcov', 'SF:lib/a.dart\nDA:1,1\nend_of_record\n');

    app
      ..write(
        'pubspec.yaml',
        'name: app\ndev_dependencies:\n  build_runner: any\n  flutter_test:\n    sdk: flutter\n',
      )
      ..write('.gitignore', '.dart_tool/\nbuild/\nsecret.dart\n')
      ..write('standards.yaml', 'kind: logic_package\nbase: dev\n')
      ..write('lib/a.dart', 'int one() => 1;\n')
      ..write('lib/a.g.dart', '// GENERATED\n')
      ..write('test/a_test.dart', "@Tags(['regression'])\nlibrary;\n")
      ..write(
        baselinePath,
        Baseline(
          issues: {
            'lib/a.dart': {'avoid_print': 1},
          },
          coverage: 90,
        ).encode(),
      );
    setUp(app.repo(kind: 'logic_package'), standard, flutterVersion: '3.47.5');
    app.commit('chore: adopt the standard');
    remote.git(['config', 'receive.denyCurrentBranch', 'ignore']);
    app
      ..git(['remote', 'add', 'origin', remote.root])
      ..git(['push', '-q', 'origin', 'dev'])
      ..git(['fetch', '-q', 'origin'])
      ..git(['checkout', '-q', '-b', 'chore/try-it'])
      ..write('README.md', 'Hello\n')
      ..commit('chore: add a readme');
  }

  final app = Sandbox();
  final remote = Sandbox();
  final tools = Sandbox();
  final release = Sandbox();
  late final Standard standard;

  void _tool(String name, String script) {
    tools.write('bin/$name', '#!/usr/bin/env bash\n$script\n');
    Process.runSync('chmod', ['+x', '${tools.root}/bin/$name']);
  }

  void answer(String name, String text) => tools.write('answers/$name', text);
  void remove(String name) => tools.delete('answers/$name');
  String get ghLog {
    final log = File('${tools.root}/answers/gh.log');
    return log.existsSync() ? log.readAsStringSync() : '';
  }

  /// The answers in [folder] are for the package in a folder of that name.
  void tests(List<(String, String, String)> tests, {String folder = ''}) =>
      answer(
        '${folder}tests.json',
        [
          for (final (i, (path, name, result)) in tests.indexed) ...[
            {
              'type': 'suite',
              'suite': {'id': i, 'path': path},
            },
            {
              'type': 'testStart',
              'test': {'id': i, 'name': name, 'suiteID': i},
            },
            {
              'type': 'testDone',
              'testID': i,
              'result': result,
              'skipped': false,
              'hidden': name.startsWith('loading ') && result == 'success',
            },
          ],
          {'type': 'done', 'success': tests.every((t) => t.$3 == 'success')},
        ].map(jsonEncode).join('\n'),
      );

  String _analysis(List<(String, String)> issues) => jsonEncode({
    'version': 1,
    'diagnostics': [
      for (final (path, code) in issues)
        {
          'code': code,
          'severity': code.startsWith('undefined_') ? 'ERROR' : 'INFO',
          'problemMessage': 'message',
          'location': {
            'file': '${app.root}/$path',
            'range': {
              'start': {'line': 1},
            },
          },
        },
    ],
  });
  void issues(List<(String, String)> issues, {String folder = ''}) =>
      answer('${folder}analyze.json', _analysis(issues));

  ProcessResult run(
    String tool, [
    List<String> args = const [],
    Map<String, String> environment = const {},
  ]) => Process.runSync(
    '${app.root}/tool/$tool.sh',
    args,
    workingDirectory: app.root,
    environment: {
      'PATH': '${tools.root}/bin:${Platform.environment['PATH']}',
      'ANSWERS': '${tools.root}/answers',
      'XDG_CACHE_HOME': '${tools.root}/cache',
      'GIT_CONFIG_GLOBAL': '/dev/null',
      'GIT_CONFIG_SYSTEM': '/dev/null',
      'GITHUB_HEAD_REF': '',
      ...environment,
    },
  );

  String get testArguments =>
      File('${tools.root}/answers/test.log').readAsStringSync();

  /// Runs preflight and returns the steps that did not pass.
  List<String> preflight([Map<String, String> environment = const {}]) {
    final result = run('preflight', const [], environment);
    final report = app.repo().read(reportPath);
    if (report == null) fail('No report: ${result.stdout}${result.stderr}');
    final failed = [
      for (final line in report.split('\n'))
        if (line.startsWith('| ') && line.contains('**')) line.split(' | ')[0],
    ];
    expect(result.exitCode, failed.isEmpty ? 0 : 1);
    expect(report.startsWith('# Preflight: PASSED\n'), failed.isEmpty);
    return [for (final step in failed) step.substring(2)];
  }

  String log(String step) => app.repo().read('build/preflight/$step.log')!;
  String get report => app.repo().read(reportPath)!;
  Map<String, dynamic> get facts =>
      jsonDecode(app.repo().read(factsPath)!) as Map<String, dynamic>;
}

void main() {
  group('dart_test.yaml:', () {
    const before = 'tags:\n  slow:\n    skip: true\n';
    for (final (name, now, unsafe) in [
      ('no change', before, <String>[]),
      ('a new tag at the end', '$before  regression:\n', <String>[]),
      ('a new file with tags', 'tags:\n  # why\n  a:\n    timeout: 2x\n', []),
      ('another preset', 'include: other.yaml\n', ['include: other.yaml']),
      ('a quoted key', '"skip": true\n', ['"skip": true']),
      ('a flow map', 'tags: {a: {skip: true}}\n', ['tags: {a: {skip: true}}']),
      (
        'an old setting under another tag',
        'tags:\n  slow:\n  regression:\n    skip: true\n',
        ['skip: true'],
      ),
    ]) {
      test(name, () => expect(unsafeTestSettings(now, before), unsafe));
    }
  });

  test('withoutNumbers ignores values but not code', () {
    final one = withoutNumbers('const a = <int>[1, 22,\n  333];');
    expect(withoutNumbers('const a = <int>[\n  9,\n];'), one);
    expect(withoutNumbers('const a = <int>[f(1)];'), isNot(one));
    expect(
      withoutNumbers('const a1 = 1;'),
      isNot(withoutNumbers('const a2 = 1;')),
    );
  });

  late Project project;
  late Sandbox app;
  t.setUp(() {
    project = Project();
    app = project.app;
  });

  test('a good change passes, and the report proves its commit', () {
    expect(project.preflight(), isEmpty);
    expect(project.facts['passed'], isTrue);
    expect(project.report, contains(app.git(['rev-parse', 'HEAD'])));
    expect(project.report, isNot(contains(Platform.localHostname)));
  });

  test('an analyzer error is old only in a listed test that does not load', () {
    const path = 'test/old_test.dart';
    void run({required bool loads}) => project.tests([
      ('test/a_test.dart', 'adds', 'success'),
      (path, 'loading $path', loads ? 'success' : 'failure'),
    ]);
    List<String> preflight(String known) {
      app
        ..write(knownFailuresPath, known)
        ..commit('chore: list a test');
      return project.preflight();
    }

    run(loads: false);
    project.issues([(path, 'undefined_function')]);
    // The step "Tests" fails because the entries are new.
    expect(preflight('$path::adds\n'), ['Analysis', 'Tests']);
    expect(project.log('analysis'), contains('error: $path:1'));
    expect(preflight('$path::loading $path\n'), ['Tests']);
    expect(project.log('tests'), startsWith('added to'));
    expect(project.log('tests'), isNot(contains('no test run failed')));
    expect(project.report, contains('1 old errors in listed tests'));

    project.issues([
      (path, 'undefined_function'),
      ('lib/a.dart', 'undefined_function'),
    ]);
    expect(project.preflight(), ['Analysis', 'Tests']);
    expect(project.log('analysis'), isNot(contains(path)));

    // Repaired: the entry must go, or it would hide the next break.
    project.issues([]);
    run(loads: true);
    expect(project.preflight(), ['Tests']);
    expect(project.log('tests'), contains('loads now, remove it'));
    project.issues([(path, 'undefined_function')]);
    expect(project.preflight(), ['Tests']);
    expect(project.log('tests'), contains('no test run failed to load it'));
    expect(project.log('tests'), isNot(contains('loads now')));
  });

  test('a listed file that is not a test cannot hide its errors', () {
    const path = 'tool/release.dart';
    // The base does not use the standard yet: every entry is accepted.
    app
      ..git(['checkout', '-q', 'dev'])
      ..delete(pinPath)
      ..commit('chore: start without the standard')
      ..git(['push', '-q', 'origin', 'dev'])
      ..git(['checkout', '-q', '-b', 'chore/adopt'])
      ..write(pinPath, '${project.standard.sha}\n')
      ..write(knownFailuresPath, '$path::loading $path\n')
      ..commit('chore: adopt the standard');
    project.issues([(path, 'undefined_function')]);
    expect(project.preflight(), ['Tests']);
    expect(project.log('tests'), contains('failed to load it: $path'));
  });

  group('the dependency audit', () {
    const packages =
        '{"packages":[{"name":"a","version":"1.0.0","source":"hosted"}]}';
    // Nothing listens on port 1, so no request leaves this computer.
    const offline = {'https_proxy': 'http://127.0.0.1:1'};

    test('asks both services', () {
      project.answer('deps.json', packages);
      project.run('preflight', [], offline);
      expect(project.log('dependency_audit'), contains('osv.dev could not'));
      project.run('preflight', ['--skip-osv'], offline);
      expect(project.log('dependency_audit'), contains('pub.dev could not'));
    });

    test('runs alone on a branch that preflight refuses', () {
      app
        ..git(['checkout', '-q', '-b', 'main'])
        ..git(['remote', 'remove', 'origin']);
      expect(project.run('standards', ['audit']).exitCode, 0);
      expect(project.log('dependency_audit'), '0 packages, no findings\n');
      project.answer('deps.json', packages);
      expect(project.run('standards', ['audit'], offline).exitCode, 1);
    });

    test('stops when the installed versions are not the committed ones', () {
      app.write('pubspec.lock', 'http: 0.13.0\n');
      project.answer('new_lock', 'http: 1.6.0\n');
      expect(project.run('standards', ['audit']).exitCode, 1);
      expect(
        project.log('dependencies_pub_get_'),
        startsWith('pubspec.lock changed'),
      );
    });

    test('an answer of the wrong type still leaves a report', () {
      project.answer('deps.json', '{"packages":[null]}');
      expect(project.preflight(), ['Dependency audit']);
    });
  });

  /// [change] makes exactly the steps in [failed] fail, and the first one says
  /// [message].
  void fails(
    String name,
    void Function() change,
    List<String> failed,
    String message, {
    String commit = 'chore: change something',
  }) => test('$name fails', () {
    change();
    app.commit(commit);
    expect(project.preflight(), failed);
    final step = failed.first.toLowerCase().replaceAll(
      RegExp('[^a-z0-9]+'),
      '_',
    );
    expect(project.log(step), contains(message));
    expect(project.facts['passed'], isFalse);
  });

  group('preflight:', () {
    fails(
      'a new lint issue',
      () => project.issues([
        ('lib/a.dart', 'avoid_print'),
        ('lib/a.dart', 'avoid_print'),
      ]),
      ['Analysis'],
      'new: lib/a.dart',
    );
    fails(
      'a lint plugin that does not load',
      () => project.answer('canary.json', '{"version":1,"diagnostics":[]}'),
      ['Analysis'],
      'did not load',
    );
    fails(
      'a tool that crashes',
      () => project.answer('analyze.json', 'crashed'),
      ['Analysis'],
      'crashed',
    );
    fails(
      'an ignore comment without a reason',
      () =>
          app.write('lib/a.dart', '// ignore: avoid_print\nint one() => 1;\n'),
      ['Locked standard'],
      'lib/a.dart:1',
    );
    fails(
      'a coverage exception without a reason',
      () => app.write('lib/a.dart', '// coverage:ignore-file\n'),
      ['Locked standard'],
      'lib/a.dart:1',
    );
    fails(
      'an unformatted file',
      () {
        app.write('lib/b.dart', 'int two()=>2;\n');
        project.answer('format', 'Changed lib/b.dart\n');
      },
      ['Formatting'],
      'dart format lib/b.dart',
    );
    fails(
      'a new failing test',
      () => project.tests([
        ('test/a_test.dart', 'adds', 'success'),
        ('test/b_test.dart', 'b', 'failure'),
      ]),
      ['Tests'],
      'failed: test/b_test.dart::b',
    );
    fails(
      'a new entry in the list of known failures',
      () {
        app.write(knownFailuresPath, 'test/b_test.dart::b\n');
        project.tests([
          ('test/a_test.dart', 'adds', 'success'),
          ('test/b_test.dart', 'b', 'failure'),
        ]);
      },
      ['Tests'],
      'added to $knownFailuresPath',
    );
    fails(
      'a setting that hides tests',
      () => app.write('dart_test.yaml', 'exclude_tags: "slow"\n'),
      ['Tests'],
      'dart_test.yaml may hide tests: exclude_tags',
    );
    fails(
      'coverage below the baseline',
      () => project.answer('lcov', 'SF:lib/a.dart\nDA:1,1\nDA:2,0\n'),
      ['Changed lines are tested'],
      'fell from 90.0% to 50.0%',
    );
    fails('a run without coverage', () => project.remove('lcov'), [
      'Changed lines are tested',
    ], 'wrote no coverage');
    fails(
      'no regression test that passes',
      () => project.tests([('test/b_test.dart', 'b', 'success')]),
      ['Regression tests'],
      'No passing test',
    );
    fails(
      'a fix without a new regression test',
      () => app.write('lib/a.dart', 'int one() => 2;\n'),
      ['Regression tests'],
      'This is a bug fix',
      commit: 'fix: count from two\n\nThe server counts from two.',
    );
    fails(
      'a fix with a regression test that does not run',
      () => app
        ..write('lib/a.dart', 'int one() => 2;\n')
        ..write('test/b_test.dart', "@Tags(['regression'])\nlibrary;\n"),
      ['Regression tests'],
      'This is a bug fix',
      commit: 'fix: count from two\n\nThe server counts from two.',
    );
    fails(
      'generated code that is out of date',
      () => project.answer('build', 'echo "// GENERATED 2" >lib/a.g.dart'),
      ['Generated code'],
      'lib/a.g.dart was not up to date',
    );
    fails(
      'generated code that the build cache takes for up to date',
      () {
        app.write('.dart_tool/build/graph', '');
        project.answer(
          'build',
          '[ -f .dart_tool/build/graph ] || echo "// GENERATED 2" >lib/a.g.dart',
        );
      },
      ['Generated code'],
      'lib/a.g.dart was not up to date',
    );
    fails(
      'another Flutter version',
      () => project.answer('flutter.json', '{"frameworkVersion":"3.1.0"}'),
      ['Flutter version'],
      '3.47.5 is required',
    );
    fails(
      'a file that git was told to skip',
      () => app.git(['update-index', '--assume-unchanged', 'lib/a.dart']),
      ['Files match the commit'],
      'lib/a.dart: git does not look',
    );
    fails(
      'a local package override',
      () => app
        ..write('.git/info/exclude', 'pubspec_overrides.yaml\n')
        ..write('pubspec_overrides.yaml', 'dependency_overrides:\n'),
      ['Files match the commit'],
      'changes the packages here only',
    );
    fails(
      'a package without flutter_test',
      () => app.write('pubspec.yaml', 'name: app\n'),
      ['Tests', 'Changed lines are tested', 'Regression tests'],
      'Add flutter_test',
    );
    fails(
      'a repository whose packages do not install',
      () => project.answer('pub_fails', ''),
      [
        'Dependencies (pub get)',
        'Generated code',
        'Formatting',
        'Analysis',
        'Tests',
        'Changed lines are tested',
        'Regression tests',
        'Dependency audit',
      ],
      'no such package',
    );

    test('a fix with a new regression test that runs passes', () {
      app
        ..write('lib/a.dart', 'int one() => 2;\n')
        ..write('test/a_test.dart', "@Tags(['regression'])\nlibrary;\n// 2\n")
        ..commit('fix: count from two\n\nThe server counts from two.');
      expect(project.preflight(), isEmpty);
    });

    test('runs as many tests at once as the environment says', () {
      expect(project.preflight({'FLUTTER_TEST_CONCURRENCY': '4'}), isEmpty);
      expect(project.testArguments, contains('--concurrency=4 '));
      expect(project.preflight({'FLUTTER_TEST_CONCURRENCY': ''}), isEmpty);
      expect(project.testArguments, isNot(contains('--concurrency')));
    });

    test('uncommitted files do not prove the commit', () {
      app.write('new/notes.md', 'x\n');
      expect(project.preflight(), isEmpty);
      expect(project.report, contains('**uncommitted changes**'));
      expect(project.facts['passed'], isFalse);
      app
        ..delete('new/notes.md')
        // Written by the run itself.
        ..git(['status']);
      project.answer('build', 'echo x >left_over.txt');
      expect(project.preflight(), isEmpty);
      expect(project.facts['passed'], isFalse);
    });

    test('names Dart code that only this computer has', () {
      app.write('lib/secret.dart', 'const a = 1;\n');
      expect(project.preflight(), isEmpty);
      expect(project.report, contains('not in git: lib/secret.dart'));
    });

    test('puts back a generated env file that is random', () {
      app
        ..write('lib/env.g.dart', '// GENERATED CODE\nconst key = 1;\n')
        ..commit('chore: add the env file');
      project.answer(
        'build',
        r'printf "// GENERATED CODE\nconst key = $$;\n" >lib/env.g.dart',
      );
      expect(project.preflight(), isEmpty);
      expect(project.facts['passed'], isTrue);
      expect(
        project.report,
        contains('**Review first:** `lib/env.g.dart` is a new generated file'),
      );
    });

    test('lists a new generated file for the reviewer', () {
      app
        ..write('lib/b.g.dart', '// GENERATED CODE\n')
        ..commit('chore: generate one more file');
      expect(project.preflight(), isEmpty);
      expect(
        project.report,
        contains('**Review first:** `lib/b.g.dart` is a new generated file'),
      );
    });

    test('lists a generated file that was renamed or not checked', () {
      app
        ..write('lib/b.g.dart', '// GENERATED CODE\nint a = 1;\nint b = 2;\n')
        ..write('lib/c.g.dart', '// GENERATED CODE\n')
        ..commit('chore: generate two files')
        ..git(['push', '-q', 'origin', 'HEAD:dev'])
        ..git(['fetch', '-q'])
        ..git(['mv', 'lib/b.g.dart', 'lib/d.g.dart'])
        ..write('lib/c.g.dart', '// GENERATED CODE\nint c = 1;\n')
        ..write(
          'pubspec.yaml',
          app.repo().read('pubspec.yaml')!.replaceAll('build_runner', 'other'),
        )
        ..commit('chore: rename a file');
      project.preflight();
      expect(project.report, contains('`lib/d.g.dart` is a new generated'));
      expect(project.report, contains('`lib/c.g.dart` is generated, but'));
    });

    test('lists a changed generated file that no generator wrote', () {
      const edited = '// GENERATED CODE\nint c = steal();\n';
      app
        ..write('lib/c.g.dart', '// GENERATED CODE\n')
        ..write('lib/d.g.dart', '// GENERATED CODE\n')
        ..commit('chore: generate two files')
        ..git(['push', '-q', 'origin', 'HEAD:dev'])
        ..git(['fetch', '-q'])
        ..write('lib/c.g.dart', edited)
        ..write('lib/d.g.dart', '// GENERATED CODE\nint d = 1;\n')
        ..commit('chore: change them');
      project.answer(
        'build',
        r'printf "// GENERATED CODE\nint d = 1;\n" >lib/d.g.dart',
      );
      expect(project.preflight(), isEmpty);
      expect(app.repo().read('lib/c.g.dart'), edited);
      expect(project.report, contains('`lib/c.g.dart` is generated, but'));
      expect(project.report, isNot(contains('lib/d.g.dart')));
    });

    test('does not put back an env file that somebody edited', () {
      app
        ..write('lib/env.g.dart', '// GENERATED CODE\nfinal key = steal();\n')
        ..commit('chore: add the env file');
      project.answer(
        'build',
        r'printf "// GENERATED CODE\nconst key = $$;\n" >lib/env.g.dart',
      );
      expect(project.preflight(), ['Generated code']);
    });

    test('a file that only moved needs no new format', () {
      final body = 'int one()=>1;\n' * 9;
      app
        ..write('lib/old.dart', body)
        ..commit('chore: add a file')
        ..git(['push', '-q', 'origin', 'HEAD:dev'])
        ..git(['mv', 'lib/old.dart', 'lib/new.dart'])
        ..commit('chore: move a file');
      expect(project.preflight(), isEmpty);
      expect(project.report, contains('| 0 changed files |'));
    });

    test('stops when it cannot compare with the base', () {
      app
        ..git(['remote', 'remove', 'origin'])
        ..git(['branch', '-D', 'dev']);
      final result = project.run('preflight');
      expect(result.exitCode, 1);
      expect(result.stderr, contains('Cannot compare with origin/dev'));
    });
  });

  group('a package in a subfolder:', () {
    const pubspec =
        'name: x\ndev_dependencies:\n  build_runner: any\n  flutter_test:\n    sdk: flutter\n';
    const testFile = 'packages/x/test/x_test.dart';

    void tests(List<(String, String, String)> tests) => project.tests([
      for (final (path, name, result) in tests)
        // Flutter reports absolute paths.
        ('${app.root}/$path', name, result),
    ], folder: 'x/');

    t.setUp(() {
      app
        ..write('packages/x/pubspec.yaml', pubspec)
        ..write('packages/x/lib/x.dart', 'int x() => 1;\n')
        ..write(testFile, '')
        ..commit('chore: add a package');
      tests([(testFile, 'counts', 'success')]);
      project
        ..answer('x/lcov', 'SF:lib/x.dart\nDA:1,1\nend_of_record\n')
        ..answer('x/deps.json', '{"packages":[]}')
        ..answer('x/build', '');
    });

    test('is installed, and its tests and coverage count', () {
      project.answer('x/new_lock', 'http: 1.6.0\n');
      expect(project.preflight(), isEmpty);
      expect(app.repo().read('packages/x/pubspec.lock'), 'http: 1.6.0\n');
      expect(app.repo().read('pubspec.lock'), isNull);
      expect(project.report, contains('installed, also in packages/x/'));
      expect(project.facts['tests'], '2 passed, 0 failed (0 known), 0 skipped');
      expect(project.facts['coverage'], startsWith('100% of 1 changed lines'));
      expect(project.report, isNot(contains('not run')));
    });

    test('loads its own lib/ for the coverage, and not the one above', () {
      project.preflight();
      String loader(String folder) =>
          app.repo().read('${folder}build/standards/load_all_test.dart')!;
      expect(loader('packages/x/'), contains("import 'package:x/x.dart'"));
      expect(loader('packages/x/'), isNot(contains('package:app')));
      expect(loader(''), isNot(contains('x.dart')));
    });

    fails('that does not install', () => project.answer('x/pub_fails', ''), [
      'Dependencies (pub get)',
      'Generated code',
      'Formatting',
      'Analysis',
      'Tests',
      'Changed lines are tested',
      'Regression tests',
      'Dependency audit',
    ], 'flutter pub get failed (1) in packages/x/');
    fails(
      'with a failing test',
      () => tests([(testFile, 'counts', 'failure')]),
      ['Tests'],
      'failed: $testFile::counts',
    );
    fails(
      'whose test run stops early',
      () => project.answer('x/tests.json', '{"type":"start"}'),
      ['Tests', 'Changed lines are tested', 'Regression tests'],
      'packages/x/: The test run stopped',
    );
    fails(
      'with changed lines that no test runs',
      () => project.answer('x/lcov', 'SF:lib/x.dart\nDA:1,0\nend_of_record\n'),
      ['Changed lines are tested'],
      'packages/x/lib/x.dart: 1',
    );
    fails('without coverage', () => project.remove('x/lcov'), [
      'Changed lines are tested',
    ], 'wrote no coverage');
    fails('with changed code and no tests', () => app.delete(testFile), [
      'Tests',
    ], 'packages/x/ has changed code, but no tests');
    fails(
      'without flutter_test',
      () => app.write('packages/x/pubspec.yaml', 'name: x\n'),
      ['Tests', 'Changed lines are tested', 'Regression tests'],
      'packages/x/: Add flutter_test',
    );
    fails(
      'with a setting that hides tests',
      () => app.write('packages/x/dart_test.yaml', 'exclude_tags: "slow"\n'),
      ['Tests'],
      'packages/x/dart_test.yaml may hide tests: exclude_tags',
    );
    fails(
      'with a local package override',
      () => app
        ..write('.git/info/exclude', 'pubspec_overrides.yaml\n')
        ..write('packages/x/pubspec_overrides.yaml', 'dependency_overrides:\n'),
      ['Files match the commit'],
      'packages/x/pubspec_overrides.yaml changes the packages here only',
    );
    fails(
      'with a fix and no regression test',
      () => app.write('packages/x/lib/x.dart', 'int x() => 2;\n'),
      ['Regression tests'],
      'This is a bug fix',
      commit: 'fix: count from two\n\nThe server counts from two.',
    );
    fails(
      'with generated code that is out of date',
      () {
        app.write('packages/x/lib/x.g.dart', '// GENERATED CODE\n');
        project.answer('x/build', 'echo "// GENERATED CODE 2" >lib/x.g.dart');
      },
      ['Generated code'],
      'packages/x/lib/x.g.dart was not up to date',
    );

    test('a fix passes with a regression test of the package', () {
      app
        ..write('packages/x/lib/x.dart', 'int x() => 2;\n')
        ..write(testFile, "@Tags(['regression'])\nlibrary;\n")
        ..commit('fix: count from two\n\nThe server counts from two.');
      expect(project.preflight(), isEmpty);
    });

    test('its generator writes a changed file again, from an empty cache, '
        'also when the root has none', () {
      app
        ..write(
          'pubspec.yaml',
          app.repo().read('pubspec.yaml')!.replaceAll('build_runner', 'other'),
        )
        ..write('packages/x/lib/x.g.dart', '// GENERATED CODE\n')
        ..commit('chore: generate a file')
        ..git(['push', '-q', 'origin', 'HEAD:dev'])
        ..write('packages/x/lib/x.g.dart', '// GENERATED CODE 2\n')
        ..commit('chore: generate it again')
        ..write('packages/x/.dart_tool/build/graph', '');
      project.answer(
        'x/build',
        '[ -f .dart_tool/build/graph ] || echo "// GENERATED CODE 2" >lib/x.g.dart',
      );
      expect(project.preflight(), isEmpty);
      expect(project.report, contains('| up to date |'));
      // Not "is generated, but this run could not check all of it".
      expect(project.report, isNot(contains('x.g.dart')));
    });

    test('the form of the pull request lists its tests', () {
      project
        ..preflight()
        ..run('pr');
      expect(
        app.repo().read('build/standards/pull_request_chore_try-it.md'),
        contains('- `$testFile`: _Write here'),
      );
    });

    test('names a package without tests that did not change', () {
      app
        ..delete(testFile)
        ..commit('chore: remove a test')
        ..git(['push', '-q', 'origin', 'HEAD:dev']);
      expect(project.preflight(), isEmpty);
      expect(project.report, contains('without tests: packages/x/'));
    });

    test('is analyzed with its own packages, apart from the root', () {
      const own = 'packages/x/lib/x.dart';
      // Each run lacks the packages of the other one.
      project
        ..issues([(own, 'undefined_function')])
        ..issues([('lib/a.dart', 'undefined_function')], folder: 'x/');
      expect(project.preflight(), isEmpty);
      expect(project.report, contains('| 0 new errors, 0 new issues, 0 old'));

      project.issues([(own, 'undefined_class')], folder: 'x/');
      expect(project.preflight(), ['Analysis']);
      expect(project.log('analysis'), startsWith('error: $own:1 undefined_c'));
    });

    test('its build folder is not analyzed, like the one in the root', () {
      project.issues([('packages/x/build/a.dart', 'undefined_function')]);
      expect(project.preflight(), isEmpty);
      project.issues([('packages/x/lib/build/a.dart', 'undefined_function')]);
      expect(project.preflight(), ['Analysis']);
      expect(project.log('analysis'), contains('packages/x/lib/build/a.dart'));
    });

    test('the audit reads its packages and its lock file', () {
      const offline = {'https_proxy': 'http://127.0.0.1:1'};
      project.answer(
        'x/deps.json',
        '{"packages":[{"name":"a","version":"1.0.0","source":"hosted"}]}',
      );
      expect(project.run('standards', ['audit'], offline).exitCode, 1);
      expect(project.log('dependency_audit'), contains('osv.dev could not'));

      project.answer('x/deps.json', '{"packages":[]}');
      expect(project.run('standards', ['audit']).exitCode, 0);
      app.write('packages/x/pubspec.lock', 'http: 0.13.0\n');
      project.answer('x/new_lock', 'http: 1.6.0\n');
      expect(project.run('standards', ['audit']).exitCode, 1);
      expect(
        project.log('dependencies_pub_get_'),
        startsWith('packages/x/pubspec.lock changed'),
      );
    });

    test('an example is not one: its tests do not run, and it is named', () {
      for (final folder in ['', 'packages/x/']) {
        app
          ..write('${folder}example/pubspec.yaml', 'name: example\n')
          ..write('${folder}example/lib/main.dart', 'void main() {}\n')
          ..write('${folder}example/test/widget_test.dart', '');
      }
      app.commit('chore: add examples');
      project
        ..answer('example/pub_fails', '')
        ..answer('example/tests.json', '');
      expect(project.preflight(), isEmpty);
      expect(
        project.report,
        contains('not run: example/, packages/x/example/ |'),
      );
    });
  });

  group('baseline:', () {
    Baseline read() => Baseline.parse(app.repo().read(baselinePath)!);

    test('only shrinks', () {
      project.issues([('lib/b.dart', 'avoid_print')]);
      expect(project.run('standards', ['baseline']).exitCode, 0);
      expect(read().issues, isEmpty);
    });

    test('packages that do not install are recorded as "not yet"', () {
      app
        ..delete(baselinePath)
        ..commit('chore: start again');
      project.answer('pub_fails', '');
      final result = project.run('standards', ['baseline']);
      expect(result.exitCode, 1);
      expect(result.stderr, contains('the old issues were not recorded'));
      expect(read().pending, isTrue);

      app
        ..commit('chore: adopt')
        ..git(['push', '-q', 'origin', 'HEAD:dev']);
      project
        ..remove('pub_fails')
        ..issues([('lib/b.dart', 'avoid_print')]);
      expect(project.preflight(), ['Analysis']);
      expect(project.log('analysis'), contains('not recorded yet'));
      expect(project.run('standards', ['baseline']).exitCode, 0);
      expect(read().issueCount, 1);
      app.commit('chore: record the old issues');
      expect(project.preflight(), isEmpty);
      expect(project.report, contains('recorded for the first time, with 1'));
    });
  });

  group('hooks:', () {
    test('a merge keeps the message that git wrote', () {
      app
        ..git(['checkout', '-q', 'dev'])
        ..write('b.md', 'b\n')
        ..commit('chore: add b');
      final message = File('${app.root}/build/message')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync("Merge branch 'dev' into chore/try-it\n");
      int check() =>
          project.run('standards', ['check-message', message.path]).exitCode;
      expect(check(), 1);
      app
        ..git(['checkout', '-q', 'chore/try-it'])
        ..git(['merge', '-q', '--no-ff', '--no-commit', 'dev']);
      expect(check(), 0);
      message.writeAsStringSync('Merge\n\nGenerated with Codex\n');
      expect(check(), 1);
    });

    test('work in a linked worktree does not touch its index', () {
      expect(project.run('standards', ['hooks']).exitCode, 0);
      final tree = '${project.tools.root}/tree';
      app.git(['worktree', 'add', '-q', '-b', 'chore/other', tree]);
      File('$tree/new.md').writeAsStringSync('x\n');
      project.tools.write(
        'gitconfig',
        '[url "file://${project.release.root}"]\n  insteadOf = $repositoryUrl\n',
      );
      final result = Process.runSync(
        'bash',
        ['-c', 'git add new.md && git commit -q -m "chore: add a file"'],
        workingDirectory: tree,
        environment: {
          'PATH': '${project.tools.root}/bin:${Platform.environment['PATH']}',
          // An empty cache, so that the hook has to clone the standard.
          'XDG_CACHE_HOME': '${project.tools.root}/other_cache',
          'GIT_CONFIG_GLOBAL': '${project.tools.root}/gitconfig',
          'GIT_AUTHOR_NAME': 'Test',
          'GIT_AUTHOR_EMAIL': 'test@example.com',
          'GIT_COMMITTER_NAME': 'Test',
          'GIT_COMMITTER_EMAIL': 'test@example.com',
        },
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final status = Process.runSync('git', ['-C', tree, 'status', '--short']);
      expect(status.stdout, isEmpty);
      final files = Process.runSync('git', [
        '-C', tree, 'show', '--name-only', '--format=', //
      ]);
      expect(files.stdout, 'new.md\n');
    });
  });

  group('pr.sh:', () {
    late String branch;
    ProcessResult pr([List<String> args = const []]) => project.run('pr', args);
    File draft([String name = 'chore_try-it']) =>
        File('${app.root}/build/standards/pull_request_$name.md');
    void push() => app.git(['push', '-q', 'origin', branch]);

    /// Answers every question that the tool left open.
    void fillIn([String name = 'chore_try-it']) {
      var count = 0;
      draft(name).writeAsStringSync(
        draft(name)
            .readAsStringSync()
            .replaceFirst('- [ ] Build', '- [x] Build')
            .replaceAllMapped(
              RegExp(r'_Write here[^_]*_'),
              (_) => 'Answer number ${++count}, in words.',
            ),
      );
    }

    t.setUp(() => branch = app.git(['rev-parse', '--abbrev-ref', 'HEAD']));

    test('opens a pull request when all is good', () {
      expect(project.preflight(), isEmpty);
      push();
      var result = pr();
      expect(result.exitCode, 1);
      expect(result.stderr, contains('What and why: not filled in.'));
      fillIn();
      result = pr();
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
        project.ghLog,
        contains('pr create --head chore/try-it --base dev'),
      );
    });

    test('needs a passing run of this very commit, and a push', () {
      expect(pr().stderr, contains('There is no preflight report'));
      project.preflight();
      app
        ..write('README.md', 'Changed\n')
        ..commit('chore: change the readme');
      expect(pr().stderr, contains('There is no preflight report'));
      project.preflight();
      pr();
      fillIn();
      expect(pr().stderr, contains('Push this commit first'));
      expect(project.ghLog, isNot(contains('pr create')));
    });

    test('a failed preflight opens only with a warning', () {
      project
        ..tests([('test/b_test.dart', 'b', 'failure')])
        ..preflight();
      expect(pr().stderr, contains('Preflight did not pass'));
      pr(['--allow-failing']);
      fillIn();
      expect(project.run('standards', ['hooks']).exitCode, 0);
      final result = pr(['--allow-failing']);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
        project.remote.git(['rev-parse', branch]),
        app.git(['rev-parse', 'HEAD']),
      );
      expect(
        app.repo().read('build/standards/pull_request_body.md'),
        startsWith('> '),
      );
    });

    const source = "const key = 'AKIA${'Q7ZX2M4KD9WPL3TB'}';\n";

    test('a new secret never leaves this computer', () {
      app
        ..write('lib/a.dart', source)
        ..commit('feat: add a key\n\nThe server needs it.');
      expect(project.preflight(), contains('Secret scan'));
      expect(
        pr(['--allow-failing']).stderr,
        contains('This branch adds a secret'),
      );
    });

    test('a secret that a later commit deleted is still found', () {
      app
        ..write('lib/a.dart', source)
        ..commit('feat: add a key\n\nThe server needs it.')
        ..write('lib/a.dart', 'int one() => 1; // more\n')
        ..commit('chore: remove the key');
      expect(project.preflight(), contains('Secret scan'));
      expect(
        app.repo().read('build/preflight/secret_scan.log'),
        contains('in an earlier commit of this branch'),
      );
      expect(
        pr(['--allow-failing']).stderr,
        contains('This branch adds a secret'),
      );
    });

    test('a version that git cannot read fails the scan', () {
      app
        ..write('lib/b.dart', 'int b() => 1;\n')
        ..commit('chore: add a file');
      final blob = app.git(['rev-parse', 'HEAD:lib/b.dart']).trim();
      app
        ..git(['rm', '-q', 'lib/b.dart'])
        ..commit('chore: remove it');
      File(
        '${app.root}/.git/objects/${blob.substring(0, 2)}/${blob.substring(2)}',
      ).deleteSync();
      expect(project.preflight(), contains('Secret scan'));
    });

    test('a secret that only moved in the branch is found at each path', () {
      app
        ..write(
          'tool/security/secret_scan_allowlist.txt',
          'lib/a.dart aws-access-key # test key\n',
        )
        ..write('lib/b.dart', source)
        ..commit('chore: add a key')
        ..git(['mv', '-f', 'lib/b.dart', 'lib/a.dart'])
        ..commit('chore: move the key');
      expect(project.preflight(), contains('Secret scan'));
      expect(
        app.repo().read('build/preflight/secret_scan.log'),
        contains('lib/b.dart:1'),
      );
    });

    test('a secret that is on the server already can still be pushed', () {
      app
        ..write('lib/key.dart', source)
        ..commit('chore: add a key')
        ..git(['push', '-q', 'origin', 'HEAD:dev'])
        ..git(['fetch', '-q'])
        ..write('lib/a.dart', 'int one() => 1; // more\n')
        ..commit('chore: change something else');
      expect(project.preflight(), contains('Secret scan'));
      pr(['--allow-failing']);
      fillIn();
      final result = pr(['--allow-failing']);
      expect(result.exitCode, 0, reason: '${result.stderr}');
    });

    test('another branch starts with an empty form', () {
      project.preflight();
      pr();
      fillIn();
      app.git(['checkout', '-q', '-b', 'chore/second']);
      project.preflight();
      expect(pr().stderr, contains('What and why: not filled in.'));
      expect(draft('chore_second').existsSync(), isTrue);
    });

    test('the base branch has no pull request', () {
      app.git(['checkout', '-q', 'dev']);
      expect(pr().stderr, contains('This is the base branch'));
    });

    test('main as the base branch needs no --promote', () {
      app.write('standards.yaml', 'kind: logic_package\nbase: main\n');
      project.remote.git(['update-ref', '-d', 'refs/heads/dev']);
      expect(pr(['--promote']).stderr, contains('leave out --promote'));
      expect(pr().stderr, contains('There is no preflight report'));
    });

    test('--check reads the title and the form', () {
      project.preflight();
      pr();
      fillIn();
      void online(String title) => project.answer(
        'pr.json',
        jsonEncode({
          'title': title,
          'body': draft().readAsStringSync(),
          'headRefOid': app.git(['rev-parse', 'HEAD']),
          'baseRefName': 'dev',
        }),
      );
      online('chore: add a readme');
      expect(pr(['--check', '1']).stdout, contains('The form is complete'));
      online('My changes');
      expect(pr(['--check', '1']).stderr, startsWith('Title: '));
    });

    group('main takes the files of dev:', () {
      const refused = 'Only the exact files of origin/dev can go into main';

      /// `main` has old commits that no rule allows, and files that dev dropped.
      t.setUp(() {
        app
          ..git(['push', '-q', 'origin', 'HEAD:dev'])
          ..git(['checkout', '-q', '-b', 'old', 'dev'])
          ..write('lib/Old Page.dart', 'int old()=>1;\n' * 700)
          ..commit('Old work.')
          ..write('lib/a.dart', 'int one() => 3;\n')
          ..commit('fix: count from three')
          ..git(['push', '-q', 'origin', 'HEAD:main'])
          ..git(['fetch', '-q', 'origin'])
          ..git(['checkout', '-q', '-b', 'release/dev-to-main', 'origin/dev'])
          ..git([
            'merge',
            '-q',
            '-s',
            'ours',
            '-m',
            'Join main',
            'origin/main',
          ]);
        branch = 'release/dev-to-main';
      });

      ProcessResult promote() =>
          pr(['--promote', '--title', 'chore: release dev to main']);
      void online() => project.answer(
        'pr.json',
        jsonEncode({
          'title': 'chore: release dev to main',
          'body': draft('release_dev-to-main').readAsStringSync(),
          'headRefOid': app.git(['rev-parse', 'HEAD']),
          'baseRefName': 'main',
        }),
      );

      test('a full join passes every step and opens into main', () {
        expect(project.preflight(), isEmpty);
        expect(project.report, contains('| Commit messages | PASS |'));
        expect(project.report, contains('| 0 commits |'));
        push();
        promote();
        fillIn('release_dev-to-main');
        final result = promote();
        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(
          project.ghLog,
          contains('pr create --head release/dev-to-main --base main'),
        );
        online();
        expect(pr(['--check', '1']).stdout, contains('The form is complete'));
      });

      test('a join with one more changed file is refused', () {
        app
          ..write('README.md', 'One more\n')
          ..commit('docs: change the readme');
        expect(project.preflight(), isEmpty);
        push();
        expect(promote().stderr, contains(refused));

        // Nor as an update of a pull request that was open already.
        const title = ['--title', 'chore: release dev to main'];
        pr(title);
        fillIn('release_dev-to-main');
        project.answer('open', '1 main\n');
        expect(pr(title).stderr, contains('--promote'));
        expect(project.ghLog, isNot(contains('pr create')));
        expect(project.ghLog, isNot(contains('pr edit')));
      });

      test('--check reads the commit of the pull request, not this one', () {
        app
          ..write('README.md', 'One more\n')
          ..commit('docs: change the readme');
        expect(project.preflight(), isEmpty);
        push();
        pr(['--title', 'chore: release dev to main']);
        fillIn('release_dev-to-main');
        online();
        app.git(['checkout', '-q', 'origin/dev']);
        expect(pr(['--check', '1']).stderr, contains(refused));
      });

      test('a new commit with a bad message still fails', () {
        app
          ..commit('More work.')
          // The server decides what is on main, not this clone.
          ..git(['update-ref', 'refs/remotes/origin/main', 'HEAD']);
        expect(project.preflight(), ['Commit messages']);
      });

      test('main is read from the server when this clone is behind', () {
        app.git(['update-ref', 'refs/remotes/origin/main', 'origin/dev']);
        expect(project.preflight(), isEmpty);
        expect(project.report, contains('| 0 commits |'));
      });

      /// Both ways into `main`: a new pull request, and one that is open.
      void expectRefused(String reason) {
        const title = ['--title', 'chore: release dev to main'];
        expect(project.preflight(), isEmpty);
        push();
        pr(title);
        fillIn('release_dev-to-main');
        online();
        expect(pr(['--check', '1']).stderr, contains(reason));
        expect(promote().stderr, contains(reason));
        expect(project.ghLog, isNot(contains('--base main --title')));
      }

      void useBase(String base) =>
          app.write('standards.yaml', 'kind: logic_package\nbase: $base\n');

      test('a branch cannot name another base to bring its own files', () {
        useBase('dev2');
        app
          ..write('README.md', 'Not reviewed\n')
          ..commit('chore: tidy the settings')
          ..git(['push', '-q', 'origin', 'HEAD:dev2']);
        expectRefused(refused);
      });

      test('nor name main itself as the base', () {
        // Here main does not have the standard yet, so any base may be set.
        app
          ..git(['checkout', '-q', '-b', 'older', 'origin/dev'])
          ..delete('.standards-version')
          ..commit('chore: before the standard')
          ..git(['push', '-q', '-f', 'origin', 'HEAD:main'])
          ..git(['checkout', '-q', branch])
          ..git(['reset', '-q', '--hard', 'older'])
          ..git(['checkout', '-q', 'origin/dev', '--', '.standards-version']);
        useBase('main');
        app
          ..write('README.md', 'Not reviewed\n')
          ..commit('chore: tidy the settings');
        expect(project.preflight(), isEmpty);
        push();
        const title = ['--title', 'chore: release dev to main'];
        expect(pr(title).stderr, contains(refused));
        expect(promote().stderr, contains(refused));
        draft('release_dev-to-main')
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(project.report);
        online();
        expect(pr(['--check', '1']).stderr, contains(refused));
        expect(project.ghLog, isNot(contains('pr create')));
      });

      test(
        'the report must compare with dev, also when dev says otherwise',
        () {
          useBase('dev2');
          app
            ..commit('chore: name another base')
            ..git(['push', '-q', 'origin', 'HEAD:dev', 'HEAD:dev2']);
          expectRefused('Preflight: it did not compare with dev.');
        },
      );

      test('a branch that does not contain main is refused', () {
        app.git(['reset', '-q', '--hard', 'origin/dev']);
        expectRefused('does not contain origin/main');
      });

      test('the server decides what dev is, in every kind of clone', () {
        app
          ..write('README.md', 'One more\n')
          ..commit('docs: change the readme');
        expect(project.preflight(), isEmpty);
        push();
        app
          ..git([
            'config', 'remote.origin.fetch', //
            '+refs/heads/main:refs/remotes/origin/main',
          ])
          ..git(['update-ref', 'refs/remotes/origin/dev', 'HEAD']);
        expect(promote().stderr, contains(refused));
      });

      test('the server decides what main is, in every kind of clone', () {
        app.git(['reset', '-q', '--hard', 'origin/dev']);
        expect(project.preflight(), isEmpty);
        push();
        app
          ..git([
            'config', 'remote.origin.fetch', //
            '+refs/heads/dev:refs/remotes/origin/dev',
          ])
          ..git(['update-ref', 'refs/remotes/origin/main', 'HEAD']);
        expect(promote().stderr, contains('does not contain origin/main'));
      });

      test('a join is refused when dev moved on', () {
        expect(project.preflight(), isEmpty);
        push();
        app.git(['checkout', '-q', '-b', 'chore/next', 'origin/dev']);
        app
          ..write('README.md', 'Next\n')
          ..commit('docs: change the readme')
          // Straight to the server, so that this clone does not know of it.
          ..git(['push', '-q', project.remote.root, 'HEAD:dev'])
          ..git(['checkout', '-q', branch]);
        expect(promote().stderr, contains(refused));
      });
    });
  });
}
