import 'dart:convert';

import 'repo.dart';

/// `<file>: <key>` for every key that the same file of another language has.
/// Files that differ only in their language belong together: `home_ar.json` and
/// `home_en.json`.
Set<String> missingTranslations(Map<String, String?> files) {
  final modules = <String, Map<String, String?>>{};
  files.forEach((path, text) {
    final match = _languageFile.firstMatch(path)!;
    final module = path.replaceRange(match.start, null, '${match[1]}*');
    (modules[module] ??= {})[path] = text;
  });
  return {for (final module in modules.values) ..._missingIn(module)};
}

Set<String> _missingIn(Map<String, String?> files) {
  final keys = {
    for (final MapEntry(key: path, value: text) in files.entries)
      if (text != null)
        path: _keys(jsonDecode(text) as Map<String, dynamic>, '').toSet(),
  };
  final all = keys.values.expand((k) => k).toSet();
  return {
    for (final MapEntry(key: path, value: own) in keys.entries)
      for (final key in all.difference(own)) '$path: $key',
  };
}

Iterable<String> _keys(Map<String, dynamic> json, String prefix) sync* {
  for (final MapEntry(:key, :value) in json.entries) {
    if (key.startsWith('@')) continue; // ARB metadata.
    if (value is Map<String, dynamic>) {
      yield* _keys(value, '$prefix$key.');
    } else if ('$value'.trim().isNotEmpty) {
      yield '$prefix$key';
    }
  }
}

final _languageFile = RegExp(
  r'(^|[_/-])([a-z]{2}|fil|ckb)([_-][A-Z][a-z]{3})?([_-][A-Z]{2})?\.(json|arb)$',
);

/// The language code of a translation file, or null when it is not one.
String? languageOf(String path) => _languageFile.firstMatch(path)?[2];

List<String> languageFiles(Repo repo) => [
  for (final path in repo.files)
    if (repo.config!.languages case final folder?
        when path.startsWith('$folder/') && languageOf(path) != null)
      path,
];

/// Keys that are missing now and were not missing on the base branch.
List<String> newMissingTranslations(Repo repo) {
  final paths = languageFiles(repo);
  final now = missingTranslations({for (final p in paths) p: repo.read(p)});
  final before = missingTranslations({
    for (final p in paths) p: repo.atBase(p),
  });
  return now.difference(before).toList()..sort();
}
