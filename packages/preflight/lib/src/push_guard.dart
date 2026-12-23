import 'dart:convert';
import 'dart:io';

import 'preflight.dart';
import 'repo.dart';

const _marker = '# flutter-standards';

/// Installs the hooks of this clone. A hook that somebody else wrote stays.
List<String> installHooks(Repo repo) {
  final hooks = {'pre-push': 'check-push', 'commit-msg': r'check-message "$1"'};
  final problems = <String>[];
  final installed = <String>[];
  for (final MapEntry(key: name, value: command) in hooks.entries) {
    final path = repo.git(['rev-parse', '--git-path', 'hooks/$name']).trim();
    final hook = File(path.startsWith('/') ? path : '${repo.root}/$path');
    if (hook.existsSync() && !hook.readAsStringSync().contains(_marker)) {
      problems.add(
        '${hook.path} exists already. Add this line to it:\n'
        '  tool/standards.sh $command || exit 1',
      );
      continue;
    }
    hook
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        '#!/usr/bin/env bash\n$_marker\n'
        '[ -x tool/standards.sh ] || exit 0\n'
        'exec tool/standards.sh $command\n',
      );
    Process.runSync('chmod', ['+x', hook.path]);
    installed.add(hook.path);
  }
  if (problems.isNotEmpty) throw StandardsError(problems.join('\n'));
  return installed;
}

/// Reads what git sends to a pre-push hook and names the commits that have no
/// passing preflight report.
List<String> checkPush(Repo repo, String input) {
  final report = repo.read(reportPath) ?? '';
  return [
    for (final line in const LineSplitter().convert(input))
      if (line.split(' ') case [_, final sha, final ref, _]
          when ref.startsWith('refs/heads/') &&
              !RegExp(r'^0+$').hasMatch(sha) &&
              repo
                  .git(['rev-list', '-1', sha, '--not', '--remotes'])
                  .trim()
                  .isNotEmpty &&
              !provesCommit(report, sha))
        '${sha.substring(0, 8)}: no passing preflight. Commit everything, run '
            'tool/preflight.sh, then push again.',
  ];
}

bool provesCommit(String report, String sha) =>
    report.startsWith('# Preflight: PASSED\n') &&
    report.contains('Commit: `$sha`') &&
    !report.contains('uncommitted changes') &&
    !report.contains('Incomplete run');
