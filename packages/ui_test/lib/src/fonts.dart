import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'font_merge.dart';

bool _loaded = false;

/// The characters that each font loaded by [loadAppFonts] can draw.
final appFontCharacters = <String, Set<int>>{};

/// Loads every font the app declares, so text is readable in golden images.
///
/// A test has no system fonts to fall back on, so a letter that the app's font
/// lacks would be drawn as a box. Such letters are taken from the Roboto fonts
/// that every Flutter SDK contains, and added to a copy of the app's font in
/// memory. This works for any text, with no change in the app.
///
/// Call it in `setUpAll`. `testScreen` already does.
Future<void> loadAppFonts() async {
  if (_loaded) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  final fonts = <String, List<Uint8List>>{};
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final files = [
      for (final font in (entry['fonts'] as List).cast<Map<String, dynamic>>())
        fillMissingGlyphs(
          Uint8List.sublistView(await rootBundle.load(font['asset'] as String)),
          (weight) => _roboto(_nearestWeight(weight)),
        ),
    ];
    final family = entry['family'] as String;
    fonts[family] = files;
    // A package asks for its own fonts under this name, but in its own tests
    // they are declared without the prefix.
    if (!family.startsWith('packages/')) {
      fonts['packages/${_packageName()}/$family'] = files;
    }
  }
  // The families that Material and Cupertino themes use by default.
  for (final family in [
    'Roboto',
    'CupertinoSystemText',
    'CupertinoSystemDisplay',
  ]) {
    fonts[family] ??= [for (final weight in _weights.keys) _roboto(weight)];
  }

  for (final MapEntry(key: family, value: files) in fonts.entries) {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(Future.value(ByteData.sublistView(file)));
    }
    appFontCharacters[family] = {for (final f in files) ...charactersOf(f)};
    await loader.load();
  }
  _loaded = true;
}

const _weights = {
  100: 'Thin',
  300: 'Light',
  400: 'Regular',
  500: 'Medium',
  700: 'Bold',
  900: 'Black',
};

int _nearestWeight(int weight) => _weights.keys.reduce(
  (a, b) => (b - weight).abs() < (a - weight).abs() ? b : a,
);

Uint8List _roboto(int weight) {
  // `flutter test` always sets FLUTTER_ROOT.
  final file = File(
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/'
    'material_fonts/Roboto-${_weights[weight]}.ttf',
  );
  if (!file.existsSync()) {
    fail('${file.path} is missing. Run `flutter precache`.');
  }
  return file.readAsBytesSync();
}

String? _packageName() => RegExp(
  r'^name:\s*(\w+)',
  multiLine: true,
).firstMatch(File('pubspec.yaml').readAsStringSync())?[1];
