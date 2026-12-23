import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

Uint8List roboto([String style = 'Regular']) => _sdkFont('Roboto-$style.ttf');

Uint8List materialIcons() => _sdkFont('MaterialIcons-Regular.otf');

Uint8List _sdkFont(String file) => File(
  '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/'
  'material_fonts/$file',
).readAsBytesSync();

/// Arial has Arabic letters, and every Mac has it. No other system does.
final arial = File('/System/Library/Fonts/Supplemental/Arial.ttf');

/// A copy of [font] without Latin letters, digits and basic punctuation, as
/// many Arabic fonts are.
Uint8List withoutAscii(Uint8List font) {
  final copy = Uint8List.fromList(font);
  final data = ByteData.sublistView(copy);
  final cmap = _table(copy, 'cmap');
  for (var i = 0; i < data.getUint16(cmap + 2); i++) {
    final table = cmap + data.getUint32(cmap + 8 + 8 * i);
    if (data.getUint16(table) != 4) {
      data.setUint16(cmap + 4 + 8 * i, 1); // Not a Unicode table any more.
      continue;
    }
    final size = data.getUint16(table + 6);
    for (var s = 0; s < size; s += 2) {
      final startAt = table + 16 + size + s;
      if (data.getUint16(startAt) != 0x20) continue;
      // Leave only the last character, and give it no glyph.
      final end = data.getUint16(table + 14 + s);
      data
        ..setUint16(startAt, end)
        ..setUint16(startAt + size, -end)
        ..setUint16(startAt + 2 * size, 0);
    }
  }
  return copy;
}

/// A copy of [font] whose own glyphs are drawn 2048 / [unitsPerEm] as large.
Uint8List withUnitsPerEm(Uint8List font, int unitsPerEm) {
  final copy = Uint8List.fromList(font);
  ByteData.sublistView(copy).setUint16(_table(copy, 'head') + 18, unitsPerEm);
  return copy;
}

/// A copy of [font] in which the table [tag] cannot be found.
Uint8List withTableRenamed(Uint8List font, String tag, String renamed) {
  final copy = Uint8List.fromList(font);
  for (var at = 12; ; at += 16) {
    if (String.fromCharCodes(copy, at, at + 4) == tag) {
      return copy..setAll(at, renamed.codeUnits);
    }
  }
}

/// A copy of [font] whose character tables are marked as symbols.
Uint8List withSymbolCharacters(Uint8List font) {
  final copy = Uint8List.fromList(font);
  final data = ByteData.sublistView(copy);
  final cmap = _table(copy, 'cmap');
  for (var i = 0; i < data.getUint16(cmap + 2); i++) {
    data
      ..setUint16(cmap + 4 + 8 * i, 3)
      ..setUint16(cmap + 6 + 8 * i, 0);
  }
  return copy;
}

int _table(Uint8List font, String tag) {
  final data = ByteData.sublistView(font);
  for (var at = 12; ; at += 16) {
    if (String.fromCharCodes(font, at, at + 4) == tag) {
      return data.getUint32(at + 8);
    }
  }
}

Future<void> loadFont(String family, Uint8List bytes) => (FontLoader(
  family,
)..addFont(Future.value(ByteData.sublistView(bytes)))).load();

TextPainter _layout(String text, String family) => TextPainter(
  text: TextSpan(
    text: text,
    style: TextStyle(
      fontFamily: family,
      fontSize: 40,
      color: const Color(0xff000000),
    ),
  ),
  textDirection: TextDirection.ltr,
)..layout();

double widthOf(String text, String family) {
  final painter = _layout(text, family);
  final width = painter.width;
  painter.dispose();
  return width;
}

/// The coverage of each pixel of [text], drawn on one baseline.
Future<List<int>> pixelsOf(String text, String family) async {
  final painter = _layout(text, family);
  final recorder = ui.PictureRecorder();
  final baseline = painter.computeDistanceToActualBaseline(
    TextBaseline.alphabetic,
  );
  painter.paint(Canvas(recorder), Offset(0, 60 - baseline));
  painter.dispose();
  final picture = recorder.endRecording();
  final image = await picture.toImage(400, 80);
  final bytes = (await image.toByteData())!;
  picture.dispose();
  image.dispose();
  return [for (var i = 3; i < bytes.lengthInBytes; i += 4) bytes.getUint8(i)];
}
