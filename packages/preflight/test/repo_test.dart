import 'package:flutter_standards_preflight/src/repo.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  group('standards.yaml', () {
    test('reads every key and skips comments', () {
      final config = Config.parse(
        '# what this is\nkind: app # an app\nbase: develop\nlanguages: assets/i18n\nskills: one, two\n',
      );
      expect(config.kind, 'app');
      expect(config.base, 'develop');
      expect(config.languages, 'assets/i18n');
      expect(config.skills, ['one', 'two']);
    });

    test('only a logic package has no UI', () {
      expect(Config(kind: 'app', base: 'dev').hasUi, isTrue);
      expect(Config(kind: 'ui_package', base: 'dev').hasUi, isTrue);
      expect(Config(kind: 'logic_package', base: 'dev').hasUi, isFalse);
    });

    for (final (name, text) in [
      ('an unknown kind', 'kind: game\nbase: dev'),
      ('an unknown key', 'kind: app\nbase: dev\nskip: tests'),
      ('no base', 'kind: app'),
      ('a feature branch as base', 'kind: app\nbase: feature/x'),
      ('a line without a colon', 'kind: app\nbase: dev\nhello'),
    ]) {
      test('refuses $name', () {
        expect(() => Config.parse(text), throwsA(isA<StandardsError>()));
      });
    }
  });

  group('packages in subfolders', () {
    late Sandbox box;
    setUp(() {
      box = Sandbox();
      for (final folder in [
        '', 'example/', 'packages/x/', 'packages/x/example/', //
        'packages/x/y/', 'packages/example/', 'test/data/', //
        'packages/x/test/data/',
      ]) {
        box.write('${folder}pubspec.yaml', '');
      }
      box.commit();
    });

    test('are all but the example of a package and the data of a test', () {
      expect(box.repo().nested, [
        'packages/example/', 'packages/x/', 'packages/x/y/', //
      ]);
    });

    test('a file belongs to the closest one', () {
      final repo = box.repo();
      for (final (path, package) in [
        ('lib/a.dart', ''),
        ('packages/xx/lib/a.dart', ''),
        ('packages/x/lib/a.dart', 'packages/x/'),
        ('packages/x/y/lib/a.dart', 'packages/x/y/'),
        ('packages/x/example/lib/a.dart', 'packages/x/'),
      ]) {
        expect(repo.packageOf(path), package, reason: path);
        expect('$package${repo.inPackage(path)}', path);
      }
    });
  });

  group('changes since the base', () {
    late Sandbox box;
    late String base;
    setUp(() {
      box = Sandbox()
        ..write('lib/same.dart', 'a\n')
        ..write('lib/edited.dart', 'one\ntwo\nthree\n')
        ..write('lib/old name.dart', 'a long enough body\nto be a rename\n')
        ..write('lib/gone.dart', 'x\n');
      base = box.commit();
    });

    test('lists new, changed and renamed files, not deleted ones', () {
      box
        ..write('lib/edited.dart', 'one\n2\nthree\n')
        ..write('lib/added.dart', 'new\n')
        ..delete('lib/gone.dart')
        ..git(['mv', 'lib/old name.dart', 'lib/new name.dart'])
        ..commit()
        ..write('lib/untracked.dart', 'a\nb\n');
      expect(box.repo(base: base).changed, {
        'lib/edited.dart': 'lib/edited.dart',
        'lib/added.dart': null,
        'lib/new name.dart': 'lib/old name.dart',
        'lib/untracked.dart': null,
      });
    });

    test('gives the numbers of the changed lines', () {
      box
        ..write('lib/edited.dart', 'one\n2\nthree\nfour\n')
        ..commit()
        ..write('lib/untracked.dart', 'a\nb\n');
      expect(box.repo(base: base).changedLines, {
        'lib/edited.dart': {2, 4},
        'lib/untracked.dart': {1, 2},
      });
    });

    test('a changed line that looks like a header does not hide the rest', () {
      expect(
        parseChangedLines(
          'diff --git a/x.dart b/x.dart\n--- a/x.dart\n+++ b/x.dart\n'
          '@@ -1 +1,2 @@\n-a\n+++ b/evil.dart\n+b\n@@ -9,0 +11 @@\n+c\n',
        ),
        {
          'x.dart': {1, 2, 11},
        },
      );
    });

    test('says what to do when the base is unknown', () {
      expect(
        () => box.repo(base: 'origin/nope').mergeBase,
        throwsA(
          isA<StandardsError>().having(
            (e) => e.message,
            'message',
            contains('git fetch origin'),
          ),
        ),
      );
    });
  });
}
