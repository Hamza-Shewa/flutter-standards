import 'dart:convert';
import 'dart:io';

import 'preflight.dart';
import 'repo.dart';

/// Set by `tool/pr.sh --allow-failing` for its own push.
const allowFailingVariable = 'STANDARDS_ALLOW_FAILING';
const _marker = '# flutter-standards';

// Git gives the list of commits to a push hook once, so it has to be kept.
const _pushAdvice = r'''
  pushed=$(cat)
  printf '%s\n' "$pushed" | tool/standards.sh check-push || exit 1
  # Give "$pushed" to the other commands of the hook in the same way.''';
const _messageAdvice = r'  tool/standards.sh check-message "$1" || exit 1';
const _advice = 'pre-push:$_pushAdvice\ncommit-msg:\n$_messageAdvice';

/// Installs the hooks of this clone. A hook that somebody else wrote stays.
List<String> installHooks(Repo repo) {
  final hooks = {'pre-push': 'check-push', 'commit-msg': r'check-message "$1"'};
  final shared = repo.tryGit(['config', 'core.hooksPath'])?.trim();
  if (shared != null) {
    throw StandardsError(
      'The hooks of this clone are in the shared folder $shared, so nothing '
      'was installed. Add these lines there:\n$_advice',
    );
  }
  final problems = <String>[];
  final installed = <String>[];
  for (final MapEntry(key: name, value: command) in hooks.entries) {
    final path = repo.git(['rev-parse', '--git-path', 'hooks/$name']).trim();
    final hook = File(path.startsWith('/') ? path : '${repo.root}/$path');
    if (hook.existsSync() && !hook.readAsStringSync().contains(_marker)) {
      problems.add(
        '${hook.path} exists already. Add these lines to it:\n'
        '${name == 'pre-push' ? _pushAdvice : _messageAdvice}',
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
/// passing preflight report. With [allowFailing], an honest report of a failure
/// is enough, except on the base branch or when the branch may add a secret:
/// `tool/pr.sh --allow-failing` uses it.
List<String> checkPush(Repo repo, String input, {bool allowFailing = false}) {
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
              !provesCommit(report, sha) &&
              !(allowFailing &&
                  ref != 'refs/heads/${repo.config!.base}' &&
                  _isAbout(report, sha) &&
                  addsNoSecret(report)))
        '${sha.substring(0, 8)}: no passing preflight. Commit everything, run '
            'tool/preflight.sh, then push again.',
  ];
}

bool provesCommit(String report, String sha) =>
    report.startsWith('# Preflight: PASSED\n') && _isAbout(report, sha);

/// A secret stays in the history of the server, whatever happens to the branch.
bool addsNoSecret(String report) =>
    report.contains('\n| Files match the commit | PASS |') &&
    (report.contains('\n| Secret scan | PASS |') ||
        report.contains('\n$onlyOldSecrets\n'));

bool _isAbout(String report, String sha) =>
    report.contains('Commit: `$sha`') &&
    !report.contains('uncommitted changes') &&
    !report.contains('Incomplete run');
