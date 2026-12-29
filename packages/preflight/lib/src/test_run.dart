import 'dart:convert';

import 'repo.dart';

/// One run of `flutter test`, read from its JSON report. A test is named
/// `<file>::<test name>`, as in `tool/preflight/known_failing_tests.txt`.
class TestRun {
  TestRun._(this.passed, this.failed, this.skipped, this.loaded);

  /// Throws when the report cannot be trusted: the run stopped early, had no
  /// tests, or failed without naming a test. Passing tests of the file [loader]
  /// do not count: preflight adds that file itself.
  factory TestRun.parse(String report, String root, {String? loader}) {
    final suites = <int, String>{};
    final names = <int, String>{};
    final running = <int>{};
    final results = <int, ({String result, bool skipped, bool hidden})>{};
    final failedLate = <int>{};
    bool? success;
    var done = false;

    for (final line in const LineSplitter().convert(report)) {
      if (!line.startsWith('{')) continue;
      final Map<String, dynamic> event;
      try {
        event = jsonDecode(line) as Map<String, dynamic>;
      } on FormatException {
        continue; // A line cut off by a crash; the missing "done" is caught.
      }
      switch (event['type']) {
        case 'suite':
          final suite = event['suite'] as Map<String, dynamic>;
          suites[suite['id'] as int] = (suite['path'] as String? ?? '')
              .replaceFirst('$root/', '');
        case 'testStart':
          final test = event['test'] as Map<String, dynamic>;
          final id = test['id'] as int;
          final name = (test['name'] as String).replaceAll('$root/', '');
          names[id] = '${suites[test['suiteID']] ?? ''}::$name';
          running.add(id);
        case 'testDone':
          final id = event['testID'] as int;
          running.remove(id);
          results[id] = (
            result: event['result'] as String,
            skipped: event['skipped'] == true,
            hidden: event['hidden'] == true,
          );
        case 'error':
          // An error after the test finished: its own result still says
          // success. An earlier one may belong to a retry that later passed.
          final id = event['testID'] as int;
          if (results.containsKey(id)) failedLate.add(id);
        case 'done':
          done = true;
          success = event['success'] as bool?;
      }
    }

    if (!done || success == null || running.isNotEmpty) {
      final open = running.map((id) => names[id]).take(5).join(', ');
      throw StandardsError(
        'The test run stopped before the end.'
        '${open.isEmpty ? '' : ' Not finished: $open'}',
      );
    }
    final passed = <String>{};
    final failed = <String>{};
    final skipped = <String>{};
    final loaded = <String>{};
    results.forEach((id, r) {
      final name = names[id] ?? '::';
      if (r.hidden && r.result == 'success' && name.contains('::loading ')) {
        loaded.add(name);
      }
      if (r.result != 'success' || failedLate.contains(id)) {
        failed.add(name);
      } else if (r.skipped) {
        skipped.add(name);
      } else if (!r.hidden && !name.startsWith('$loader::')) {
        passed.add(name);
      }
    });
    if (passed.isEmpty && failed.isEmpty) {
      throw StandardsError('No test ran.');
    }
    if (!success && failed.isEmpty) {
      throw StandardsError('The test run failed without naming a test.');
    }
    return TestRun._(
      passed.difference(failed),
      failed,
      skipped,
      loaded.difference(failed),
    );
  }

  /// One result for the runs of several packages.
  TestRun.merged(List<TestRun> runs)
    : this._(
        {for (final run in runs) ...run.passed},
        {for (final run in runs) ...run.failed},
        {for (final run in runs) ...run.skipped},
        {for (final run in runs) ...run.loaded},
      );

  final Set<String> passed;
  final Set<String> failed;
  final Set<String> skipped;

  /// `<file>::loading <file>` for every test file that loaded.
  final Set<String> loaded;
}

/// One test name per line; lines that start with `#` are comments.
Set<String> parseKnownFailures(String? text) => {
  for (final line in const LineSplitter().convert(text ?? ''))
    if (line.trim().isNotEmpty && !line.trimLeft().startsWith('#')) line.trim(),
};

final _regressionTag = RegExp(
  r'''(@Tags\(\s*(const\s*)?|\btags:\s*)(\[[^\]]*)?['"]regression['"]''',
);

final _comment = RegExp(r'^\s*//.*$', multiLine: true);

bool hasRegressionTag(String source) =>
    _regressionTag.hasMatch(source.replaceAll(_comment, ''));

final _fixCommit = RegExp(
  r'^(hot|bug)?fix(\([^)]*\))?!?:',
  caseSensitive: false,
);
final _fixBranch = RegExp(r'(^|/)(hot|bug)?fix([/-]|$)', caseSensitive: false);

/// A bug fix, by its branch name or by one of its commit subjects.
bool isFix(String branch, Iterable<String> subjects) =>
    _fixBranch.hasMatch(branch) || subjects.any(_fixCommit.hasMatch);
