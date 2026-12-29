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

    test('tests of a package in a subfolder are tests', () {
      box
        ..write('packages/x/pubspec.yaml', 'name: x\n')
        ..write('packages/x/test/a_test.dart', lines(700))
        ..write('packages/x/integration_test/a_test.dart', lines(500));
      expect(size().problems, isEmpty);
      expect(size().codeLines, 1);
      expect(size().testLines, 1200);
      box.write('packages/x/lib/test/a.dart', lines(600));
      expect(size().problems.single, contains('601 changed lines outside'));
    });

    test('a folder called test without a package is not one', () {
      box.write('tool/test/a.dart', lines(601));
      expect(size().problems.single, contains('601 changed lines outside'));
    });

    test('removed lines of a changed file count', () {
      box
        ..write('lib/old.dart', lines(20))
        ..commit();
      expect(size().codeLines, 30);
    });

    test('a deleted file has no lines, and a moved one does not count', () {
      box
        ..delete('lib/gone.dart')
        ..git(['mv', 'lib/old.dart', 'lib/new.dart'])
        ..commit();
      expect(size().lines, {'lib/gone.dart': 0});
    });

    test('Dart files that git calls binary still count', () {
      box
        ..write('.gitattributes', '*.dart binary\n')
        ..write('lib/old.dart', '${lines(50)}y\n')
        ..write('lib/a.dart', lines(7))
        ..commit();
      expect(size().lines['lib/old.dart'], 1);
      expect(size().lines['lib/a.dart'], 7);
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

  test('paths that differ only by case collide', () {
    expect(caseCollisions(['lib/a.dart', 'lib/b.dart', 'LIB/A.dart']), [
      'LIB/A.dart and lib/a.dart differ only by letter case.',
    ]);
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
      (
        'a body that only looks like a trailer',
        'fix: refuse the amount\n\nCo-Authored-By: Sam <sam@example.com>',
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
      expect(creditsTool('fix: a crash made with a long cursor'), isFalse);
      for (final text in [
        'Generated with Codex',
        'Made with [Cursor](https://example.com)',
        'Built using Copilot',
        'Co-authored-by: google-labs-jules[bot] <x@example.com>',
      ]) {
        expect(creditsTool(text), isTrue, reason: text);
      }
    });
    test('a reason that starts with a word and a colon is a reason', () {
      expect(
        checkMessage('fix: refuse the amount\n\nReason: the server is late.'),
        isEmpty,
      );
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

    // The branch that is joined, and the base branch of the repository.
    for (final (branch, into) in [('main', 'dev'), ('dev', 'dev+next')]) {
      test('skips the commits of $branch, but not new ones or the join', () {
        final box = Sandbox();
        final server = Sandbox();
        final base = box.commit();
        box
          ..git(['remote', 'add', 'origin', server.root])
          ..git(['checkout', '-q', '--orphan', 'old'])
          ..commit('Old work.\n\nGenerated with Codex');
        final old = box.git(['rev-parse', 'HEAD']);
        box
          ..git(['checkout', '-q', 'dev'])
          ..commit('new and bad')
          ..git([
            'merge', '-q', '-s', 'ours', '--allow-unrelated-histories', //
            '-m', 'Join $branch\n\nGenerated with Codex', old,
          ]);
        List<String> problems() =>
            checkCommits(box.repo(base: base, into: into));
        final fresh = [contains('do not credit'), contains('"new and bad"')];

        // Without the branch on the server, every commit counts.
        expect(problems(), hasLength(greaterThan(2)));
        // A tag or a branch with that name is not the branch of the server.
        box
          ..git(['tag', 'origin/$branch'])
          ..git(['branch', 'origin/$branch']);
        expect(problems(), hasLength(greaterThan(2)));
        // Nor is the branch of another server.
        final other = Sandbox();
        box
          ..git(['remote', 'add', 'other', other.root])
          ..git(['push', '-q', 'other', '$old:refs/heads/$branch']);
        expect(problems(), hasLength(greaterThan(2)));
        box.git(['push', '-q', server.root, '$old:refs/heads/$branch']);
        expect(problems(), unorderedEquals(fresh));
      });

      group('a new commit is not hidden by a local $branch,', () {
        late Sandbox box;
        late Sandbox server;
        late String base;
        setUp(() {
          box = Sandbox();
          server = Sandbox();
          base = box.commit();
          box
            ..git(['remote', 'add', 'origin', server.root])
            ..git(['push', '-q', 'origin', 'HEAD:refs/heads/$branch'])
            ..git(['fetch', '-q', 'origin'])
            ..commit('new and bad')
            ..git(['update-ref', 'refs/remotes/origin/$branch', 'HEAD']);
        });
        void isFound() => expect(
          checkCommits(box.repo(base: base, into: into)),
          [contains('"new and bad"')],
        );

        test('with the server there', isFound);

        test('offline', () {
          box.git(['remote', 'set-url', 'origin', '${server.root}/gone']);
          isFound();
        });

        test('in a clone that follows one branch', () {
          final follows = '+refs/heads/$into:refs/remotes/origin/$into';
          box.git(['config', 'remote.origin.fetch', follows]);
          isFound();
        });

        test('with a tag "$branch" on the server', () {
          box.git(['push', '-q', 'origin', 'HEAD:refs/tags/$branch']);
          isFound();
        });

        test('without a $branch on the server', () {
          server.git(['update-ref', '-d', 'refs/heads/$branch']);
          isFound();
        });

        test('or by a tag with the full name of it', () {
          final name = 'refs/remotes/origin/$branch';
          server.git(['update-ref', '-d', 'refs/heads/$branch']);
          box
            ..git(['update-ref', 'refs/tags/$name', 'HEAD'])
            ..git(['update-ref', '-d', name]);
          isFound();
        });
      });

      test('with $branch as the base, its commits are not skipped', () {
        final box = Sandbox();
        final server = Sandbox();
        final base = box.commit();
        box
          ..commit('new and bad')
          ..git(['remote', 'add', 'origin', server.root])
          ..git(['push', '-q', 'origin', 'HEAD:refs/heads/$branch']);
        expect(checkCommits(box.repo(base: base, into: branch)), [
          contains('"new and bad"'),
        ]);
      });
    }

    test('nobody commits as a tool, and a merge does not credit one', () {
      for (final (author, bad) in [
        ('Copilot <x@example.com>', true),
        ('Sam <noreply@anthropic.com>', true),
        ('Claude Monet <claude@example.com>', false),
      ]) {
        final box = Sandbox();
        final base = box.commit();
        box.git([
          'commit', '-q', '--allow-empty', '--author', author, //
          '-m', 'docs: explain the setup',
        ]);
        expect(
          checkCommits(box.repo(base: base)),
          bad ? [contains('commit as yourself')] : isEmpty,
          reason: author,
        );
      }
      final box = Sandbox();
      final base = box.commit();
      box
        ..git(['checkout', '-q', '-b', 'side'])
        ..commit('docs: explain the setup')
        ..git(['checkout', '-q', 'dev'])
        ..git([
          'merge', '-q', '--no-ff', '-m', 'Merge\n\nGenerated with Codex', //
          'side',
        ]);
      expect(checkCommits(box.repo(base: base)), [contains('do not credit')]);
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
        ..write('lib/limits/pin_sheet.dart', 'class _Pin {}\n')
        // "State" is only the end of another word here.
        ..write('lib/limits/houses.dart', 'class RealEstate {}\n')
        ..write(
          'lib/limits/a.g.dart',
          '// dart format width=80\n// GENERATED CODE - DO NOT MODIFY BY HAND\n',
        )
        ..write('lib/limits/b.gen.dart', '/// GENERATED CODE - DO NOT MODIFY\n')
        ..write(
          'test/a_test.mocks.dart',
          '// Mocks generated by Mockito 5.4.4 from annotations\n',
        );
      expect(names(), isEmpty);
    });
    for (final (name, path, source, expected) in [
      ('file', 'lib/cardLimits.dart', '', 'the file in snake_case'),
      ('folder', 'lib/newPages/a.dart', '', 'the folder in snake_case'),
      ('test file', 'test/A_test.dart', '', 'the file in snake_case'),
      (
        'file that only looks generated',
        'lib/login.g.dart',
        'class Login {}\n',
        'only a generated file',
      ),
      (
        'file that says "generated" somewhere',
        'lib/login.g.dart',
        "const status = 'QR code generated';\n// Generated code\n",
        'only a generated file',
      ),
      (
        'tool that only looks generated',
        'tool/release.g.dart',
        'void main() {}\n',
        'only a generated file',
      ),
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
