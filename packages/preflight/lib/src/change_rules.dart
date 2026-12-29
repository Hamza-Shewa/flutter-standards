import 'dart:convert';

import 'repo.dart';

/// How much one pull request may change. RULES.md section 9 explains it.
const maxCodeLines = 600;
const maxCodeFiles = 20;
const maxTestLines = 1200;

final _notReviewed = RegExp(
  r'(\.(lock|png|jpe?g|webp|gif|svg|ttf|otf|pdf|riv)$)|'
  r'(^|/)(package-lock\.json|Podfile\.lock|gradlew(\.bat)?)$|'
  r'^(analysis_options\.yaml|\.standards-version|tool/standards/baseline\.json|'
  r'tool/(standards|preflight|pr)\.sh|\.github/pull_request_template\.md)$',
);

/// The size of a change, as a reviewer sees it.
class ChangeSize {
  ChangeSize(this.lines, this._tests);

  /// Reads `git diff --numstat -z -M`. Generated files, lock files, images,
  /// fonts and the locked files do not count. A deleted file counts as a file
  /// but not by its lines, and a moved file only if something changed in it.
  factory ChangeSize.of(Repo repo) {
    final lines = <String, int>{};
    void add(String path, int count) {
      if (!isGenerated(path) && !_notReviewed.hasMatch(path)) {
        lines[path] = count;
      }
    }

    final parts = repo
        .git(['diff', '--numstat', '-z', '-M', repo.mergeBase])
        .split('\u0000');
    for (var i = 0; i < parts.length; i++) {
      final fields = parts[i].split('\t');
      if (fields.length < 3) continue;
      // A renamed file has an empty path, then the old and the new path.
      final moved = fields[2].isEmpty;
      final path = moved ? parts[i += 2] : fields[2];
      final count = path.endsWith('.dart') && fields[0] == '-'
          ? repo.changedLines[path]?.length ?? 0
          : (int.tryParse(fields[0]) ?? 0) + (int.tryParse(fields[1]) ?? 0);
      if (moved && count == 0) continue;
      add(path, repo.file(path).existsSync() ? count : 0);
    }
    for (final MapEntry(key: path, value: old) in repo.changed.entries) {
      if (old != null || lines.containsKey(path)) continue;
      if (repo.tryGit(['ls-files', '--error-unmatch', path]) != null) continue;
      add(path, const LineSplitter().convert(repo.read(path) ?? '').length);
    }
    return ChangeSize(lines, {
      for (final path in lines.keys)
        if (_isTest(repo.inPackage(path))) path,
    });
  }

  /// Added and removed lines of each file that counts.
  final Map<String, int> lines;
  final Set<String> _tests;

  static bool _isTest(String path) =>
      path.startsWith('test/') || path.startsWith('integration_test/');

  int _sum(bool Function(String) where) => lines.entries
      .where((e) => where(e.key))
      .fold(0, (sum, e) => sum + e.value);

  int get codeLines => _sum((p) => !_tests.contains(p));
  int get testLines => _sum(_tests.contains);
  int get codeFiles => lines.length - _tests.length;

  List<String> get problems => [
    if (codeLines > maxCodeLines)
      '$codeLines changed lines outside test/; at most $maxCodeLines.',
    if (codeFiles > maxCodeFiles)
      '$codeFiles changed files outside test/; at most $maxCodeFiles.',
    if (testLines > maxTestLines)
      '$testLines changed lines of tests; at most $maxTestLines.',
  ];

  /// Lines per area, the largest first: `lib/pages/login`, `test/unit`.
  Map<String, ({int files, int lines})> get areas {
    final result = <String, ({int files, int lines})>{};
    lines.forEach((path, count) {
      final folders = path.split('/')..removeLast();
      final area = folders.isEmpty ? '(root)' : folders.take(3).join('/');
      final old = result[area] ?? (files: 0, lines: 0);
      result[area] = (files: old.files + 1, lines: old.lines + count);
    });
    return Map.fromEntries(
      result.entries.toList()
        ..sort((a, b) => b.value.lines.compareTo(a.value.lines)),
    );
  }

  @override
  String toString() =>
      '$codeLines lines in $codeFiles files, and $testLines lines of tests';
}

const branchTypes = [
  'feature', 'fix', 'hotfix', 'refactor', 'perf', //
  'test', 'docs', 'build', 'ci', 'chore', 'release',
];
const commitTypes = [
  'feat', 'fix', 'refactor', 'perf', 'test', //
  'docs', 'build', 'ci', 'chore', 'revert',
];
const _explained = {'feat', 'fix', 'refactor', 'perf', 'revert'};

final _branch = RegExp(
  '^(${branchTypes.join('|')})/([a-z0-9]+([.-][a-z0-9]+)*)\$',
);

String? checkBranch(String branch) =>
    _branch.hasMatch(branch) && branch.length <= 60
    ? null
    : 'Branch "$branch": use <type>/<short-name> in lower case with hyphens, '
          'at most 60 characters. Types: ${branchTypes.join(', ')}.';

final _subject = RegExp(
  '^(${commitTypes.join('|')})(\\([a-z0-9][a-z0-9_-]*\\))?!?: (\\S.*)\$',
);
final _trailer = RegExp(
  r'^([A-Z][a-z]+(-[A-Za-z]+)+|Refs?|Closes|Fixes|Resolves|Issue|Ticket): ',
);

/// Problems with the first line of a commit message, or a pull request title.
List<String> checkSubject(String subject) {
  final match = _subject.firstMatch(subject);
  return [
    if (match == null)
      'use "<type>(<scope>): <what changes>". The scope may be left out. '
          'Types: ${commitTypes.join(', ')}.'
    else if (match[3]!.trim().split(RegExp(r'\s+')).length < 2)
      'say what changes, in more than one word.',
    if (subject.length > 72) 'keep the first line within 72 characters.',
    if (subject.endsWith('.')) 'no full stop at the end of the first line.',
  ];
}

final _toolCredit = RegExp(
  '(co-?authored-by:[^\\n]*\\b|'
  '\\b(generated|written|made|created|built|coded|assisted)[- ](with|by|using)'
  '\\W+(the )?)($_tools)\\b|\\bclaude-session:',
  caseSensitive: false,
);
const _tools =
    'claude|anthropic|copilot|cursor|codex|openai|chatgpt|gemini|'
    'devin|aider|windsurf|google-labs-jules';

/// The name and address that a tool commits with. "Claude" alone can be a
/// person, so that one is known by its address.
final _toolIdentity = RegExp(
  r'^(claude code|copilot|cursor( agent)?|cursoragent|codex|chatgpt|gemini|'
  r'devin( ai)?|devin-ai-integration|aider|windsurf|google-labs-jules)'
  r'(\[bot\])? <|@(anthropic|cursor|openai)\.com>',
  caseSensitive: false,
);

/// People answer for a change, so no AI tool is named as its author or helper.
bool creditsTool(String text) => _toolCredit.hasMatch(text);

const _noCredit = 'do not credit a tool as author or helper.';

/// Paths that are one file on a disk that ignores case, such as on macOS.
List<String> caseCollisions(Iterable<String> paths) {
  final seen = <String, String>{};
  return [
    for (final path in paths)
      if (seen.putIfAbsent(path.toLowerCase(), () => path) case final first
          when first != path)
        '$path and $first differ only by letter case.',
  ];
}

/// Problems with a whole commit message. Lines with `#` are git's own hints.
List<String> checkMessage(String message) {
  final lines = const LineSplitter()
      .convert(message)
      .where((l) => !l.startsWith('#'))
      .toList();
  while (lines.isNotEmpty && lines.last.trim().isEmpty) {
    lines.removeLast();
  }
  if (lines.isEmpty) return ['the message is empty.'];
  final body = lines.skip(1).where((l) => l.trim().isNotEmpty);
  final type = _subject.firstMatch(lines.first)?[1];
  return [
    ...checkSubject(lines.first),
    if (lines.length > 1 && lines[1].trim().isNotEmpty)
      'leave the second line empty.',
    if (_explained.contains(type) && body.every(_trailer.hasMatch))
      'a "$type" commit needs a body that says why.',
    if (creditsTool(message)) _noCredit,
  ];
}

/// Every new commit of this branch that breaks the rules. A merge has no message
/// of its own, so it only must not name a tool.
List<String> checkCommits(Repo repo) {
  final log = repo.git([
    'log', '-z', '--format=%h %p%n%an <%ae>%n%cn <%ce>%n%B', //
    ...repo.newCommits,
  ]);
  return [
    for (final entry in log.split('\u0000'))
      if (entry.trim().isNotEmpty)
        if (entry.split('\n') case [
          final commits,
          final author,
          final committer,
          final subject,
          ...final body,
        ])
          for (final problem in [
            if (commits.split(' ').length > 2)
              ...creditsTool([subject, ...body].join('\n')) ? [_noCredit] : []
            else
              ...checkMessage([subject, ...body].join('\n')),
            if ([author, committer].any(_toolIdentity.hasMatch))
              'commit as yourself, not as a tool.',
          ])
            '${commits.split(' ').first} "$subject": $problem',
  ];
}

const _roles =
    'page|screen|dialog|sheet|bloc|cubit|state|event|service|repository|'
    'use_?case|model';
final _roleFile = RegExp('(^|_)($_roles)\$');
final _roleType = RegExp(
  '[a-z0-9](Page|Screen|Dialog|Sheet|Bloc|Cubit|State|Event|Service|'
  r'Repository|Use[Cc]ase|Model)$',
);
final _type = RegExp(
  r'^(?:(?:abstract|base|final|interface|sealed|mixin) )*'
  r'(?:class|enum|mixin|extension type(?: const)?) ([A-Z]\w*)',
  multiLine: true,
);
// What the generators write above the code.
final _generatedHeader = RegExp(
  r'^(\s*//.*\n)*?\s*//.*'
  r'(generated code|code generated|generated file|automatically generated|'
  r'mocks generated by)',
  caseSensitive: false,
);
final _snake = RegExp(r'^[a-z][a-z0-9]*(_[a-z0-9]+)*$');

/// Naming problems in files and folders that this change adds.
List<String> checkNames(Repo repo) {
  final problems = <String>{};
  for (final MapEntry(key: path, value: old) in repo.changed.entries) {
    if (isGenerated(path) &&
        !_generatedHeader.hasMatch(repo.read(path) ?? '')) {
      problems.add('$path: only a generated file may have such a name.');
    }
    if (!path.startsWith('lib/') && !path.startsWith('test/')) continue;
    if (!path.endsWith('.dart') || isGenerated(path) || old == path) continue;
    final folders = path.split('/');
    final name = folders.removeLast().replaceFirst(RegExp(r'\.dart$'), '');
    if (!_snake.hasMatch(name)) {
      problems.add('$path: name the file in snake_case.');
    }
    for (var i = 1; i < folders.length; i++) {
      final folder = folders.take(i + 1).join('/');
      // Folders that exist already keep their name.
      if (!_snake.hasMatch(folders[i]) && !_existedAtBase(repo, folder)) {
        problems.add('$folder/: name the folder in snake_case.');
      }
    }
    if (!path.startsWith('lib/')) continue;

    final types = [
      for (final m in _type.allMatches(repo.read(path) ?? '')) m[1]!,
    ];
    final plain = name.replaceAll('_', '');
    // A shared prefix on the type is fine: CoreLoginBloc in login_bloc.dart.
    if (types.isNotEmpty &&
        !types.any((t) => t.toLowerCase().endsWith(plain)) &&
        (_roleFile.hasMatch(name) || types.any(_roleType.hasMatch))) {
      problems.add(
        '$path: name the file after its main type, for example '
        'LoginPage in login_page.dart.',
      );
    }
  }
  return problems.toList();
}

bool _existedAtBase(Repo repo, String folder) =>
    repo.tryGit(['cat-file', '-e', '${repo.mergeBase}:$folder']) != null;
