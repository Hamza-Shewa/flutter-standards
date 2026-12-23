import 'dart:convert';

import 'repo.dart';

/// Hits per line and file, from an lcov report.
typedef LineHits = Map<String, Map<int, int>>;

LineHits parseLcov(String text) {
  final result = <String, Map<int, int>>{};
  var lines = <int, int>{};
  for (final line in const LineSplitter().convert(text)) {
    if (line.startsWith('SF:')) {
      final path = line.substring(3).replaceAll(r'\', '/');
      lines = result.putIfAbsent(path, () => {});
    } else if (line.startsWith('DA:')) {
      final parts = line.substring(3).split(',');
      final number = int.parse(parts[0]);
      lines[number] = (lines[number] ?? 0) + int.parse(parts[1]);
    }
  }
  return result..removeWhere((path, _) => !isLibCode(path));
}

/// Percent of lines that ran, rounded down to one decimal.
double totalCoverage(LineHits hits) {
  final all = hits.values.expand((lines) => lines.values);
  if (all.isEmpty) return 0;
  return (all.where((n) => n > 0).length * 1000 / all.length).floor() / 10;
}

class ChangedCoverage {
  ChangedCoverage(this.covered, this.missed);

  factory ChangedCoverage.of(LineHits hits, Map<String, Set<int>> changed) {
    var covered = 0;
    final missed = <String, List<int>>{};
    changed.forEach((path, lines) {
      final file = hits[path];
      if (file == null) return;
      for (final line in lines.toList()..sort()) {
        final count = file[line];
        if (count == null) continue; // Not a line that can run.
        if (count > 0) {
          covered++;
        } else {
          missed.putIfAbsent(path, () => []).add(line);
        }
      }
    });
    return ChangedCoverage(covered, missed);
  }

  static const required = 80;

  final int covered;
  final Map<String, List<int>> missed;

  int get total =>
      covered + missed.values.fold(0, (sum, lines) => sum + lines.length);
  bool get ok => covered * 100 >= total * required;
  int get percent => total == 0 ? 100 : covered * 100 ~/ total;
}

final _partOf = RegExp(r'^\s*part\s+of\s', multiLine: true);
final _webOnly = RegExp(
  r'''^\s*import\s+['"](dart:(html|js|js_util|js_interop|ui_web)|package:web/)''',
  multiLine: true,
);

/// A test file that imports all of `lib/`. Without it, a file that no test
/// loads is missing from the coverage report instead of counting as 0%.
String loaderSource(String package, Map<String, String> libSources) {
  final paths = [
    for (final MapEntry(key: path, value: source) in libSources.entries)
      if (!_partOf.hasMatch(source) && !_webOnly.hasMatch(source)) path,
  ]..sort();
  return [
    '// ignore_for_file: unused_import',
    "import 'package:flutter_test/flutter_test.dart';",
    for (final (i, path) in paths.indexed)
      "import 'package:$package/${path.substring(4)}' as f$i;",
    '',
    "void main() => test('all of lib/ compiles', () {});",
    '',
  ].join('\n');
}
