import 'package:flutter_standards_preflight/src/change_rules.dart';
import 'package:test/test.dart';

import 'support.dart';

String lines(int count) => 'x\n' * count;

void main() {
  group('size', () {
    late Sandbox box;
    late String base;
    setUp(() {
      box = Sandbox()
        ..write('lib/old.dart', lines(50))
        ..write('lib/gone.dart', lines(5000));
      base = box.commit();
    });
    ChangeSize size() => ChangeSize.of(box.repo(base: base));

    test('600 lines pass and 601 fail, committed or not', () {
      box
        ..write('lib/a.dart', lines(400))
        ..commit()
        ..write('lib/b.dart', lines(200));
      expect(size().codeLines, 600);
      expect(size().problems, isEmpty);
      box.write('lib/c.dart', lines(1));
      expect(size().problems.single, contains('601 changed lines'));
    });

    test('20 files pass and 21 fail', () {
      for (var i = 0; i < 20; i++) {
        box.write('lib/f$i.dart', 'final a = $i;\n');
      }
      expect(size().problems, isEmpty);
      box.write('README.md', 'x\n');
      expect(size().problems.single, contains('21 changed files'));
    });

    test('tests have their own limit', () {
      box.write('test/a_test.dart', lines(1200));
      expect(size().problems, isEmpty);
      expect(size().codeLines, 0);
      box.write('test/b_test.dart', lines(1));
      expect(size().problems.single, contains('1201 changed lines of tests'));
    });

    test('removed lines of a changed file count', () {
      box
        ..write('lib/old.dart', lines(20))
        ..commit();
      expect(size().codeLines, 30);
    });

    test('a deleted file is a file without lines, a moved one has none', () {
      box
        ..delete('lib/gone.dart')
        ..git(['mv', 'lib/old.dart', 'lib/new.dart'])
        ..commit();
      expect(size().lines, {'lib/gone.dart': 0, 'lib/new.dart': 0});
    });

    test('generated files, lock files and images do not count', () {
      for (final path in [
        'lib/a.g.dart',
        'pubspec.lock',
        'test/goldens/a.png',
        'tool/standards/baseline.json',
        'analysis_options.yaml',
      ]) {
        box.write(path, lines(3000));
      }
      box.commit();
      expect(size().lines, isEmpty);
    });

    test('names the largest area first', () {
      box
        ..write('lib/pages/home/a.dart', lines(5))
        ..write('lib/pages/login/parts/b.dart', lines(9))
        ..write('README.md', lines(1));
      expect(size().areas.keys, [
        'lib/pages/login',
        'lib/pages/home',
        '(root)',
      ]);
    });
  });

  group('branch', () {
    for (final name in ['feature/card-limits', 'fix/abc-12', 'release/2.4.0']) {
      test('$name passes', () => expect(checkBranch(name), isNull));
    }
    for (final name in [
      'card-limits',
      'feature/Card-Limits',
      'feature/card_limits',
      'new/card-limits',
      'feature/a/b',
      'feature/',
      'feature/${'a' * 60}',
    ]) {
      test('$name fails', () => expect(checkBranch(name), isNotNull));
    }
  });

  group('commit message', () {
    test('a good one passes', () {
      expect(
        checkMessage(
          'fix(transfers): refuse an amount above the limit\n\n'
          'The server refused it too late.\n\nRefs: ABC-1\n# git hint\n',
        ),
        isEmpty,
      );
      expect(checkMessage('docs: explain the setup\n'), isEmpty);
    });
    for (final (name, message, expected) in [
      ('no type', 'update login page', 'use "<type>'),
      ('an unknown type', 'feature: add login page', 'use "<type>'),
      ('a type in capitals', 'Docs: explain the setup', 'use "<type>'),
      ('one word', 'docs: updates', 'more than one word'),
      ('a long first line', 'docs: explain ${'a' * 60}', '72 characters'),
      ('a full stop', 'docs: explain the setup.', 'full stop'),
      ('no empty line', 'docs: explain it\nmore', 'second line'),
      ('a feature without a reason', 'feat: add card limits', 'says why'),
      (
        'only trailers under a fix',
        'fix: refuse the amount\n\nRefs: ABC-1',
        'says why',
      ),
      ('nothing in it', '# hint\n\n', 'empty'),
      (
        'a tool as co-author',
        'docs: explain it\n\nCo-Authored-By: Claude <x@example.com>',
        'do not credit',
      ),
    ]) {
      test('one with $name fails', () {
        expect(checkMessage(message), [contains(expected)]);
      });
    }
    test('a person as co-author, or a tool as the topic, is fine', () {
      expect(creditsTool('Co-Authored-By: Sam <sam@example.com>'), isFalse);
      expect(creditsTool('docs: explain the cursor position'), isFalse);
      expect(creditsTool('Generated with Codex'), isTrue);
    });

    test('checks the commits of this branch, not merges or older ones', () {
      final box = Sandbox();
      final base = box.commit('old and bad');
      box
        ..commit('docs: explain the setup')
        ..git(['checkout', '-q', '-b', 'side', base])
        ..commit('side is bad')
        ..git(['checkout', '-q', 'dev'])
        ..git(['merge', '-q', '--no-ff', '-m', 'Merge side', 'side']);
      final problems = checkCommits(box.repo(base: base));
      expect(problems.single, contains('"side is bad"'));
    });
  });

  group('names', () {
    late Sandbox box;
    late String base;
    setUp(() {
      box = Sandbox()..write('lib/oldPages/badName.dart', 'class A {}\n');
      base = box.commit();
    });
    List<String> names() => checkNames(box.repo(base: base));

    test('good names pass, and old ones stay as they are', () {
      box
        ..write('lib/oldPages/badName.dart', 'class A2 {}\n')
        ..write('lib/oldPages/login_page.dart', 'class LoginPage {}\n')
        ..write('lib/limits/login_bloc.dart', 'class CoreLoginBloc {}\n')
        ..write('lib/limits/pay_usecase.dart', 'class PayUseCase {}\n')
        ..write('lib/limits/helpers.dart', 'int add(int a) => a;\n')
        ..write('lib/limits/pin_sheet.dart', 'class _Pin {}\n');
      expect(names(), isEmpty);
    });
    for (final (name, path, source, expected) in [
      ('file', 'lib/cardLimits.dart', '', 'the file in snake_case'),
      ('folder', 'lib/newPages/a.dart', '', 'the folder in snake_case'),
      ('test file', 'test/A_test.dart', '', 'the file in snake_case'),
      (
        'page in another file',
        'lib/login.dart',
        'class LoginPage {}\n',
        'after its main type',
      ),
      (
        'file with another type',
        'lib/login_page.dart',
        'class Welcome {}\n',
        'after its main type',
      ),
    ]) {
      test('a new $name with a bad name fails', () {
        box.write(path, source);
        expect(names(), [contains(expected)]);
      });
    }
  });
}
