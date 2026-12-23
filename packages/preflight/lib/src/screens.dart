import 'dart:convert';

import 'repo.dart';

final _screenClass = RegExp(
  r'^(?:final |base |sealed )*class\s+([A-Z]\w*(?:Page|Screen))'
  // Not Page itself, which is a route of the navigator.
  r'\s*(?:<[^{]*?>)?\s+extends\s+(?!Page\b)\w*(?:Widget|Page|Screen|View)\b',
  multiLine: true,
);
final _widgetClass = RegExp(
  r'^(?:final |base |sealed )*class\s+([A-Z]\w*)'
  r'\s*(?:<[^{]*?>)?\s+extends\s+\w*Widget\b',
  multiLine: true,
);
final _partOf = RegExp(
  r'''^\s*part\s+of\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

/// The screens a change touches, with the files that belong to them.
class ChangedScreens {
  ChangedScreens(this.classes, this.files);

  /// A screen is a widget named `...Page` or `...Screen`. In a `ui_package`
  /// every public widget is one. A change counts for a screen when it is in
  /// the screen's file, in a part of it, or in a folder below it.
  factory ChangedScreens.of(Repo repo) {
    final pattern = repo.config!.kind == 'ui_package'
        ? _widgetClass
        : _screenClass;
    List<String> declaredIn(String path) => [
      for (final m in pattern.allMatches(repo.read(path) ?? '')) m[1]!,
    ];

    final byFolder = <String, List<String>>{};
    for (final path in repo.files.where(isLibCode)) {
      if (declaredIn(path).isEmpty) continue;
      byFolder.putIfAbsent(_folder(path), () => []).add(path);
    }

    final classes = <String>{};
    final files = <String>{};
    for (final path in repo.changed.keys.where(isLibCode)) {
      var owners = declaredIn(path).isEmpty ? <String>[] : [path];
      if (owners.isEmpty) {
        final parent = _partOf.firstMatch(repo.read(path) ?? '')?[1];
        if (parent != null) {
          final resolved = parent.startsWith('package:')
              ? 'lib/${parent.substring(parent.indexOf('/') + 1)}'
              : Uri.parse(path).resolve(parent).path;
          if (declaredIn(resolved).isNotEmpty) owners = [resolved];
        }
      }
      for (
        var folder = _folder(path);
        owners.isEmpty && folder.contains('/');
        folder = _folder(folder)
      ) {
        owners = byFolder[folder] ?? [];
      }
      if (owners.isEmpty) continue;
      files.addAll([path, ...owners]);
      classes.addAll(owners.expand(declaredIn));
    }
    return ChangedScreens(classes, files);
  }

  final Set<String> classes;
  final Set<String> files;
}

String _folder(String path) =>
    path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';

/// Problems with the record that `testScreen` writes when [screen] passed.
List<String> checkScreenRecord(
  String screen,
  String? record, {
  required Set<String> languages,
  required bool goldensExpected,
}) {
  if (record == null) {
    return ['$screen: no testScreen test passed for it.'];
  }
  final json = jsonDecode(record) as Map<String, dynamic>;
  final tested = {
    for (final l in json['locales'] as List)
      (l as String).split(RegExp('[-_]')).first,
  };
  final missing = languages.difference(tested);
  return [
    if (missing.isNotEmpty) '$screen: not tested in ${missing.join(', ')}.',
    if ((json['sizes'] as List).length < 2)
      '$screen: test a normal and a small phone.',
    if (goldensExpected && json['goldensCompared'] != true)
      '$screen: its goldens were not compared.',
  ];
}
