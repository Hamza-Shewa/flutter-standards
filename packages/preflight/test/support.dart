import 'dart:io';

import 'package:flutter_standards_preflight/src/repo.dart';
import 'package:flutter_standards_preflight/src/standard.dart';
import 'package:test/test.dart';

/// A throwaway git repository.
class Sandbox {
  Sandbox() {
    final dir = Directory.systemTemp.createTempSync('standards_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    root = dir.resolveSymbolicLinksSync();
    git(['init', '-q', '-b', 'dev']);
    git(['config', 'maintenance.auto', 'false']);
    git(['config', 'gc.auto', '0']);
    // Some tests push to a sandbox, as the server.
    git(['config', 'receive.denyCurrentBranch', 'ignore']);
  }

  late final String root;

  String git(List<String> args) {
    final result = Process.runSync(
      'git',
      args,
      workingDirectory: root,
      environment: {
        'GIT_CONFIG_GLOBAL': '/dev/null',
        'GIT_CONFIG_SYSTEM': '/dev/null',
        'GIT_AUTHOR_NAME': 'Test',
        'GIT_AUTHOR_EMAIL': 'test@example.com',
        'GIT_COMMITTER_NAME': 'Test',
        'GIT_COMMITTER_EMAIL': 'test@example.com',
      },
    );
    if (result.exitCode != 0) fail('git ${args.first}: ${result.stderr}');
    return (result.stdout as String).trim();
  }

  void write(String path, String text) => File('$root/$path')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  void delete(String path) => File('$root/$path').deleteSync();

  String commit([String message = 'change']) {
    git(['add', '-A']);
    git(['commit', '-q', '--allow-empty', '-m', message]);
    return git(['rev-parse', 'HEAD']);
  }

  /// The repository compared with the commit [base]. Its `standards.yaml` says
  /// that everyone merges into [into].
  Repo repo({
    String kind = 'app',
    String base = 'dev',
    String into = 'dev',
    String? languages,
  }) => Repo(
    root,
    config: Config(kind: kind, base: into, languages: languages),
    baseRef: base,
  );
}

/// A released copy of this package's own templates.
Standard releasedStandard(Sandbox sandbox, {String tag = 'v1.0.0'}) {
  final templates = Directory('../../templates');
  for (final file in templates.listSync().whereType<File>()) {
    sandbox.write(
      'templates/${file.uri.pathSegments.last}',
      file.readAsStringSync(),
    );
  }
  sandbox
    ..commit('release $tag')
    ..git(['tag', tag]);
  return Standard(sandbox.root);
}
