import 'dart:io';

import 'baseline.dart';
import 'repo.dart';

const repositoryUrl = 'https://github.com/Hamza-Shewa/flutter-standards.git';
const pinPath = '.standards-version';
const _agentsStart = '<!-- standards:start';
const _agentsEnd = '<!-- standards:end -->';

/// The checkout of flutter-standards that is running now.
class Standard {
  Standard(this.root) : _git = Repo(root);

  final String root;
  final Repo _git;

  late final String sha = _git.git(['rev-parse', 'HEAD']).trim();

  /// The release tag of this commit, or null when it is not a release.
  late final String? version = _git
      .git(['tag', '--points-at', 'HEAD', '--list', 'v*'])
      .split('\n')
      .where((t) => t.isNotEmpty)
      .firstOrNull;

  bool comesAfter(String olderSha) =>
      _git.tryGit(['merge-base', '--is-ancestor', olderSha, 'HEAD']) != null;

  String template(String name) => File('$root/templates/$name')
      .readAsStringSync()
      .replaceAll('{{sha}}', sha)
      .replaceAll('{{url}}', repositoryUrl);

  /// Files that every repository has, byte for byte.
  late final Map<String, String> lockedFiles = {
    pinPath: '$sha\n',
    'analysis_options.yaml': template('analysis_options.yaml'),
    'tool/standards.sh': template('standards.sh'),
    'tool/preflight.sh': template('preflight.sh'),
    'tool/pr.sh': template('pr.sh'),
    '.github/pull_request_template.md': template('pull_request_template.md'),
  };

  late final String agentsBlock = template('agents_block.md').trim();
}

/// True while a pull request brings in the standard or a newer version of it.
/// Only then may the baseline or the kind of repository change freely.
bool isAdopting(Repo repo) => repo.atBase(pinPath) != repo.read(pinPath);

/// Whether the baseline may take in the issues that exist now.
bool mayRecordAgain(Repo repo) => isAdopting(repo) || recordsFirstTime(repo);

/// True when the base branch says that its issues were not recorded yet.
bool recordsFirstTime(Repo repo) => switch (repo.atBase(baselinePath)) {
  final text? => Baseline.parse(text).pending,
  null => false,
};

/// Everything that differs from the pinned standard.
List<String> checkLock(Repo repo, Standard standard) {
  final problems = <String>[];
  for (final MapEntry(key: path, value: text) in standard.lockedFiles.entries) {
    final own = repo.read(path);
    if (own == null) {
      problems.add('$path is missing.');
    } else if (own != text) {
      problems.add('$path was changed. It is locked.');
    } else if (path.endsWith('.sh') &&
        repo.file(path).statSync().mode & 0x49 == 0) {
      problems.add('$path is not executable.');
    }
  }
  for (final path in repo.files) {
    if (path.endsWith('/analysis_options.yaml')) {
      problems.add('$path: only the one in the root is allowed.');
    }
    final lower = path.toLowerCase();
    if (lower.contains('pull_request_template') &&
        path != '.github/pull_request_template.md') {
      problems.add('$path: a second pull request template.');
    }
  }
  if (_blockIn(repo.read('AGENTS.md') ?? '') != standard.agentsBlock) {
    problems.add('AGENTS.md: the standards block is missing or was changed.');
  }
  if (!_readsAgents(repo.read('CLAUDE.md') ?? '')) {
    problems.add('CLAUDE.md: the line "@AGENTS.md" is missing.');
  }
  if (repo.config!.hasUi) {
    final pubspec = repo.read('pubspec.yaml') ?? '';
    if (!pubspec.contains(uiTestDependency(standard.sha))) {
      problems.add(
        'pubspec.yaml: flutter_standards_ui_test must use the pinned commit.',
      );
    }
  }
  if (standard.version == null) {
    problems.add('$pinPath: ${standard.sha} is not a released version.');
  }
  final before = repo.atBase(pinPath)?.trim();
  if (before != null &&
      before != standard.sha &&
      !standard.comesAfter(before)) {
    problems.add('$pinPath: goes back to an older version.');
  }
  if (!isAdopting(repo)) {
    problems.addAll(_configChanges(repo));
  }
  if (!mayRecordAgain(repo)) {
    final own = repo.read(baselinePath);
    final base = repo.atBase(baselinePath);
    problems.addAll([
      for (final growth
          in own == null
              ? [if (base != null) 'the file was deleted']
              : Baseline.parse(own).growthSince(
                  base == null
                      ? Baseline(issues: {}, coverage: null)
                      : Baseline.parse(base).renamed(repo.changed),
                ))
        '$baselinePath grew: $growth',
    ]);
  }
  return [
    ...problems,
    if (problems.isNotEmpty) 'To repair: tool/standards.sh setup',
  ];
}

/// Settings that would switch checks off. A new `base` also changes what this
/// compares with; `tool/pr.sh` therefore checks that the report compared with
/// the real target of the pull request, or with `dev` when that goes into `main`.
List<String> _configChanges(Repo repo) {
  final text = repo.atBase('standards.yaml');
  if (text == null) return [];
  final before = Config.parse(text);
  final now = repo.config!;
  return [
        if (before.kind != now.kind) 'kind',
        if (before.base != now.base) 'base',
        if (before.languages != null && before.languages != now.languages)
          'languages',
      ]
      .map((k) => 'standards.yaml: $k can only change with a new version.')
      .toList();
}

/// Some agents read CLAUDE.md only. It can also be a link to AGENTS.md.
bool _readsAgents(String claude) =>
    claude.contains('@AGENTS.md') || _blockIn(claude) != null;

String? _blockIn(String agents) {
  final start = agents.indexOf(_agentsStart);
  final end = agents.indexOf(_agentsEnd);
  if (start < 0 || end < start) return null;
  return agents.substring(start, end + _agentsEnd.length);
}

String uiTestDependency(String sha) =>
    '  flutter_standards_ui_test:\n'
    '    git:\n'
    '      url: $repositoryUrl\n'
    '      path: packages/ui_test\n'
    '      ref: $sha\n';

String withUiTestDependency(String pubspec, String sha) {
  final entry = uiTestDependency(sha);
  final existing = RegExp(
    r'^  flutter_standards_ui_test:.*\n(?:    .*\n)*',
    multiLine: true,
  );
  if (existing.hasMatch(pubspec)) {
    return pubspec.replaceFirst(existing, entry);
  }
  final section = RegExp(r'^dev_dependencies:[ \t]*\n', multiLine: true);
  if (section.hasMatch(pubspec)) {
    return pubspec.replaceFirstMapped(section, (m) => '${m[0]}$entry');
  }
  return '${pubspec.trimRight()}\n\ndev_dependencies:\n$entry';
}

/// Writes every file of the standard. Running it again changes nothing.
List<String> setUp(Repo repo, Standard standard, {String? flutterVersion}) {
  final written = <String>[];
  void write(String path, String text) {
    final old = repo.read(path);
    if (old == text) return;
    repo.file(path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    final replaced = old != null && standard.lockedFiles.containsKey(path);
    written.add(replaced ? '$path (replaced)' : path);
  }

  void delete(String path) {
    repo.file(path).deleteSync();
    written.add('$path (deleted)');
  }

  const form = '.github/pull_request_template.md';
  for (final path in repo.files) {
    final lower = path.toLowerCase();
    if (lower == form && path != form) {
      // On macOS both names are one file, and git would keep the old name.
      repo.git(['mv', '-f', path, form]);
    } else if (path.endsWith('/analysis_options.yaml') ||
        (lower.contains('pull_request_template') && path != form)) {
      delete(path);
    }
  }
  standard.lockedFiles.forEach(write);
  for (final path in standard.lockedFiles.keys) {
    if (path.endsWith('.sh')) {
      Process.runSync('chmod', ['+x', repo.file(path).path]);
    }
  }

  final agents = repo.read('AGENTS.md') ?? '# Agent instructions\n';
  final block = _blockIn(agents);
  write(
    'AGENTS.md',
    block == null
        ? '${agents.trimRight()}\n\n${standard.agentsBlock}\n'
        : agents.replaceFirst(block, standard.agentsBlock),
  );
  final claude = repo.read('CLAUDE.md') ?? '';
  if (!_readsAgents(claude)) {
    write('CLAUDE.md', '@AGENTS.md\n${claude.isEmpty ? '' : '\n$claude'}');
  }

  if (repo.config!.hasUi) {
    final pubspec = repo.read('pubspec.yaml');
    if (pubspec == null) throw StandardsError('There is no pubspec.yaml here.');
    write('pubspec.yaml', withUiTestDependency(pubspec, standard.sha));
  }
  if (repo.read('dart_test.yaml') == null) {
    write('dart_test.yaml', 'tags:\n  regression:\n');
  }
  if (repo.read('.flutter-version') == null && flutterVersion != null) {
    write('.flutter-version', '$flutterVersion\n');
  }
  final ignored = repo.read('.gitignore') ?? '';
  final missing = [
    for (final entry in ['build/', 'test/**/failures/'])
      if (!const {
        '',
        '/',
      }.any((prefix) => ignored.split('\n').contains('$prefix$entry')))
        entry,
  ];
  if (missing.isNotEmpty) {
    write(
      '.gitignore',
      '${ignored.isEmpty ? '' : '${ignored.trimRight()}\n\n'}# Preflight and golden test output\n${missing.join('\n')}\n',
    );
  }
  return written;
}

final _release = RegExp(r'\trefs/tags/v\d+\.\d+\.\d+(\^\{\})?$');

/// The commit of the first (newest) release in `git ls-remote --tags` output.
/// A tag such as v2.0.0-rc1 is not a release. An
/// annotated tag has a second line, ending in `^{}`, with the commit itself.
String? newestRelease(String lsRemote) {
  final lines = [
    for (final line in lsRemote.split('\n'))
      if (_release.hasMatch(line)) line.split('\t'),
  ];
  if (lines.isEmpty) return null;
  final name = lines.first[1].replaceAll('^{}', '');
  return (lines.where((l) => l[1] == '$name^{}').firstOrNull ?? lines.first)[0];
}
