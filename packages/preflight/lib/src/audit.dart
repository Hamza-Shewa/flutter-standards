import 'dart:convert';
import 'dart:io';

import 'repo.dart';

class RiskFinding {
  RiskFinding(this.id, this.package, this.summary);

  /// A vulnerability id, or `advisory:`, `retracted:` or `discontinued:` and
  /// the package name.
  final String id;
  final String package;
  final String summary;

  @override
  String toString() => '$id ($package): $summary';
}

/// Reads `dart pub outdated --json --show-all`.
List<RiskFinding> parseOutdated(String json) {
  final findings = <RiskFinding>[];
  final packages = (jsonDecode(json) as Map<String, dynamic>)['packages'];
  for (final p in (packages as List).cast<Map<String, dynamic>>()) {
    final name = p['package'] as String;
    void add(String kind, String summary) =>
        findings.add(RiskFinding('$kind:$name', name, summary));
    if (p['isCurrentAffectedByAdvisory'] == true) {
      add('advisory', 'pub.dev lists a security advisory for this version.');
    }
    if (p['isCurrentRetracted'] == true) {
      add('retracted', 'The publisher withdrew this version.');
    }
    if (p['isDiscontinued'] == true) {
      final next = p['replacedBy'];
      add(
        'discontinued',
        'No longer maintained${next == null ? '' : '; replaced by $next'}.',
      );
    }
  }
  return findings;
}

/// Name and version of every resolved pub.dev package, from
/// `dart pub deps --json`. Git and path packages are not in the databases.
Map<String, String> parseHostedPackages(String json) => {
  for (final p
      in ((jsonDecode(json) as Map<String, dynamic>)['packages'] as List)
          .cast<Map<String, dynamic>>())
    if (p['source'] == 'hosted') p['name'] as String: p['version'] as String,
};

/// Asks osv.dev for known vulnerabilities.
Future<List<RiskFinding>> queryOsv(
  Map<String, String> packages, {
  String url = 'https://api.osv.dev/v1/querybatch',
}) async {
  if (packages.isEmpty) return [];
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final request = await client.postUrl(Uri.parse(url));
    request.headers.contentType = ContentType.json;
    request.write(
      jsonEncode({
        'queries': [
          for (final MapEntry(key: name, value: version) in packages.entries)
            {
              'package': {'name': name, 'ecosystem': 'Pub'},
              'version': version,
            },
        ],
      }),
    );
    final response = await request.close().timeout(const Duration(seconds: 60));
    final body = await utf8.decodeStream(response);
    if (response.statusCode != 200) {
      throw StandardsError('osv.dev answered ${response.statusCode}.');
    }
    return parseOsv(packages.keys.toList(), body);
  } on IOException catch (e) {
    throw StandardsError('osv.dev could not be reached: $e');
  } finally {
    client.close(force: true);
  }
}

List<RiskFinding> parseOsv(List<String> packages, String json) {
  final results = (jsonDecode(json) as Map<String, dynamic>)['results'] as List;
  if (results.length != packages.length) {
    throw StandardsError(
      'osv.dev answered for ${results.length} of ${packages.length} packages.',
    );
  }
  return [
    for (final (i, r) in results.cast<Map<String, dynamic>>().indexed)
      for (final v in (r['vulns'] as List? ?? []).cast<Map<String, dynamic>>())
        RiskFinding(v['id'] as String, packages[i], 'Known vulnerability.'),
  ];
}

/// Splits [findings] by `tool/security/accepted_risks.json`: a risk counts as
/// accepted when a named person approved it and its review date has not passed.
({List<String> open, List<String> accepted}) applyAcceptedRisks(
  List<RiskFinding> findings,
  String? register,
  DateTime today,
) {
  final entries = register == null
      ? const <Map<String, dynamic>>[]
      : ((jsonDecode(register) as Map<String, dynamic>)['accepted'] as List)
            .cast<Map<String, dynamic>>();
  final byId = {for (final e in entries) e['id'] as String: e};
  final open = <String>[];
  final accepted = <String>[];
  for (final f in findings) {
    final entry = byId[f.id];
    if (entry == null) {
      open.add('$f');
      continue;
    }
    final approver = (entry['approvedBy'] as String? ?? '').trim();
    final until = DateTime.tryParse(entry['reviewBy'] as String? ?? '');
    if (approver.isEmpty || approver.toUpperCase() == 'PENDING') {
      open.add('$f Waiting for approval.');
    } else if (until == null ||
        today.isAfter(until.add(const Duration(days: 1)))) {
      open.add('$f The approval ended on ${entry['reviewBy']}.');
    } else {
      accepted.add('${f.id}, approved by $approver until ${entry['reviewBy']}');
    }
  }
  return (open: open, accepted: accepted);
}
