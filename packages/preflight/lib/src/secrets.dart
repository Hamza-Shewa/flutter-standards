import 'dart:convert';

/// What a line must not contain. The value itself is never printed.
final secretRules = <String, RegExp>{
  'private-key': RegExp('-----BEGIN [A-Z ]*PRIVATE KEY'),
  'aws-access-key': RegExp(r'\b(AKIA|ASIA)[0-9A-Z]{16}\b'),
  'google-api-key': RegExp(r'\bAIza[\w-]{35}(?![\w-])'),
  'github-token': RegExp(r'\bgh[pousr]_[A-Za-z0-9]{36,}\b'),
  'github-fine-grained-token': RegExp(r'\bgithub_pat_\w{60,}\b'),
  'gitlab-token': RegExp(r'\bgl(pat|dt|ptt|rt|cbt)-[\w-]{20,}'),
  'slack-token': RegExp(r'\bxox[abeprs]-[A-Za-z0-9-]{10,}'),
  'stripe-key': RegExp(r'\b[rs]k_live_[A-Za-z0-9]{16,}'),
  'sentry-dsn': RegExp(r'https://[0-9a-f]{32}(:[0-9a-f]{32})?@[\w.-]+/\d+'),
  'bearer-token': RegExp(
    r'''['"]Bearer\s+[\w-]{20,}\.[\w-]+\.?[\w.+/=-]*['"]''',
    caseSensitive: false,
  ),
  // https://user:password@host, but not a ${placeholder}.
  'password-in-url': RegExp(
    r'\bhttps?://[^\s/:@$<{"]+:[^\s/@$<{"]{6,}@[\w.-]+',
  ),
};

final _forbidden = RegExp(
  r'(^|/)([^/]*\.env|\.env\..+|\.envrc|key\.properties|google-services\.json|'
  r'GoogleService-Info\.plist|[^/]*env[^/]*\.(zip|tar|gz|7z)|'
  r'[^/]+\.(jks|keystore|p12|p8|pfx|pem|key|mobileprovision))$',
  caseSensitive: false,
);
final _template = RegExp(r'\.(example|sample|template)$', caseSensitive: false);

class SecretFinding {
  SecretFinding(this.path, this.line, this.rule);

  final String path;

  /// 0 when the file itself must not be in git.
  final int line;
  final String rule;

  @override
  String toString() => line == 0 ? '$path: $rule' : '$path:$line: $rule';
}

List<SecretFinding> scanForSecrets(String path, String? text) => [
  if (_forbidden.hasMatch(path) && !_template.hasMatch(path))
    SecretFinding(path, 0, 'forbidden-file'),
  if (text != null)
    for (final (i, line) in const LineSplitter().convert(text).indexed)
      for (final MapEntry(key: rule, value: pattern) in secretRules.entries)
        // A zero byte ends a word in a binary file, and is half of an ASCII
        // letter in UTF-16.
        if (pattern.hasMatch(line) ||
            line.contains('\x00') &&
                pattern.hasMatch(line.replaceAll('\x00', '')))
          SecretFinding(path, i + 1, rule),
];

/// One reviewed exception per line: `<path glob> [rule]  # reason`.
class SecretAllowance {
  SecretAllowance(this.source, this.path, this.rule);

  static List<SecretAllowance> parse(String? text) => [
    for (final line in const LineSplitter().convert(text ?? ''))
      if (line.split('#').first.trim() case final entry when entry.isNotEmpty)
        SecretAllowance(
          line.trim(),
          _glob(entry.split(RegExp(r'\s+')).first),
          entry.split(RegExp(r'\s+')).elementAtOrNull(1),
        ),
  ];

  static RegExp _glob(String glob) => RegExp(
    '^${RegExp.escape(glob).replaceAll(r'\*\*', '.*').replaceAllMapped(RegExp(r'\\\*'), (_) => '[^/]*')}\$',
  );

  final String source;
  final RegExp path;
  final String? rule;

  bool get hasReason =>
      source.contains('#') && source.split('#').last.trim().isNotEmpty;

  bool allows(SecretFinding f) =>
      path.hasMatch(f.path) && (rule == null || rule == f.rule);
}
