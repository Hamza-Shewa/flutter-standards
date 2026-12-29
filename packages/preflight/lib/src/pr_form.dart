import 'dart:convert';
import 'dart:io';

import 'analysis.dart';
import 'baseline.dart';
import 'change_rules.dart';
import 'preflight.dart';
import 'push_guard.dart';
import 'repo.dart';
import 'standard.dart';
import 'test_run.dart';

/// Each branch has its own draft, so that no text is used twice.
String draftPath(String branch) =>
    'build/standards/pull_request_${branch.replaceAll('/', '_')}.md';
const _failedBanner = '> **Preflight failed. Do not merge.**';

/// The sections of a pull request form: heading to text, without comments.
Map<String, String> parseSections(String body) {
  final text = body
      .replaceAll('\r\n', '\n')
      .replaceAll(RegExp('<!--.*?-->', dotAll: true), '');
  final result = <String, String>{};
  final headings = RegExp(r'^## (.+)$', multiLine: true).allMatches(text);
  for (final (i, m) in headings.indexed) {
    final end = headings.elementAtOrNull(i + 1)?.start ?? text.length;
    result[m[1]!.trim()] = text.substring(m.end, end).trim();
  }
  return result;
}

final _notApplicable = RegExp(
  r'^not applicable\b[\s,.:;-]*(because\b)?',
  caseSensitive: false,
);
final _ticked = RegExp(r'^\s*- \[[xX]\] ', multiLine: true);
final _image = RegExp(r'!\[[^\]]*\]\([^)]+\)|<img\s');

/// Everything that is wrong with a form. [commit] is the head of the pull
/// request; [screens] are the changed screens, when they are known.
List<String> checkForm(
  String body, {
  required String template,
  required String commit,
  required String base,
  List<String> screens = const [],
}) {
  final sections = parseSections(body);
  final seen = <String, String>{};
  final problems = <String>[
    if (creditsTool(body)) 'Do not credit a tool as author or helper.',
  ];
  for (final name in parseSections(template).keys) {
    final text = sections[name];
    if (text == null) {
      problems.add('$name: the section is missing.');
      continue;
    }
    if (text.isEmpty || text.contains('_Write here')) {
      problems.add('$name: not filled in.');
      continue;
    }
    if (name == 'Type') {
      if (_ticked.allMatches(text).length != 1) {
        problems.add('Type: tick exactly one.');
      }
      continue;
    }
    if (name == 'Preflight') {
      problems.addAll(_checkReport(text, commit, base));
      continue;
    }
    final reason = _notApplicable.firstMatch(text);
    // One reason can hold for more than one section.
    if (reason == null) {
      final first = seen.putIfAbsent(text.toLowerCase(), () => name);
      if (first != name) problems.add('$name: says the same as "$first".');
    }
    final words = (reason == null ? text : text.substring(reason.end))
        .split(RegExp(r'\s+'))
        .where((w) => RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(w))
        .length;
    if (words < 3) {
      problems.add(
        reason == null
            ? '$name: says too little.'
            : '$name: say why it does not apply.',
      );
    }
    if (name == 'Screens' && screens.isNotEmpty && !_image.hasMatch(text)) {
      problems.add('Screens: add images of ${screens.join(', ')}.');
    }
  }
  return problems;
}

List<String> _checkReport(String report, String commit, String base) => [
  if (!report.contains('# Preflight: PASSED')) 'Preflight: it did not pass.',
  if (!report.contains('Commit: `$commit`'))
    'Preflight: the report is not for commit ${commit.substring(0, 8)}.',
  if (!report.contains('Compared with: `origin/$base`'))
    'Preflight: it did not compare with $base.',
  if (report.contains('uncommitted changes'))
    'Preflight: it ran with uncommitted changes.',
  if (report.contains('Incomplete run')) 'Preflight: the run was incomplete.',
];

class PullRequest {
  PullRequest(this.repo, this.standard);

  final Repo repo;
  final Standard standard;

  late final _commit = repo.git(['rev-parse', 'HEAD']).trim();
  late final _template = standard.lockedFiles[templatePath]!;
  static const templatePath = '.github/pull_request_template.md';

  Map<String, dynamic> _facts() {
    final text = repo.read(factsPath);
    final facts = text == null
        ? null
        : jsonDecode(text) as Map<String, dynamic>;
    if (facts?['commit'] != _commit) {
      throw StandardsError(
        'There is no preflight report for ${_commit.substring(0, 8)}. '
        'Commit everything and run tool/preflight.sh.',
      );
    }
    return facts!;
  }

  /// Writes the draft, or refreshes the parts that the tool fills in.
  void _writeDraft(Map<String, dynamic> facts, String repository) {
    final draft = repo.file(draftPath(currentBranch(repo)))
      ..parent.createSync(recursive: true);
    var body = draft.existsSync() ? draft.readAsStringSync() : _template;
    // One report heading, not two, and nothing that could end the section.
    body = replaceSection(body, 'Preflight', repo.read(reportPath)!.trim());
    final sections = parseSections(body);
    void suggest(String name, String text) {
      if (sections[name]?.startsWith('_Write here') ?? false) {
        body = replaceSection(body, name, text);
      }
    }

    final areas = facts['areas'] as Map<String, dynamic>? ?? {};
    suggest(
      'For the reviewer',
      [
        'Size: ${facts['size']}.',
        '',
        '- Start here: _Write here: the file or commit to read first._',
        '- Look closely at: _Write here: what is risky or unusual, and why._',
        '- Mechanical, skim it: _Write here: moves, renames, or "nothing"._',
        '',
        '| Area | Change | What happened there |',
        '|---|---|---|',
        for (final MapEntry(key: area, value: size) in areas.entries)
          '| `$area` | $size | _Write here_ |',
      ].join('\n'),
    );
    final changedTests = [
      for (final path in repo.changed.keys)
        if (repo.inPackage(path).startsWith('test/') &&
            path.endsWith('_test.dart'))
          path,
    ];
    if (changedTests.isNotEmpty) {
      suggest(
        'Tests',
        [
          for (final path in changedTests)
            '- `$path`${hasRegressionTag(repo.read(path)!) ? ' (regression)' : ''}: _Write here: what it proves._',
        ].join('\n'),
      );
    }
    final screens = (facts['screens'] as List? ?? []).cast<String>();
    final goldens = (facts['goldens'] as List? ?? []).cast<String>();
    if (goldens.isNotEmpty) {
      String image(String ref, String path) =>
          '![](https://github.com/$repository/blob/$ref/${Uri.encodeFull(path)}?raw=true)';
      suggest(
        'Screens',
        [
          '| Golden | Before | After |',
          '|---|---|---|',
          for (final path in goldens)
            '| ${path.split('/').skip(path.split('/').length - 2).join('/')} '
                '| ${repo.changed[path] == null ? 'new' : image(repo.mergeBase, repo.changed[path]!)} '
                '| ${image(_commit, path)} |',
        ].join('\n'),
      );
    } else if (screens.isEmpty) {
      suggest('Screens', 'Not applicable, because no screen changed.');
    }
    final ids = _changedIds();
    if (ids.isNotEmpty) suggest('Semantic IDs', ids.join('\n'));
    final ignores = (facts['ignores'] as List? ?? []).cast<String>();
    suggest(
      'Verification',
      [
        '- analyze: ${facts['analysis'] ?? 'not run'}',
        '- tests: ${facts['tests'] ?? 'not run'}',
        '- coverage: ${facts['coverage'] ?? 'not run'}',
        for (final ignore in ignores) '- new lint exception: `$ignore`',
        '- mutation check: _Write here: which line you broke, and which test failed._',
        '- not run: _Write here: what was not checked, and why._',
      ].join('\n'),
    );
    draft.writeAsStringSync(refreshFacts(body, facts, _commit));
  }

  static final _id = RegExp(
    r"(?:semanticsIdentifier|semanticId|identifier):\s*'([^']+)'",
  );

  List<String> _changedIds() {
    final before = <String>{};
    final after = <String>{};
    repo.changed.forEach((path, old) {
      if (!path.startsWith('lib/') || !path.endsWith('.dart')) return;
      Iterable<String> ids(String? text) =>
          _id.allMatches(text ?? '').map((m) => m[1]!);
      after.addAll(ids(repo.read(path)));
      if (old != null) before.addAll(ids(repo.atBase(old)));
    });
    return [
      for (final id in after.difference(before)) '- added `$id`',
      for (final id in before.difference(after)) '- removed `$id`',
    ];
  }

  Future<String> _gh(List<String> args) async {
    final result = await Process.run('gh', args, workingDirectory: repo.root);
    if (result.exitCode != 0) {
      throw StandardsError(
        'gh ${args.take(2).join(' ')} failed: ${(result.stderr as String).trim()}',
      );
    }
    return (result.stdout as String).trim();
  }

  /// The only branch that goes into `main`. Not the `base` of standards.yaml,
  /// because the pull request brings that file itself.
  static const _promoted = 'dev';

  /// Whether `main` takes `dev`, and no other pull request. A branch that says
  /// `base: main` has to agree with the `dev` of the server, if there is one.
  late final bool _mainTakesDev = () {
    if (repo.config!.base != 'main') return true;
    const branch = 'refs/heads/$_promoted';
    if (repo.git(['ls-remote', 'origin', branch]).isEmpty) return false;
    repo.git(Repo.fetchOf(_promoted));
    final settings = repo.tryGit([
      'show', '${Repo.serverRef(_promoted)}:standards.yaml', //
    ]);
    return settings != null && Config.parse(settings).base != 'main';
  }();

  /// `main` takes the files of `dev` and nothing else, because those were
  /// reviewed on their way into `dev`.
  List<String> _refusedByMain(String commit) {
    final short = commit.substring(0, 8);
    final dev = Repo.serverRef(_promoted);
    final main = Repo.serverRef('main');
    repo
      ..git(Repo.fetchOf(_promoted))
      ..git(Repo.fetchOf('main'));
    String files(String commit) =>
        repo.git(['rev-parse', '--verify', '$commit^{tree}']);
    return [
      if (files(commit) != files(dev))
        'Only the exact files of origin/$_promoted can go into main, and $short '
            'has others. Look at: git diff origin/$_promoted $short',
      // Without the join, a merge keeps the files that only main has.
      if (repo.tryGit(['merge-base', '--is-ancestor', main, commit]) == null)
        '$short does not contain origin/main. Join it first: '
            'git merge -s ours origin/main',
    ];
  }

  /// Checks the form of a pull request that exists already.
  Future<void> check(String number) async {
    final pr =
        jsonDecode(
              await _gh([
                'pr',
                'view',
                number,
                '--json',
                'title,body,headRefOid,baseRefName',
              ]),
            )
            as Map<String, dynamic>;
    final commit = pr['headRefOid'] as String;
    final target = pr['baseRefName'] as String;
    final promotes = target == 'main' && _mainTakesDev;
    if (promotes) repo.git(['fetch', '--quiet', 'origin', commit]);
    final problems = [
      if (promotes) ..._refusedByMain(commit),
      for (final p in checkSubject(pr['title'] as String)) 'Title: $p',
      ...checkForm(
        pr['body'] as String,
        template: _template,
        commit: commit,
        base: promotes ? _promoted : target,
      ),
    ];
    if (problems.isNotEmpty) throw StandardsError(problems.join('\n'));
    stdout.writeln('The form is complete.');
  }

  /// Opens the pull request, or updates the one that this branch has. With
  /// [promote] it brings `dev` into `main`.
  Future<void> submit({
    String? title,
    bool allowFailing = false,
    bool promote = false,
  }) async {
    final branch = currentBranch(repo);
    if (branch == repo.config!.base) {
      throw StandardsError(
        'This is the base branch. Move the commits to a branch of their own.',
      );
    }
    if (promote && !_mainTakesDev) {
      throw StandardsError('main is the base branch: leave out --promote.');
    }
    if (promote || repo.config!.base == 'main' && _mainTakesDev) {
      final problems = _refusedByMain(_commit);
      if (problems.isNotEmpty) throw StandardsError(problems.join('\n'));
    }
    final facts = _facts();
    final passed = facts['passed'] == true;
    if (!passed && !allowFailing) {
      throw StandardsError(
        'Preflight did not pass for this commit. Fix what fails first. '
        '(--allow-failing opens a pull request that nobody may merge.)',
      );
    }
    if (!addsNoSecret(repo.read(reportPath) ?? '')) {
      throw StandardsError(
        'This branch adds a secret or changes a file with one, or the scan did '
        'not see the files of the commit. Fix that first: --allow-failing does '
        'not cover it.',
      );
    }
    final subject = title ?? repo.git(['log', '-1', '--format=%s']).trim();
    final titleProblems = checkSubject(subject);
    if (titleProblems.isNotEmpty) {
      throw StandardsError(
        'Title "$subject": ${titleProblems.join(' ')}\n'
        'Give another one with --title "...".',
      );
    }
    final repository = await _gh([
      'repo', 'view', '--json', 'nameWithOwner', '--jq', '.nameWithOwner', //
    ]);
    _writeDraft(facts, repository);
    final body = repo.read(draftPath(branch))!;
    final problems = [
      for (final p in checkForm(
        body,
        template: _template,
        commit: _commit,
        base: promote ? _promoted : repo.config!.base,
        screens: (facts['screens'] as List? ?? []).cast<String>(),
      ))
        if (passed || p != 'Preflight: it did not pass.') p,
    ];
    if (problems.isNotEmpty) {
      throw StandardsError(
        '${problems.join('\n')}\n\nFill in ${draftPath(branch)}, then run tool/pr.sh again.',
      );
    }

    bool isPushed() =>
        repo
            .tryGit(['ls-remote', 'origin', 'refs/heads/$branch'])
            ?.startsWith(_commit) ??
        false;
    // The push hook refuses a failed preflight, except from here.
    if (!passed && !isPushed()) {
      final push = Process.runSync(
        'git',
        ['push', '-u', 'origin', branch],
        workingDirectory: repo.root,
        environment: {allowFailingVariable: '1'},
      );
      if (push.exitCode != 0) throw StandardsError('${push.stderr}'.trim());
    }
    if (!isPushed()) {
      throw StandardsError(
        'Push this commit first: git push -u origin $branch',
      );
    }
    final file = repo.file('build/standards/pull_request_body.md')
      ..writeAsStringSync(passed ? body : '$_failedBanner\n\n$body');
    final [open, ...target] = (await _gh([
      'pr', 'list', '--head', branch, '--state', 'open', //
      if (promote) ...['--base', 'main'],
      '--json', 'number,baseRefName',
      '--jq', r'.[0] // empty | "\(.number) \(.baseRefName)"',
    ])).split(' ');
    if (open.isNotEmpty) {
      if (!promote && repo.config!.base != 'main' && target.single == 'main') {
        throw StandardsError(
          'Pull request $open goes into main. Update it with --promote.',
        );
      }
      await _gh([
        'pr', 'edit', open, '--body-file', file.path, //
        if (title != null) ...['--title', title],
      ]);
      stdout.writeln(
        await _gh(['pr', 'view', open, '--json', 'url', '--jq', '.url']),
      );
      return;
    }
    stdout.writeln(
      await _gh([
        'pr', 'create', '--head', branch, //
        '--base', promote ? 'main' : repo.config!.base,
        '--title', subject,
        '--body-file', file.path,
      ]),
    );
  }
}

/// Brings the numbers and links in a draft up to date with this run. What a
/// person wrote stays.
String refreshFacts(String body, Map<String, dynamic> facts, String commit) {
  void line(String start, Object? value) => body = body.replaceAllMapped(
    RegExp('^${RegExp.escape(start)}.*\$', multiLine: true),
    (_) => '$start$value',
  );
  line('Size: ', '${facts['size']}.');
  line('- analyze: ', facts['analysis'] ?? 'not run');
  line('- tests: ', facts['tests'] ?? 'not run');
  line('- coverage: ', facts['coverage'] ?? 'not run');
  (facts['areas'] as Map<String, dynamic>? ?? {}).forEach((area, size) {
    final start = '| `$area` | ';
    final row = RegExp('^${RegExp.escape(start)}[^|]*\\|', multiLine: true);
    body = row.hasMatch(body)
        ? body.replaceFirst(row, '$start$size |')
        : body.replaceFirstMapped(
            RegExp(r'^\| Area \|.*\n\|[-|]*\n', multiLine: true),
            (header) => '${header[0]}$start$size | _Write here_ |\n',
          );
  });
  // The last picture of a row shows this commit.
  return body.replaceAllMapped(
    RegExp(r'/blob/[0-9a-f]{40}(/[^)|]*\) \|)$', multiLine: true),
    (link) => '/blob/$commit${link[1]}',
  );
}

String replaceSection(String body, String name, String text) {
  final heading = RegExp('^## ${RegExp.escape(name)}\$', multiLine: true);
  final start = heading.firstMatch(body);
  if (start == null) return '${body.trimRight()}\n\n## $name\n\n$text\n';
  final next = RegExp(
    r'^## ',
    multiLine: true,
  ).allMatches(body, start.end).firstOrNull;
  final rest = next == null ? '' : '\n${body.substring(next.start)}';
  return '${body.substring(0, start.end)}\n\n$text\n$rest';
}

/// Records what is wrong today, so that only new problems fail. An existing
/// baseline can only shrink, except in the change that moves to a new version.
Future<Baseline> recordBaseline(Repo repo, Preflight preflight) async {
  final existing = repo.read(baselinePath);
  void write(Baseline baseline) => repo.file(baselinePath)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(baseline.encode());
  try {
    await preflight.installPackages();
  } on StandardsError catch (e) {
    // Analysis without the packages finds other issues than with them.
    if (existing == null) write(Baseline.notRecorded());
    throw StandardsError(
      '$e\n\nThe packages do not install, so the old issues were not recorded. '
      'Fix that first, then run this again.',
    );
  }
  final issues = await preflight.analyze();
  final errors = issues.where((i) => i.isError).length;
  if (errors > 0) {
    stdout.writeln('$errors analyzer errors: preflight will fail.');
  }
  double? coverage;
  try {
    coverage = await preflight.runTests();
  } on StandardsError catch (e) {
    stdout.writeln('Coverage was not recorded. $e');
  }
  final counts = countIssues(issues);
  final baseline = existing == null || mayRecordAgain(repo)
      ? Baseline(issues: counts, coverage: coverage)
      : Baseline.parse(
          existing,
        ).renamed(repo.changed).shrunkTo(counts, coverage);
  write(baseline);
  return baseline;
}
