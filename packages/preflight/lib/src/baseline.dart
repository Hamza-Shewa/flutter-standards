import 'dart:convert';
import 'dart:math' as math;

const baselinePath = 'tool/standards/baseline.json';

/// Issues per file and rule: `{'lib/a.dart': {'avoid_print': 2}}`.
typedef IssueCounts = Map<String, Map<String, int>>;

/// What was already wrong when a repository adopted the standard.
class Baseline {
  Baseline({required this.issues, required this.coverage});

  factory Baseline.parse(String text) {
    final json = jsonDecode(text) as Map<String, dynamic>;
    return Baseline(
      issues: {
        for (final e in (json['issues'] as Map<String, dynamic>).entries)
          e.key: (e.value as Map<String, dynamic>).cast<String, int>(),
      },
      coverage: (json['coverage'] as num?)?.toDouble(),
    );
  }

  final IssueCounts issues;

  /// Line coverage in percent, or null when it was never measured.
  final double? coverage;

  int get issueCount =>
      issues.values.expand((codes) => codes.values).fold(0, (a, b) => a + b);

  String encode() {
    final sorted = {
      for (final path in issues.keys.toList()..sort())
        if (issues[path]!.isNotEmpty)
          path: {
            for (final code in issues[path]!.keys.toList()..sort())
              code: issues[path]![code],
          },
    };
    final json = const JsonEncoder.withIndent('  ').convert({
      '_comment':
          'Written by "tool/standards.sh baseline". Old issues only: it can shrink, never grow.',
      'coverage': coverage,
      'issues': sorted,
    });
    return '$json\n';
  }

  /// This baseline under the names that renamed files have now.
  Baseline renamed(Map<String, String?> changed) {
    final result = {...issues};
    changed.forEach((now, before) {
      if (before == null || before == now) return;
      final moved = result.remove(before);
      if (moved != null) result[now] = moved;
    });
    return Baseline(issues: result, coverage: coverage);
  }

  /// Every entry of this baseline that allows more than [older] did.
  List<String> growthSince(Baseline older) => [
    for (final MapEntry(key: path, value: codes) in issues.entries)
      for (final MapEntry(key: code, value: count) in codes.entries)
        if (count > (older.issues[path]?[code] ?? 0))
          '$path: $code ${older.issues[path]?[code] ?? 0} -> $count',
    if (older.coverage != null && (coverage ?? 0) < older.coverage!)
      'coverage: ${older.coverage} -> $coverage',
  ];

  /// The strictest mix of this baseline and what was measured now.
  Baseline shrunkTo(IssueCounts now, double? nowCoverage) => Baseline(
    issues: {
      for (final MapEntry(key: path, value: codes) in issues.entries)
        if (now.containsKey(path))
          path: {
            for (final MapEntry(key: code, value: count) in codes.entries)
              if ((now[path]![code] ?? 0) > 0)
                code: math.min(count, now[path]![code]!),
          },
    },
    coverage: nowCoverage == null
        ? coverage
        : math.max(coverage ?? 0, nowCoverage),
  );
}
