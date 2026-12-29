import 'dart:convert';
import 'dart:io';

import 'change_rules.dart';

/// A failure to show to the user without a stack trace.
class StandardsError implements Exception {
  StandardsError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// What a repository says about itself in `standards.yaml`.
class Config {
  Config({
    required this.kind,
    required this.base,
    this.languages,
    this.skills = const [],
  });

  /// Reads flat `key: value` lines, so no YAML package is needed.
  factory Config.parse(String text) {
    final values = <String, String>{};
    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.split('#').first.trim();
      if (line.isEmpty) continue;
      final at = line.indexOf(':');
      if (at < 0) throw StandardsError('standards.yaml: cannot read "$raw".');
      values[line.substring(0, at).trim()] = line.substring(at + 1).trim();
    }
    final unknown = values.keys.toSet().difference({
      'kind',
      'base',
      'languages',
      'skills',
    });
    if (unknown.isNotEmpty) {
      throw StandardsError('standards.yaml: unknown key ${unknown.first}.');
    }
    if (!kinds.contains(values['kind'])) {
      throw StandardsError(
        'standards.yaml: kind must be one of ${kinds.join(', ')}.',
      );
    }
    if ((values['base'] ?? '').isEmpty) {
      throw StandardsError('standards.yaml: base (a branch name) is missing.');
    }
    if (checkBranch(values['base']!) == null &&
        !values['base']!.startsWith('release/')) {
      throw StandardsError(
        'standards.yaml: base must be the branch that everyone merges into.',
      );
    }
    final languages = values['languages'] ?? '';
    return Config(
      kind: values['kind']!,
      base: values['base']!,
      languages: languages.isEmpty ? null : languages,
      skills: [
        for (final name in (values['skills'] ?? '').split(','))
          if (name.trim().isNotEmpty) name.trim(),
      ],
    );
  }

  static const kinds = ['app', 'ui_package', 'logic_package'];

  final String kind;

  /// The branch that pull requests go to.
  final String base;

  /// Folder of the translation files (`ar.json`, `en.arb`, ...), if any.
  final String? languages;

  /// Skills that coding agents need here, besides the shared ones.
  final List<String> skills;

  bool get hasUi => kind != 'logic_package';
}

final _generated = RegExp(
  r'\.(g|gr|gen|freezed|config|mocks|pb|pbenum|pbjson)\.dart$',
);

bool isGenerated(String path) => _generated.hasMatch(path);

bool isLibCode(String path) =>
    path.startsWith('lib/') && path.endsWith('.dart') && !isGenerated(path);

/// The repository being checked, compared with its base branch.
class Repo {
  Repo(this.root, {this.config, String? baseRef}) : _baseRef = baseRef;

  final String root;
  final Config? config;
  final String? _baseRef;

  File file(String path) => File('$root/$path');

  String? read(String path) {
    final f = file(path);
    return f.existsSync() ? f.readAsStringSync() : null;
  }

  /// Any file as text, whatever its encoding. Only ASCII comes out right.
  String readRaw(String path) => latin1.decode(file(path).readAsBytesSync());

  String git(List<String> args, {Encoding encoding = utf8}) {
    final result = Process.runSync(
      'git',
      args,
      workingDirectory: root,
      stdoutEncoding: encoding,
      stderrEncoding: utf8,
    );
    if (result.exitCode != 0) {
      throw StandardsError(
        'git ${args.first} failed: ${(result.stderr as String).trim()}',
      );
    }
    return result.stdout as String;
  }

  /// Every version of a file in the commits of this branch, as (path, text).
  /// A push sends all of them, also those that a later commit deleted.
  List<(String, String)> sentVersions() {
    final versions = <(String, String)>{};
    // Each commit by itself: a file that only moved has a new path.
    final parts = git([
      'log', '-z', '--raw', '--no-abbrev', '--no-renames', '--format=', //
      'HEAD', '--not', baseRef,
    ]).split('\u0000').where((part) => part.isNotEmpty).toList();
    for (var i = 0; i + 1 < parts.length; i += 2) {
      final [_, mode, _, blob, status] = parts[i].trim().split(' ');
      // 160000 is a submodule, which has no text here.
      if (status != 'D' && mode != '160000') versions.add((parts[i + 1], blob));
    }
    // The log skips merges, and a merge can add lines too.
    for (final line in const LineSplitter().convert(
      git([
        'rev-list', '--objects', '--filter=object:type=blob', 'HEAD', //
        '--not', baseRef,
      ]),
    )) {
      final space = line.indexOf(' ');
      if (space > 0) {
        versions.add((line.substring(space + 1), line.substring(0, space)));
      }
    }
    final texts = <String, String>{};
    return [
      for (final (path, blob) in versions)
        (
          path,
          texts[blob] ??= git(['cat-file', 'blob', blob], encoding: latin1),
        ),
    ];
  }

  String? tryGit(List<String> args) {
    try {
      return git(args);
    } on StandardsError {
      return null;
    }
  }

  late final String baseRef = _baseRef ?? 'origin/${config!.base}';

  /// Where this branch left the base branch.
  late final String mergeBase = () {
    final sha = tryGit(['merge-base', baseRef, 'HEAD'])?.trim();
    if (sha == null) {
      throw StandardsError(
        'Cannot compare with $baseRef. Run: git fetch origin',
      );
    }
    return sha;
  }();

  /// What `git log` reads to list the new commits of this branch. Those that
  /// `main` or `dev` has on the server are not new: a branch that joins one of
  /// them into the base brings them along. This asks the server, because anything
  /// can move the `origin/main` of a clone. Without an answer, every commit is
  /// new.
  late final List<String> newCommits = [
    '$mergeBase..HEAD',
    for (final branch in const ['main', 'dev'])
      if (config!.base != branch && tryGit(fetchOf(branch)) != null)
        '^${serverRef(branch)}',
  ];

  /// In full, because a tag or a branch can be called `origin/main` too.
  static String serverRef(String branch) => 'refs/remotes/origin/$branch';

  /// Brings [serverRef] up to date. With both names, because the server can have
  /// a tag called [branch], and a clone may follow another branch only.
  static List<String> fetchOf(String branch) => [
    'fetch', '--quiet', 'origin', //
    '+refs/heads/$branch:${serverRef(branch)}',
  ];

  /// The content of [path] on the base branch, where this branch left it.
  String? atBase(String path) => tryGit(['show', '$mergeBase:$path']);

  /// Tracked files that exist, plus new files that git does not ignore.
  late final List<String> files = [
    for (final path in _nul([
      'ls-files',
      '-z',
      '--cached',
      '--others',
      '--exclude-standard',
    ]).toSet())
      if (FileSystemEntity.isFileSync('$root/$path')) path,
  ];

  /// The folder of every `pubspec.yaml` below the root, such as
  /// `packages/cards/`.
  late final List<String> pubspecFolders = [
    for (final path in files)
      if (path.endsWith('/pubspec.yaml'))
        path.substring(0, path.length - 'pubspec.yaml'.length),
  ];

  /// The packages in subfolders. Not the `example/` of a package: Flutter
  /// installs it together with that package, and its tests are often old
  /// template code. Not a folder below `test/` either: that is test data.
  late final List<String> nested = [
    for (final folder in pubspecFolders)
      if (!'/$folder'.contains('/test/') && !_isExample(folder)) folder,
  ];

  bool _isExample(String folder) {
    if (!'/$folder'.endsWith('/example/')) return false;
    final parent = folder.substring(0, folder.length - 'example/'.length);
    return parent.isEmpty || pubspecFolders.contains(parent);
  }

  /// The folder in [nested] that [path] belongs to, or '' for the root.
  String packageOf(String path) => closest(nested, path);

  /// The deepest of [folders] that contains [path], or '' when none does.
  static String closest(Iterable<String> folders, String path) => folders
      .where(path.startsWith)
      .fold('', (a, b) => b.length > a.length ? b : a);

  /// [path] as its own package names it: `lib/a.dart` for
  /// `packages/cards/lib/a.dart`.
  String inPackage(String path) => path.substring(packageOf(path).length);

  /// New, changed and renamed files, with the path each had on the base.
  /// Uncommitted work counts, so the checks are useful before a commit.
  late final Map<String, String?> changed = () {
    final result = <String, String?>{};
    final parts = _nul(['diff', '--name-status', '-z', '-M', mergeBase]);
    for (var i = 0; i < parts.length;) {
      final status = parts[i++];
      if (status.startsWith('R') || status.startsWith('C')) {
        final from = parts[i++];
        result[parts[i++]] = status.startsWith('R') ? from : null;
      } else {
        final path = parts[i++];
        if (status != 'D') result[path] = status == 'A' ? null : path;
      }
    }
    for (final path in _nul([
      'ls-files',
      '-z',
      '--others',
      '--exclude-standard',
    ])) {
      result[path] = null;
    }
    return result;
  }();

  /// 1-based numbers of the new or changed lines of each Dart file.
  late final Map<String, Set<int>> changedLines = () {
    final result = parseChangedLines(
      git([
        '-c', 'core.quotePath=false', //
        // As text, or .gitattributes could hide the lines of a Dart file.
        'diff', '-U0', '-M', '--text', '--no-color', '--no-ext-diff',
        '--src-prefix=a/', '--dst-prefix=b/', mergeBase, '--', '*.dart',
      ]),
    );
    for (final MapEntry(key: path, value: old) in changed.entries) {
      if (old != null || result.containsKey(path)) continue;
      if (!path.endsWith('.dart')) continue;
      final count = const LineSplitter().convert(read(path) ?? '').length;
      result[path] = {for (var i = 1; i <= count; i++) i};
    }
    return result;
  }();

  List<String> _nul(List<String> args) =>
      git(args).split('\u0000').where((p) => p.isNotEmpty).toList();
}

Map<String, Set<int>> parseChangedLines(String diff) {
  final hunk = RegExp(r'^@@ -\S+ \+(\d+)(?:,(\d+))? @@');
  final result = <String, Set<int>>{};
  var path = '';
  var inHeader = true;
  for (final line in const LineSplitter().convert(diff)) {
    if (line.startsWith('diff --git ')) inHeader = true;
    // A changed line can itself start with "+++ ", so only trust the header.
    if (inHeader && line.startsWith('+++ ')) {
      path = line.startsWith('+++ b/')
          ? line.substring(6).replaceFirst(RegExp(r'\t$'), '')
          : '';
    }
    final match = hunk.firstMatch(line);
    if (match == null) continue;
    inHeader = false;
    if (path.isEmpty) continue;
    final start = int.parse(match[1]!);
    final count = int.parse(match[2] ?? '1');
    result.putIfAbsent(path, () => {}).addAll([
      for (var i = 0; i < count; i++) start + i,
    ]);
  }
  return result;
}
