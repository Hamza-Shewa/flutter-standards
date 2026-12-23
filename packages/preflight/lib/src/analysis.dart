import 'dart:convert';

import 'baseline.dart';
import 'repo.dart';

class Issue {
  Issue(this.path, this.line, this.code, this.severity, this.message);

  final String path;
  final int line;
  final String code;
  final String severity;
  final String message;

  bool get isError => severity == 'ERROR';

  @override
  String toString() => '$path:$line $code: $message';
}

/// Reads `dart analyze --format=json`, with its error output before the JSON.
/// When a rule crashes, the exit code is 0 and the JSON is only partial; the
/// error output is the one sign of it.
List<Issue> parseAnalysis(String output, String root) {
  if (output.contains('unexpected error was encountered')) {
    throw StandardsError('dart analyze crashed:\n${output.trim()}');
  }
  final start = output.lastIndexOf('{"version"');
  if (start < 0) {
    throw StandardsError('dart analyze gave no result:\n${output.trim()}');
  }
  final json = jsonDecode(output.substring(start)) as Map<String, dynamic>;
  final issues = <Issue>[];
  for (final d in (json['diagnostics'] as List).cast<Map<String, dynamic>>()) {
    final location = d['location'] as Map<String, dynamic>;
    final file = location['file'] as String;
    final start = (location['range'] as Map)['start'] as Map;
    issues.add(
      Issue(
        file.startsWith('$root/') ? file.substring(root.length + 1) : file,
        start['line'] as int,
        d['code'] as String,
        d['severity'] as String,
        d['problemMessage'] as String,
      ),
    );
  }
  return issues;
}

/// Everything except errors, which no baseline may hide.
IssueCounts countIssues(Iterable<Issue> issues) {
  final result = <String, Map<String, int>>{};
  for (final issue in issues.where((i) => !i.isError)) {
    final codes = result.putIfAbsent(issue.path, () => {});
    codes[issue.code] = (codes[issue.code] ?? 0) + 1;
  }
  return result;
}

/// The issues of every file and rule that has more of them than [baseline].
List<Issue> newIssues(List<Issue> issues, Baseline baseline) {
  final counts = countIssues(issues);
  return [
    for (final i in issues)
      if (!i.isError &&
          counts[i.path]![i.code]! > (baseline.issues[i.path]?[i.code] ?? 0))
        i,
  ];
}

const _screenRules = {
  'hardcoded_text',
  'semantic_id_missing',
  'semantic_id_format',
  'semantic_id_customer_data',
};

/// Text and semantic ID issues, old ones too, in the files of changed screens.
List<Issue> screenIssues(List<Issue> issues, Set<String> screenFiles) => [
  for (final i in issues)
    if (_screenRules.contains(i.code) && screenFiles.contains(i.path)) i,
];

final _ignore = RegExp(
  r'//\s*(ignore(_for_file)?\s*:|coverage:ignore-(file|line|start))',
);
final _reason = RegExp(r'\bbecause\s+\S+');

/// New comments that switch off a lint rule or the coverage, and whether each one gives a reason.
List<(String, {bool hasReason})> newIgnores(Repo repo) => [
  for (final MapEntry(key: path, value: lines) in repo.changedLines.entries)
    if (path.endsWith('.dart') && !isGenerated(path))
      for (final (index, text)
          in const LineSplitter().convert(repo.read(path) ?? '').indexed)
        if (lines.contains(index + 1) && _ignore.hasMatch(text))
          (
            '$path:${index + 1} ${text.substring(text.indexOf(_ignore)).trim()}',
            hasReason: _reason.hasMatch(text),
          ),
];
