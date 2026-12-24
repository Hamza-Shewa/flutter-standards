import 'dart:io';

import 'package:flutter_standards_preflight/src/baseline.dart';
import 'package:flutter_standards_preflight/src/push_guard.dart';
import 'package:flutter_standards_preflight/src/repo.dart';
import 'package:flutter_standards_preflight/src/standard.dart';
import 'package:test/test.dart' hide setUp;
import 'package:test/test.dart' as t show setUp;

import 'support.dart';

void main() {
  late Sandbox box;
  late Sandbox standardBox;
  late Standard standard;

  t.setUp(() {
    standardBox = Sandbox();
    standard = releasedStandard(standardBox);
    box = Sandbox()
      ..write('pubspec.yaml', 'name: app\ndev_dependencies:\n  lints: any\n')
      ..write('AGENTS.md', '# Ours\n\nKeep this.\n')
      ..write('standards.yaml', 'kind: app\nbase: dev\n')
      ..write('.github/PULL_REQUEST_TEMPLATE.md', 'old form');
    box.commit();
    setUp(box.repo(), standard, flutterVersion: '3.47.5');
    box.commit('adopt');
  });

  List<String> lock({String kind = 'app', String base = 'dev'}) =>
      checkLock(box.repo(kind: kind, base: base), standard);

  test('the lint list has the rules with a capital letter in their name', () {
    final list = File(
      '../../templates/analysis_options.yaml',
    ).readAsStringSync();
    // Without the plugin, which needs a published version.
    box
      ..write('analysis_options.yaml', list.substring(list.indexOf('linter:')))
      ..write(
        'lib/a.dart',
        'Iterable<Object> texts(List<Object> a) => a.where((e) => e is String);\n'
            'Map<int, int> same(List<int> a) =>\n'
            '    Map.fromIterable(a, key: (e) => e as int, value: (e) => 1);\n',
      );
    final result = Process.runSync(Platform.resolvedExecutable, [
      'analyze',
      '--format=json',
      '${box.root}/lib',
    ]);
    // The analyzer reports the names in lower case.
    expect(result.stdout, contains('"prefer_iterable_wheretype"'));
    expect(
      result.stdout,
      contains('"prefer_for_elements_to_map_fromiterable"'),
    );
  }, tags: 'regression');

  test('setup leaves a repository that passes, and is stable', () {
    expect(lock(), isEmpty);
    expect(setUp(box.repo(), standard, flutterVersion: '9.9.9'), isEmpty);
    expect(box.git(['status', '--porcelain']), isEmpty);
  });

  test('setup keeps what the repository had', () {
    final repo = box.repo();
    expect(repo.read('AGENTS.md'), startsWith('# Ours\n\nKeep this.\n\n<!--'));
    expect(repo.read('pubspec.yaml'), contains('  lints: any\n'));
    expect(repo.read('.flutter-version'), '3.47.5\n');
    expect(
      box.git(['ls-files', '.github']),
      '.github/pull_request_template.md',
    );
  });

  test('setup says what it replaces, and keeps the text of CLAUDE.md', () {
    box
      ..write('CLAUDE.md', 'Our own rules.\n')
      ..write('analysis_options.yaml', 'linter:\n');
    expect(
      setUp(box.repo(), standard),
      unorderedEquals(['CLAUDE.md', 'analysis_options.yaml (replaced)']),
    );
    expect(box.repo().read('CLAUDE.md'), '@AGENTS.md\n\nOur own rules.\n');
    expect(lock(), isEmpty);
  });

  test('a logic package gets no UI test dependency', () {
    final other = Sandbox()..write('pubspec.yaml', 'name: logic\n');
    other.commit();
    setUp(other.repo(kind: 'logic_package'), standard);
    expect(other.repo().read('pubspec.yaml'), 'name: logic\n');
    expect(checkLock(other.repo(kind: 'logic_package'), standard), isEmpty);
  });

  group('the lock fails when', () {
    void breaks(String name, void Function() change, String expected) {
      test(name, () {
        change();
        expect(lock(), contains(contains(expected)));
      });
    }

    for (final path in [
      'analysis_options.yaml',
      'tool/preflight.sh',
      'tool/pr.sh',
      'tool/standards.sh',
      '.github/pull_request_template.md',
    ]) {
      breaks(
        '$path has one more character',
        () => box.write(path, '${box.repo().read(path)}#'),
        '$path was changed',
      );
    }
    breaks(
      'a locked file is deleted',
      () => box.delete('analysis_options.yaml'),
      'analysis_options.yaml is missing',
    );
    breaks(
      'a folder has its own lint file',
      () => box.write('lib/analysis_options.yaml', ''),
      'lib/analysis_options.yaml: only the one in the root',
    );
    breaks(
      'there is a second form',
      () => box.write('docs/pull_request_template.md', ''),
      'a second pull request template',
    );
    breaks(
      'the agent rules are edited',
      () => box.write(
        'AGENTS.md',
        box.repo().read('AGENTS.md')!.replaceFirst('mandatory', 'optional'),
      ),
      'AGENTS.md',
    );
    breaks(
      'CLAUDE.md does not lead to the agent rules',
      () => box.write('CLAUDE.md', 'Our own rules.\n'),
      'CLAUDE.md: the line "@AGENTS.md" is missing',
    );
    breaks(
      'the UI test package is another version',
      () => box.write(
        'pubspec.yaml',
        box.repo().read('pubspec.yaml')!.replaceFirst(standard.sha, 'main'),
      ),
      'flutter_standards_ui_test',
    );
    breaks(
      'a script cannot run',
      () => Process.runSync('chmod', ['-x', '${box.root}/tool/pr.sh']),
      'tool/pr.sh is not executable',
    );
    breaks('the kind changes', () {
      box.write('standards.yaml', 'kind: logic_package\nbase: dev\n');
      box.commit();
      box.write('standards.yaml', 'kind: app\nbase: dev\n');
    }, 'kind can only change');

    for (final (name, yaml) in [
      ('base', 'kind: app\nbase: mine\nlanguages: assets/i18n\n'),
      ('languages', 'kind: app\nbase: dev\n'),
    ]) {
      test('the setting "$name" changes', () {
        box.write(
          'standards.yaml',
          'kind: app\nbase: dev\nlanguages: assets/i18n\n',
        );
        final repo = Repo(
          box.root,
          config: Config.parse(yaml),
          baseRef: box.commit(),
        );
        expect(
          checkLock(repo, standard),
          contains('standards.yaml: $name can only change with a new version.'),
        );
      });
    }

    test('the version is not released', () {
      standardBox.commit('not tagged');
      final loose = Standard(standardBox.root);
      setUp(box.repo(), loose);
      expect(
        checkLock(box.repo(), loose),
        contains(contains('is not a released version')),
      );
    });

    test('the version goes back', () {
      final newer = releasedStandard(standardBox, tag: 'v1.1.0');
      setUp(box.repo(), newer);
      final base = box.commit('update');
      expect(checkLock(box.repo(base: base), newer), isEmpty);

      standardBox.git(['checkout', '-q', 'v1.0.0']);
      final older = Standard(standardBox.root);
      setUp(box.repo(), older);
      expect(
        checkLock(box.repo(base: base), older),
        contains(contains('goes back to an older version')),
      );
    });
  });

  group('the baseline', () {
    String withIssues(int count) => Baseline(
      issues: {
        'lib/a.dart': {'avoid_print': count},
      },
      coverage: 10,
    ).encode();
    late String base;
    t.setUp(() {
      box.write(baselinePath, withIssues(2));
      base = box.commit('baseline');
    });
    test('may shrink', () {
      box.write(baselinePath, withIssues(1));
      expect(lock(base: base), isEmpty);
    });
    test('may not grow or disappear', () {
      box.write(baselinePath, withIssues(3));
      expect(lock(base: base), contains(contains('avoid_print 2 -> 3')));
      box.delete(baselinePath);
      expect(lock(base: base), contains(contains('was deleted')));
    });
    test('may not appear later, or it would hide new issues', () {
      box.delete(baselinePath);
      final without = box.commit('lost');
      box.write(baselinePath, withIssues(1));
      expect(lock(base: without), contains(contains('avoid_print 0 -> 1')));
    });
    test('may be recorded once, after the packages install', () {
      box.write(baselinePath, Baseline.notRecorded().encode());
      final pending = box.commit('adopt');
      box.write(baselinePath, withIssues(3));
      expect(lock(base: pending), isEmpty);
      final recorded = box.commit('record');
      box.write(baselinePath, withIssues(4));
      expect(lock(base: recorded), contains(contains('avoid_print 3 -> 4')));
      box.write(baselinePath, Baseline.notRecorded().encode());
      expect(lock(base: recorded), contains(contains('recorded already')));
    });
    test('that cannot be read says so', () {
      for (final text in ['{}', '<<<<<<< HEAD', '[]']) {
        expect(
          () => Baseline.parse(text),
          throwsA(
            isA<StandardsError>().having(
              (e) => e.message,
              'message',
              contains('cannot be read'),
            ),
          ),
          reason: text,
        );
      }
    });
    test('may grow with a new version of the standard', () {
      final newer = releasedStandard(standardBox, tag: 'v1.1.0');
      setUp(box.repo(), newer);
      box.write(baselinePath, withIssues(3));
      expect(checkLock(box.repo(base: base), newer), isEmpty);
    });
  });

  test('the UI test dependency is added once, in every pubspec', () {
    for (final pubspec in [
      'name: a\n',
      'name: a\ndev_dependencies:\n  lints: any\n',
      'name: a\ndev_dependencies:\n${uiTestDependency('old')}  lints: any\n',
    ]) {
      final result = withUiTestDependency(pubspec, 'new');
      expect('flutter_standards_ui_test'.allMatches(result), hasLength(1));
      expect(result, contains(uiTestDependency('new')));
      expect(result.contains('lints'), pubspec.contains('lints'));
      expect(withUiTestDependency(result, 'new'), result);
    }
  });

  test('the newest release is a commit, not a tag object', () {
    expect(
      newestRelease(
        'tag2\trefs/tags/v2.0.0\ncommit2\trefs/tags/v2.0.0^{}\nc1\trefs/tags/v1.0.0\n',
      ),
      'commit2',
    );
    expect(
      newestRelease('c2^\trefs/tags/v2.0.0^{}\nt2\trefs/tags/v2.0.0\n'),
      'c2^',
    );
    expect(newestRelease('c1\trefs/tags/v1.0.0\n'), 'c1');
    expect(
      newestRelease('c2\trefs/tags/v2.0.0-rc.1\nc1\trefs/tags/v1.0.0\n'),
      'c1',
    );
    expect(newestRelease(''), isNull);
  });

  group('push', () {
    late Repo repo;
    late String sha;
    String line({String? commit, String ref = 'refs/heads/feature/x'}) =>
        'refs/heads/x ${commit ?? sha} $ref ${'0' * 40}\n';
    void report(String text) => box.write('build/preflight/report.md', text);
    t.setUp(() {
      repo = box.repo();
      sha = box.git(['rev-parse', 'HEAD']);
    });

    test('passes with a report for exactly this commit', () {
      report('# Preflight: PASSED\n\n- Commit: `$sha` on `x`\n');
      expect(checkPush(repo, line()), isEmpty);
    });
    for (final (name, text) in [
      ('no report', ''),
      ('a failed one', '# Preflight: FAILED\n- Commit: `SHA`'),
      ('one of another commit', '# Preflight: PASSED\n- Commit: `abc`'),
      (
        'one with uncommitted changes',
        '# Preflight: PASSED\n- Commit: `SHA`\n**uncommitted changes**',
      ),
      (
        'an incomplete one',
        '# Preflight: PASSED\n- Commit: `SHA`\n**Incomplete run**',
      ),
    ]) {
      test('is blocked with $name', () {
        report(text.replaceAll('SHA', sha));
        expect(checkPush(repo, line()), hasLength(1));
      });
    }
    test('deleting a branch or pushing a tag needs no report', () {
      expect(checkPush(repo, line(commit: '0' * 40)), isEmpty);
      expect(checkPush(repo, line(ref: 'refs/tags/v1')), isEmpty);
    });

    test('a commit that is on the server already needs no report', () {
      box.git(['update-ref', 'refs/remotes/origin/dev', sha]);
      expect(checkPush(repo, line()), isEmpty);
    });

    test('a failed report is enough for pr.sh, but not on the base', () {
      List<String> push([String ref = 'refs/heads/feature/x']) =>
          checkPush(repo, line(ref: ref), allowFailing: true);
      const noSecrets =
          '| Files match the commit | PASS | 0s | yes |\n'
          '| Secret scan | PASS | 1s | yes |';
      report('# Preflight: FAILED\n- Commit: `$sha`\n$noSecrets');
      expect(push(), isEmpty);
      expect(push('refs/heads/dev'), hasLength(1));
      report(
        '# Preflight: FAILED\n- Commit: `$sha`\n**uncommitted changes**\n$noSecrets',
      );
      expect(push(), hasLength(1));
      report('# Preflight: FAILED\n- Commit: `abc`\n$noSecrets');
      expect(push(), hasLength(1));
      report(
        '# Preflight: FAILED\n- Commit: `$sha`\n'
        '${noSecrets.replaceFirst('scan | PASS', 'scan | **FAIL**')}',
      );
      expect(push(), hasLength(1));
      report(
        '# Preflight: FAILED\n- Commit: `$sha`\n'
        '${noSecrets.replaceFirst('commit | PASS', 'commit | **FAIL**')}',
      );
      expect(push(), hasLength(1));
    });

    test('a shared hooks folder is left alone', () {
      box.git(['config', 'core.hooksPath', '${box.root}/shared']);
      expect(() => installHooks(repo), throwsA(isA<StandardsError>()));
      expect(Directory('${box.root}/shared').existsSync(), isFalse);
    });

    test('the hook is installed once and never replaces another', () {
      final paths = installHooks(repo);
      expect(paths, hasLength(2));
      final path = paths.first;
      expect(File(path).readAsStringSync(), contains('check-push'));
      expect(installHooks(repo), paths);
      File(path).writeAsStringSync('#!/bin/sh\necho mine\n');
      expect(() => installHooks(repo), throwsA(isA<StandardsError>()));
      expect(File(path).readAsStringSync(), contains('mine'));
    });
  });
}
