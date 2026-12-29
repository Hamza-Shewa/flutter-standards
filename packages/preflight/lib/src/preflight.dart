import 'dart:convert';
import 'dart:io';

import 'analysis.dart';
import 'audit.dart';
import 'baseline.dart';
import 'change_rules.dart';
import 'coverage.dart';
import 'repo.dart';
import 'screens.dart';
import 'secrets.dart';
import 'standard.dart';
import 'test_run.dart';
import 'translations.dart';

const reportPath = 'build/preflight/report.md';
const factsPath = 'build/preflight/facts.json';
const knownFailuresPath = 'tool/preflight/known_failing_tests.txt';
const allowlistPath = 'tool/security/secret_scan_allowlist.txt';
const risksPath = 'tool/security/accepted_risks.json';
const _work = 'build/standards';

/// A step found problems. Each one is a line in the output.
class _Problems implements Exception {
  _Problems(this.lines);
  final List<String> lines;
}

class Preflight {
  Preflight(this.repo, this.standard, {this.skipOsv = false});

  final Repo repo;
  final Standard standard;
  final bool skipOsv;

  /// What the pull request form needs to know about this run.
  final facts = <String, Object?>{};
  final _rows = <String>[];
  final _failed = <String>{};
  List<Issue> _issues = [];

  /// The root, as '', and the packages in subfolders.
  late final _packageFolders = ['', ...repo.nested];

  /// Files whose analyzer errors were let through, because the list of known
  /// failures says that they do not load.
  final _notLoading = <String>{};

  /// Only the dependency audit, for a scheduled job on any branch.
  Future<bool> audit() async {
    Directory('${repo.root}/build/preflight').createSync(recursive: true);
    const packages = 'Dependencies (pub get)';
    await _step(packages, () async {
      final locked = {
        for (final folder in _packageFolders)
          '${folder}pubspec.lock': ?repo.read('${folder}pubspec.lock'),
      };
      await installPackages();
      final problems = [
        for (final MapEntry(key: path, value: text) in locked.entries)
          if (repo.read(path) != text)
            '$path changed: commit the versions that are in use.',
      ];
      if (problems.isNotEmpty) _fail(problems);
      return 'installed';
    });
    await _step('Dependency audit', _audit, after: packages);
    return _failed.isEmpty;
  }

  Future<bool> run() async {
    final out = Directory('${repo.root}/build/preflight');
    if (out.existsSync()) out.deleteSync(recursive: true);
    out.createSync(recursive: true);
    Directory('${repo.root}/$_work').createSync(recursive: true);

    final commit = repo.git(['rev-parse', 'HEAD']).trim();
    final dirtyBefore = _status();
    repo.tryGit(['fetch', '--quiet', 'origin', repo.config!.base]);

    final mergeBase = repo.mergeBase; // Stop here when there is no base.

    const packages = 'Dependencies (pub get)';
    await _step('Files match the commit', _sameAsCommit);
    await _step('Locked standard', _lock);
    await _step('Size', _size);
    await _step('Names', _names);
    await _step('Commit messages', _commits);
    await _step('Case-colliding paths', _caseCollisions);
    await _step('Secret scan', _secrets);
    await _step('Translations', _translations);
    await _step('Flutter version', _flutterVersion);
    await _step(packages, _packages);
    await _step('Generated code', _generatedCode, after: packages);
    await _step('Formatting', _formatting, after: packages);
    await _step('Analysis', _analysis, after: packages);
    await _step('Tests', _tests, after: packages);
    await _step('Changed lines are tested', _coverage, after: 'Tests');
    await _step('Regression tests', _regression, after: 'Tests');
    if (repo.config!.hasUi) {
      await _step('Screens and goldens', _screens, after: 'Tests');
    }
    await _step('Dependency audit', _audit, after: packages);

    final passed = _failed.isEmpty;
    final dirty = dirtyBefore.isNotEmpty || _status().isNotEmpty;
    final report = [
      '# Preflight: ${passed ? 'PASSED' : 'FAILED'}',
      '',
      '- Commit: `$commit` on `${currentBranch(repo)}`',
      '- Compared with: `${repo.baseRef}` at `${mergeBase.substring(0, 8)}`',
      if (dirty)
        '- Working tree: **uncommitted changes** (this run does not prove the commit)',
      if (skipOsv)
        '- **Incomplete run**: the vulnerability lookup was skipped (--skip-osv)',
      for (final (path, count) in changedExceptions(repo))
        '- **Review first:** `$path`, which lets problems through, has $count new lines',
      if (_onlyOldSecrets) onlyOldSecrets,
      // Nothing can tell these from code that somebody wrote or changed.
      for (final MapEntry(key: path, value: old) in repo.changed.entries)
        if (isGenerated(path))
          if (old != path)
            '- **Review first:** `$path` is a new generated file'
          else if (_randomFile.hasMatch(path) || !_rebuilt.contains(path))
            '- **Review first:** `$path` is generated, but this run could not check all of it',
      if (isAdopting(repo) && repo.atBase(pinPath) != null)
        '- Moves to a new version of the standard, so the baseline was recorded again',
      if (!isAdopting(repo) &&
          recordsFirstTime(repo) &&
          !readBaseline(repo).pending)
        '- **Review first:** `$baselinePath` was recorded for the first time, with ${readBaseline(repo).issueCount} old issues',
      '- Run by: ${repo.tryGit(['config', 'user.name'])?.trim()}, '
          '${DateTime.now().toUtc().toIso8601String().substring(0, 19)}Z',
      '- Standard: ${standard.version ?? 'not a release'} (`${standard.sha.substring(0, 8)}`), Dart ${Platform.version.split(' ').first}, ${Platform.operatingSystem}',
      '',
      '| Step | Result | Time | Details |',
      '|---|---|---|---|',
      ..._rows,
      '',
      'Logs are in `build/preflight/`.',
      '',
    ].join('\n');
    repo.file(reportPath).writeAsStringSync(report);
    facts.addAll({
      'commit': commit,
      'base': repo.config!.base,
      'passed': passed && !dirty && !skipOsv,
      'failed': _failed.toList(),
    });
    repo.file(factsPath).writeAsStringSync(jsonEncode(facts));
    stdout.write('\n$report');
    return passed;
  }

  String _status() =>
      repo.git(['status', '--porcelain', '--untracked-files=all']).trim();

  Future<void> _step(
    String name,
    Future<String> Function() body, {
    String? after,
  }) async {
    if (after != null && _failed.contains(after) && !_ranFully(after)) {
      _failed.add(name);
      _rows.add('| $name | **NOT RUN** | | needs "$after" |');
      return;
    }
    stdout.writeln('\n==> $name');
    final watch = Stopwatch()..start();
    final log =
        '${name.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '_')}.log';
    String result;
    String details;
    List<String> lines;
    try {
      details = await body();
      result = 'PASS';
      lines = [details];
    } on _Problems catch (e) {
      lines = e.lines;
      details =
          '${lines.length} problem${lines.length == 1 ? '' : 's'}, see $log';
      result = '**FAIL**';
      _failed.add(name);
    } catch (e) {
      // An Error too, such as a wrong type in an answer: the report must exist.
      lines = const LineSplitter().convert('$e');
      details = 'see $log';
      result = '**FAIL**';
      _failed.add(name);
    }
    repo
        .file('build/preflight/$log')
        .writeAsStringSync('${lines.join('\n')}\n');
    lines.take(40).forEach(stdout.writeln);
    if (lines.length > 40) {
      stdout.writeln('... ${lines.length - 40} more in build/preflight/$log');
    }
    _rows.add(
      '| $name | $result | ${watch.elapsed.inSeconds}s | ${tableCell(details)} |',
    );
  }

  /// Failing tests still leave results that later steps can use.
  bool _ranFully(String step) => step == 'Tests' && _testRun != null;

  Future<String> _exec(
    String command,
    List<String> args, {
    String? root,
    String folder = '',
    bool allowFailure = false,
    bool withErrors = false,
  }) async {
    final process = await Process.start(
      command,
      args,
      workingDirectory: '${root ?? repo.root}/$folder',
    );
    const decoder = Utf8Decoder(allowMalformed: true);
    final output = StringBuffer();
    final errors = StringBuffer();
    final code = (await Future.wait([
      process.stdout.transform(decoder).forEach(output.write).then((_) => 0),
      process.stderr.transform(decoder).forEach(errors.write).then((_) => 0),
      process.exitCode,
    ])).last;
    if (code != 0 && !allowFailure) {
      throw StandardsError(
        '$command ${args.join(' ')} failed ($code)'
                '${folder.isEmpty ? '' : ' in $folder'}\n$output$errors'
            .trim(),
      );
    }
    return withErrors ? '$errors$output' : '$output';
  }

  Never _fail(List<String> lines) => throw _Problems(lines);

  /// `git status` says nothing about files that somebody told git to skip.
  Future<String> _sameAsCommit() async {
    List<String> list(List<String> args) => repo
        .git(['ls-files', '-z', ...args])
        .split('\u0000')
        .where((line) => line.isNotEmpty)
        .toList();
    const overrides = 'pubspec_overrides.yaml';
    final problems = [
      for (final line in list(['-v']))
        if (RegExp('^[a-zS] ').hasMatch(line))
          '${line.substring(2)}: git does not look at changes in it. Undo that '
              'with: git update-index --no-skip-worktree --no-assume-unchanged',
      for (final folder in _packageFolders)
        if ('$folder$overrides' case final path
            when repo.file(path).existsSync() && list([path]).isEmpty)
          '$path changes the packages here only. Remove it.',
    ];
    if (problems.isNotEmpty) _fail(problems);
    final local = [
      for (final path in list([
        '--others', '--ignored', '--exclude-standard', '--', //
        for (final folder in _packageFolders) ...[
          '${folder}lib',
          '${folder}test',
        ],
      ]))
        if (path.endsWith('.dart') && !isGenerated(path)) path,
    ];
    return local.isEmpty ? 'yes' : 'not in git: ${local.join(', ')}';
  }

  Future<String> _lock() async {
    final problems = checkLock(repo, standard);
    final ignores = newIgnores(repo);
    facts['ignores'] = [for (final (line, hasReason: _) in ignores) line];
    problems.addAll([
      for (final (line, :hasReason) in ignores)
        if (!hasReason) '$line: add ", because <reason>".',
    ]);
    if (problems.isNotEmpty) _fail(problems);
    return '${standard.version}, unchanged';
  }

  Future<String> _size() async {
    final size = ChangeSize.of(repo);
    facts['size'] = '$size';
    facts['areas'] = {
      for (final MapEntry(key: area, value: s) in size.areas.entries)
        area: '${s.files} files, ${s.lines} lines',
    };
    if (size.problems.isNotEmpty) {
      _fail([
        ...size.problems,
        'Split it into pull requests that each do one thing. Largest areas:',
        for (final MapEntry(key: area, value: s) in size.areas.entries.take(10))
          '  $area: ${s.files} files, ${s.lines} lines',
      ]);
    }
    return '$size';
  }

  Future<String> _names() async {
    final branch = currentBranch(repo);
    final problems = [
      if (branch != repo.config!.base) ?checkBranch(branch),
      ...checkNames(repo),
    ];
    if (problems.isNotEmpty) _fail(problems);
    return branch;
  }

  Future<String> _commits() async {
    final problems = checkCommits(repo);
    if (problems.isNotEmpty) _fail(problems);
    final count = repo.git([
      'rev-list', '--count', '--no-merges', ...repo.newCommits, //
    ]).trim();
    return '$count commits';
  }

  Future<String> _caseCollisions() async {
    final problems = caseCollisions(repo.files);
    if (problems.isNotEmpty) _fail(problems);
    return '${repo.files.length} files';
  }

  bool _onlyOldSecrets = false;

  Future<String> _secrets() async {
    final allowances = SecretAllowance.parse(repo.read(allowlistPath));
    final problems = [
      for (final a in allowances)
        if (a.rule == null || !a.hasReason)
          '$allowlistPath: "${a.source}" must name a rule and give a reason.',
    ];
    var onlyOld = problems.isEmpty;
    for (final path in repo.files) {
      final found = [
        for (final finding in scanForSecrets(path, repo.readRaw(path)))
          if (!allowances.any((a) => a.allows(finding))) '$finding',
      ];
      problems.addAll(found);
      if (found.isNotEmpty && repo.changed.containsKey(path)) onlyOld = false;
    }
    for (final (path, text) in repo.sentVersions()) {
      for (final finding in scanForSecrets(path, text)) {
        final problem = '$finding';
        if (allowances.any((a) => a.allows(finding))) continue;
        onlyOld = false;
        if (problems.contains(problem)) continue;
        problems.add(
          '$problem (in an earlier commit of this branch: rewrite that commit, '
          'because a push sends it too)',
        );
      }
    }
    _onlyOldSecrets = problems.isNotEmpty && onlyOld;
    if (problems.isNotEmpty) _fail(problems);
    return '${allowances.length} reviewed exceptions';
  }

  Future<String> _translations() async {
    final languages = repo.config!.languages;
    if (languages == null) return 'no translation files';
    final files = languageFiles(repo);
    if (files.isEmpty) throw StandardsError('No language files in $languages.');
    final problems = newMissingTranslations(repo);
    if (problems.isNotEmpty) _fail(problems);
    return files.map(languageOf).join(', ');
  }

  Future<String> _flutterVersion() async {
    final pin = repo.read('.flutter-version')?.trim();
    if (pin == null) throw StandardsError('.flutter-version is missing.');
    final version = await installedFlutter(repo.root);
    if (version != pin) {
      throw StandardsError('Flutter $version runs here, but $pin is required.');
    }
    return version;
  }

  bool _usesBuildRunner(String folder) => RegExp(
    r'^\s+build_runner:',
    multiLine: true,
  ).hasMatch(repo.read('${folder}pubspec.yaml') ?? '');

  static final _randomFile = RegExp(r'(^|/)env[^/]*\.g\.dart$');

  Future<void> installPackages() async {
    for (final folder in _packageFolders) {
      await _exec('flutter', ['pub', 'get'], folder: folder);
    }
  }

  Future<String> _packages() async {
    await installPackages();
    return [
      'installed',
      if (repo.nested.isNotEmpty) 'also in ${repo.nested.join(', ')}',
    ].join(', ');
  }

  /// Changed generated files that build_runner wrote again in this run.
  final _rebuilt = <String>{};

  Future<String> _generatedCode() async {
    final folders = _packageFolders.where(_usesBuildRunner);
    if (folders.isEmpty) return 'nothing to generate';
    // Obfuscated env files have other numbers on every build.
    final random = _randomFile;
    Map<String, String> snapshot() => {
      for (final path in {
        ...repo.git(['ls-files', '-m', '-o', '--exclude-standard']).split('\n'),
      })
        if (isGenerated(path) && !random.hasMatch(path))
          path: repo.read(path) ?? '(deleted)',
    };
    List<String> modified() => repo.git(['ls-files', '-m']).split('\n');
    final before = snapshot();
    final modifiedBefore = modified();
    for (final folder in folders) {
      await _generateAgain(folder);
    }
    final different = <String>[];
    for (final path in modified()) {
      if (random.hasMatch(path) && !modifiedBefore.contains(path)) {
        final built = withoutNumbers(repo.read(path) ?? '');
        repo.git(['checkout', '--', path]);
        if (built != withoutNumbers(repo.read(path)!)) different.add(path);
      }
    }
    final after = snapshot();
    final stale = {
      ...before.keys,
      ...after.keys,
    }.where((path) => before[path] != after[path]).followedBy(different);
    if (stale.isNotEmpty) {
      _fail([for (final path in stale) '$path was not up to date. Commit it.']);
    }
    return 'up to date';
  }

  /// Runs build_runner in one package, without its changed generated files.
  Future<void> _generateAgain(String folder) async {
    // Without them, only a real generator can bring them back.
    final removed = {
      for (final path in repo.changed.keys)
        if (isGenerated(path) && repo.packageOf(path) == folder)
          path: repo.file(path).readAsBytesSync(),
    };
    for (final path in removed.keys) {
      repo.file(path).deleteSync();
    }
    // The cache skips an old output that a checkout or a merge put back.
    final cache = Directory('${repo.root}/$folder.dart_tool/build');
    if (cache.existsSync()) cache.deleteSync(recursive: true);
    try {
      await _exec('dart', [
        'run',
        'build_runner',
        'build',
        '--delete-conflicting-outputs',
      ], folder: folder);
    } finally {
      for (final MapEntry(key: path, value: bytes) in removed.entries) {
        if (repo.file(path).existsSync()) {
          _rebuilt.add(path);
        } else {
          repo.file(path)
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync(bytes);
        }
      }
    }
  }

  Future<String> _formatting() async {
    final paths = [
      for (final MapEntry(key: path, value: old) in repo.changed.entries)
        if (path.endsWith('.dart') && !isGenerated(path))
          // A file that only moved keeps its format.
          if (old == null || repo.changedLines.containsKey(path)) path,
    ];
    final problems = <String>[];
    for (var i = 0; i < paths.length; i += 200) {
      final output = await _exec('dart', [
        'format',
        '--output=none',
        '--show=changed',
        ...paths.skip(i).take(200),
      ]);
      problems.addAll([
        for (final line in output.split('\n'))
          if (line.startsWith('Changed ')) 'dart format ${line.substring(8)}',
      ]);
    }
    if (problems.isNotEmpty) _fail(problems);
    return '${paths.length} changed files';
  }

  Future<String> _analysis() async {
    await _checkRulesLoad();
    _issues = await analyze();
    final baseline = readBaseline(repo).renamed(repo.changed);
    if (baseline.pending) {
      throw StandardsError(
        'The old issues were not recorded yet. Run: tool/standards.sh baseline',
      );
    }
    final fresh = newIssues(_issues, baseline);
    final known = parseKnownFailures(repo.read(knownFailuresPath));
    // A listed test file that does not load is the same problem. The step
    // "Tests" proves that it does not.
    final errors = _issues.where((i) => i.isError).toSet();
    final oldErrors = errors
        .where((i) => known.contains('${i.path}::loading ${i.path}'))
        .toSet();
    _notLoading.addAll(oldErrors.map((i) => i.path));
    final problems = {
      for (final i in errors.difference(oldErrors)) 'error: $i',
      for (final i in fresh) 'new: $i',
      if (repo.config!.hasUi)
        for (final i in screenIssues(_issues, ChangedScreens.of(repo).files))
          if (!fresh.contains(i)) 'on a changed screen: $i',
    };
    final old = _issues.length - errors.length;
    facts['analysis'] =
        '${errors.length} errors, ${fresh.length} new issues, '
        '$old in total (baseline ${baseline.issueCount})';
    if (problems.isNotEmpty) _fail(problems.toList());
    return [
      '0 new errors, 0 new issues, $old old issues',
      if (oldErrors.isNotEmpty)
        '${oldErrors.length} old errors in listed tests that do not load',
    ].join(', ');
  }

  /// Analyzes each installed package in a run of its own, an `example/` too. In
  /// a run over several, `dart analyze` often stops before the lint plugin has
  /// reported everything. With `--packages`, all files count as one package.
  Future<List<Issue>> analyze() async {
    const config = '.dart_tool/package_config.json';
    final folders = [
      '',
      for (final folder in repo.pubspecFolders)
        if (repo.file('$folder$config').existsSync()) folder,
    ];
    final result = <Issue>[];
    for (final folder in folders) {
      final output = await _exec(
        'dart',
        [
          'analyze',
          '--format=json',
          '--packages=${repo.file('$folder$config').path}',
        ],
        allowFailure: true,
        withErrors: true,
      );
      result.addAll([
        for (final issue in parseAnalysis(output, repo.root))
          // Files of another package lack their own packages in this run.
          if (Repo.closest(folders, issue.path) == folder)
            // analysis_options.yaml excludes only the build folder in the root.
            if (!repo.inPackage(issue.path).startsWith('build/')) issue,
      ]);
    }
    return result;
  }

  /// A lint plugin that does not load reports nothing, which looks like a
  /// pass. So first prove that it finds a known mistake.
  Future<void> _checkRulesLoad() async {
    final dir = Directory.systemTemp.createTempSync('standards_');
    try {
      final root = dir.resolveSymbolicLinksSync();
      File('$root/pubspec.yaml').writeAsStringSync(
        'name: canary\nenvironment:\n  sdk: ^${Platform.version.split(' ').first}\n',
      );
      File(
        '$root/analysis_options.yaml',
      ).writeAsStringSync(standard.lockedFiles['analysis_options.yaml']!);
      File('$root/lib/canary.dart')
        ..parent.createSync()
        ..writeAsStringSync('const double accountBalance = 1;\n');
      await _exec('dart', ['pub', 'get'], root: root);
      final output = await _exec(
        'dart',
        ['analyze', '--format=json'],
        root: root,
        allowFailure: true,
      );
      if (!parseAnalysis(
        output,
        root,
      ).any((i) => i.code == 'money_as_double')) {
        throw StandardsError(
          'The lint plugin did not load, so its rules were not checked.\n$output',
        );
      }
    } finally {
      dir.deleteSync(recursive: true);
    }
  }

  TestRun? _testRun;
  LineHits? _hits;

  Future<String> _tests() async {
    if (!Directory('${repo.root}/test').existsSync()) {
      throw StandardsError('There are no tests.');
    }
    final screens = Directory('${repo.root}/$_work/screens');
    if (screens.existsSync()) screens.deleteSync(recursive: true);
    await runTests();
    final run = _testRun!;
    final known = parseKnownFailures(repo.read(knownFailuresPath));
    final knownAtBase = repo.atBase(knownFailuresPath);
    final added = knownAtBase == null && isAdopting(repo)
        ? <String>{}
        : known.difference(parseKnownFailures(knownAtBase));
    final fresh = run.failed.difference(known);
    final fixed = known.intersection(run.passed);
    final untested = repo.nested.toSet().difference(_testedPackages);
    facts['tests'] =
        '${run.passed.length} passed, ${run.failed.length} failed '
        '(${run.failed.length - fresh.length} known), ${run.skipped.length} skipped';
    final problems = [
      for (final folder in ['', ..._testedPackages])
        for (final line in unsafeTestSettings(
          repo.read('${folder}dart_test.yaml') ?? '',
          repo.atBase('${folder}dart_test.yaml') ?? '',
        ))
          '${folder}dart_test.yaml may hide tests: $line',
      for (final folder in untested)
        if (repo.changed.keys.any(
          (path) =>
              repo.packageOf(path) == folder && isLibCode(repo.inPackage(path)),
        ))
          '$folder has changed code, but no tests.',
      for (final name in fresh) 'failed: $name',
      for (final name in added) 'added to $knownFailuresPath: $name',
      for (final path in _notLoading)
        if (!run.failed.contains('$path::loading $path'))
          'has analyzer errors, but no test run failed to load it: $path. '
              'Fix it, or remove its @Skip',
      for (final name in known.intersection(run.loaded))
        if (!_notLoading.any((path) => name.startsWith('$path::')))
          'loads now, remove it from $knownFailuresPath: $name',
    ];
    if (problems.isNotEmpty) _fail(problems);
    // Not a failure: a listed test may pass only sometimes.
    for (final name in fixed) {
      stdout.writeln('Passes now, remove it from $knownFailuresPath: $name');
    }
    final notRun = [
      for (final folder in repo.pubspecFolders)
        if (!repo.nested.contains(folder) &&
            repo.files.any((path) => path.startsWith('${folder}test/')))
          folder,
    ];
    return [
      '${facts['tests']}',
      if (fixed.isNotEmpty) '${fixed.length} listed tests pass now',
      if (untested.isNotEmpty) 'without tests: ${untested.join(', ')}',
      if (notRun.isNotEmpty) 'not run: ${notRun.join(', ')}',
    ].join(', ');
  }

  /// The packages in subfolders that have tests.
  late final Set<String> _testedPackages = {
    for (final path in repo.files)
      if (repo.inPackage(path).startsWith('test/') &&
          path.endsWith('_test.dart'))
        if (repo.packageOf(path) case final folder when folder.isNotEmpty)
          folder,
  };

  /// Runs the tests of every package and returns the total coverage, or null
  /// when it was not measured.
  Future<double?> runTests() async {
    final runs = <TestRun>[];
    LineHits? hits = {};
    for (final folder in ['', ..._testedPackages]) {
      try {
        final (run, own) = await _testPackage(folder);
        runs.add(run);
        hits = own == null || hits == null ? null : {...hits, ...own};
      } on StandardsError catch (e) {
        throw folder.isEmpty ? e : StandardsError('$folder: $e');
      }
    }
    _testRun = TestRun.merged(runs);
    _hits = hits;
    return hits == null ? null : totalCoverage(hits);
  }

  /// Runs every test of one package, plus one that loads all of its `lib/`. The
  /// paths in the result start at the root of the repository.
  Future<(TestRun, LineHits?)> _testPackage(String folder) async {
    final pubspec = repo.read('${folder}pubspec.yaml') ?? '';
    if (!RegExp(r'^\s+flutter_test:', multiLine: true).hasMatch(pubspec)) {
      throw StandardsError(
        'Add flutter_test (sdk: flutter) to dev_dependencies. A package without '
        'Flutter code needs it too.',
      );
    }
    final name = RegExp(
      r'^name:\s*(\S+)',
      multiLine: true,
    ).firstMatch(pubspec)?[1];
    const loader = '$_work/load_all_test.dart';
    const json = '$_work/tests.json';
    const lcov = '$_work/lcov.info';
    repo.file('$folder$loader')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        loaderSource(name!, {
          for (final path in repo.files)
            if (repo.packageOf(path) == folder)
              if (repo.inPackage(path) case final own when isLibCode(own))
                own: repo.read(path)!,
        }),
      );
    for (final old in ['$folder$json', '$folder$lcov']) {
      if (repo.file(old).existsSync()) repo.file(old).deleteSync();
    }
    // A container with little memory needs a limit.
    final concurrency = Platform.environment['FLUTTER_TEST_CONCURRENCY'] ?? '';
    final output = await _exec(
      'flutter',
      [
        'test',
        if (concurrency.isNotEmpty) '--concurrency=$concurrency',
        '--coverage',
        '--coverage-path=$lcov',
        '--file-reporter=json:$json',
        'test',
        loader,
      ],
      folder: folder,
      allowFailure: true,
    );
    repo.file('build/preflight/test_output.log')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        output,
        mode: folder.isEmpty ? FileMode.write : FileMode.append,
      );
    final report = repo.read('$folder$json');
    if (report == null) throw StandardsError('No test ran.\n$output');
    final coverage = repo.read('$folder$lcov');
    return (
      TestRun.parse(report, repo.root, loader: '$folder$loader'),
      coverage == null
          ? null
          : {
              for (final MapEntry(key: path, value: lines) in parseLcov(
                coverage,
              ).entries)
                '$folder$path': lines,
            },
    );
  }

  Future<String> _coverage() async {
    final hits = _hits;
    if (hits == null) throw StandardsError('The tests wrote no coverage.');
    final total = totalCoverage(hits);
    final baseline = readBaseline(repo).coverage;
    final change = ChangedCoverage.of(hits, repo.changedLines);
    facts['coverage'] =
        '${change.percent}% of ${change.total} changed lines, $total% in total '
        '(baseline ${baseline ?? 'not recorded'})';
    final problems = [
      // Runs differ by a few lines when a test depends on timing.
      if (baseline != null && total < baseline - 0.1)
        'Total coverage fell from $baseline% to $total%.',
      if (!change.ok) ...[
        '${change.percent}% of the changed lines are tested; ${ChangedCoverage.required}% are required. Not tested:',
        for (final MapEntry(key: path, value: lines) in change.missed.entries)
          '  $path: ${lines.join(', ')}',
      ],
    ];
    if (problems.isNotEmpty) _fail(problems);
    return '${facts['coverage']}';
  }

  Future<String> _regression() async {
    final tagged = [
      for (final path in repo.files)
        if (repo.inPackage(path).startsWith('test/') &&
            path.endsWith('_test.dart') &&
            hasRegressionTag(repo.read(path)!))
          path,
    ];
    final ran = {for (final t in _testRun!.passed) t.split('::').first};
    if (!tagged.any(ran.contains)) {
      throw StandardsError(
        "No passing test is tagged 'regression'. Tag the tests that protect "
        "behaviour which must not break: @Tags(['regression']).",
      );
    }
    final subjects = repo
        .git(['log', '--format=%s', '${repo.mergeBase}..HEAD'])
        .split('\n');
    final touched = tagged
        .where((path) => repo.changed.containsKey(path) && ran.contains(path))
        .toList();
    if (repo.changed.keys.map(repo.inPackage).any(isLibCode) &&
        isFix(currentBranch(repo), subjects) &&
        touched.isEmpty) {
      throw StandardsError(
        'This is a bug fix. Add a test tagged regression that fails without it.',
      );
    }
    return '${tagged.length} files, ${touched.length} new or changed';
  }

  Future<String> _screens() async {
    final classes = ChangedScreens.of(repo).classes;
    final translated = {
      for (final path in languageFiles(repo)) languageOf(path)!,
    };
    facts['screens'] = classes.toList();
    facts['goldens'] = [
      for (final path in repo.changed.keys)
        if (path.startsWith('test/') &&
            path.contains('goldens/') &&
            path.endsWith('.png'))
          path,
    ];
    final problems = [
      for (final screen in classes)
        ...checkScreenRecord(
          screen,
          repo.read('$_work/screens/$screen.json'),
          languages: translated.isEmpty ? {'ar', 'en'} : translated,
          goldensExpected: Platform.isMacOS,
        ),
    ];
    if (problems.isNotEmpty) _fail(problems);
    final compared = Platform.isMacOS
        ? ''
        : ', goldens not compared (not macOS)';
    return '${classes.length} changed screens$compared';
  }

  Future<String> _audit() async {
    final asked = <String>{};
    final open = <String>[];
    final accepted = <String>{};
    for (final folder in _packageFolders) {
      final packages = parseHostedPackages(
        await _exec('dart', ['pub', 'deps', '--json'], folder: folder),
      )..removeWhere((name, version) => !asked.add('$name $version'));
      final result = applyAcceptedRisks(
        [
          if (!skipOsv) ...await queryOsv(packages),
          ...await queryPubDev(packages),
        ],
        repo.read(risksPath),
        DateTime.now(),
      );
      open.addAll([
        for (final risk in result.open)
          folder.isEmpty ? risk : '$folder: $risk',
      ]);
      accepted.addAll(result.accepted);
    }
    if (open.isNotEmpty) _fail(open);
    return [
      '${asked.length} packages',
      if (accepted.isEmpty) 'no findings',
      if (accepted.isNotEmpty) 'accepted: ${accepted.join('; ')}',
    ].join(', ');
  }
}

Baseline readBaseline(Repo repo) => switch (repo.read(baselinePath)) {
  final text? => Baseline.parse(text),
  null => Baseline(issues: {}, coverage: null),
};

/// Files that let a problem through and that this change touches, each with the
/// number of lines that are new. A line that only moved counts as no new line,
/// but the file is still named.
List<(String, int)> changedExceptions(Repo repo) {
  final result = <(String, int)>[];
  for (final path in [allowlistPath, risksPath, knownFailuresPath]) {
    final now = _entries(repo.read(path));
    final before = _entries(repo.atBase(path));
    if (now.join('\n') == before.join('\n')) continue;
    result.add((path, now.where((line) => !before.remove(line)).length));
  }
  return result;
}

List<String> _entries(String? text) => [
  for (final line in const LineSplitter().convert(text ?? ''))
    if (line.trim() case final entry
        when entry.contains(RegExp('[A-Za-z0-9]')) && !entry.startsWith('#'))
      entry,
];

String currentBranch(Repo repo) =>
    switch (Platform.environment['GITHUB_HEAD_REF']) {
      final branch? when branch.isNotEmpty => branch,
      _ => repo.git(['rev-parse', '--abbrev-ref', 'HEAD']).trim(),
    };

Future<String> installedFlutter(String root) async {
  final result = await Process.run('flutter', [
    '--version',
    '--machine',
  ], workingDirectory: root);
  final text = result.stdout as String;
  final json = jsonDecode(text.substring(text.indexOf('{')));
  return (json as Map<String, dynamic>)['frameworkVersion'] as String;
}

/// A line break or a bar would break the table of the report.
String tableCell(String text) =>
    text.trim().replaceAll('|', r'\|').replaceAll(RegExp(r'\s*\n\s*'), ' ');

/// Written when every secret is in a file that the branch did not change, so
/// that a push tells the server nothing new.
const onlyOldSecrets =
    '- **Old secrets:** this branch did not change the files that contain them';

final _harmlessSetting = RegExp(
  r'^\s*(#.*)?$|^tags:\s*$|^ +[\w-]+:\s*$|^ *(timeout|concurrency): *[\w.]+ *$',
);

/// The lines of [now], a changed `dart_test.yaml`, that are not known to be
/// harmless. YAML has many ways to write a setting, so all others are refused.
List<String> unsafeTestSettings(String now, String before) {
  if (now.trim() == before.trim()) return [];
  // A line in the middle could move an old setting to another tag.
  final start = before.trimRight();
  final added = now.startsWith('$start\n') ? now.substring(start.length) : now;
  return [
    for (final line in const LineSplitter().convert(added))
      if (!_harmlessSetting.hasMatch(line)) line.trim(),
  ];
}

/// [source] without the values that an obfuscated env file changes on every
/// build, and without spaces, because long lists wrap in another place.
String withoutNumbers(String source) => source
    .replaceAll(RegExp(r'\s'), '')
    .replaceAll(RegExp(r'(?<![\w.])\d+(,\d+)*,?(?![\w.])'), '0');
