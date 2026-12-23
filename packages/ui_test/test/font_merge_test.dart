import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_standards_ui_test/src/font_merge.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fonts_for_tests.dart';

// Simple glyphs, and in the last two letters glyphs made of other glyphs.
const _text = 'Hn 0123 ;i';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final cut = withoutAscii(roboto());
    await loadFont('Whole', roboto());
    await loadFont('Cut', cut);
    await loadFont('Filled', fillMissingGlyphs(cut, (_) => roboto()));
    await loadFont(
      'Resized',
      fillMissingGlyphs(withUnitsPerEm(cut, 1000), (_) => roboto()),
    );
  });

  test('missing characters look exactly as in the filler font', () async {
    final whole = await pixelsOf(_text, 'Whole');
    expect(await pixelsOf(_text, 'Cut'), isNot(whole), reason: 'boxes');
    expect(await pixelsOf(_text, 'Filled'), whole);
    expect(widthOf(_text, 'Filled'), widthOf(_text, 'Whole'));
  });

  test('missing characters are resized to the units of the font', () async {
    expect(widthOf(_text, 'Resized'), closeTo(widthOf(_text, 'Whole'), 0.5));
    final whole = await pixelsOf(_text, 'Whole');
    final resized = await pixelsOf(_text, 'Resized');
    // Rounding to other units moves an edge by a part of a pixel, not more.
    for (var i = 0; i < whole.length; i++) {
      expect(resized[i], closeTo(whole[i], 127), reason: 'pixel $i');
    }
  });

  test('characters that the font has are kept', () async {
    // Not in ASCII, so still there after the cut, and drawn twice as large.
    expect(
      widthOf('éß', 'Resized'),
      closeTo(widthOf('éß', 'Whole') * 2.048, 0.5),
    );
    expect(await pixelsOf('éß', 'Filled'), await pixelsOf('éß', 'Whole'));
  });

  test('a variable font can be filled', () async {
    final hebrew = File('/System/Library/Fonts/SFHebrew.ttf');
    final font = hebrew.readAsBytesSync();
    await loadFont('Variable', fillMissingGlyphs(font, (_) => roboto()));
    await loadFont('Hebrew', font);

    expect(
      await pixelsOf('שלום', 'Variable'),
      await pixelsOf('שלום', 'Hebrew'),
    );
    final whole = await pixelsOf('Hn', 'Whole');
    final filled = await pixelsOf('Hn', 'Variable');
    for (var i = 0; i < whole.length; i++) {
      expect(filled[i], closeTo(whole[i], 127), reason: 'pixel $i');
    }
  }, skip: Platform.isMacOS ? false : 'It needs a font that only macOS has.');

  test('the filler gets the weight of the font', () {
    final weights = <int>[];
    Uint8List filler(int weight) {
      weights.add(weight);
      return roboto();
    }

    fillMissingGlyphs(withoutAscii(roboto()), filler);
    fillMissingGlyphs(withoutAscii(roboto('Bold')), filler);
    expect(weights, [400, 700]);
  });

  test('a font with all of ASCII is not changed', () {
    final font = roboto();
    expect(
      fillMissingGlyphs(font, (_) => fail('No filler is needed.')),
      same(font),
    );
  });

  test('a font without outlines or without Unicode is not changed', () {
    for (final (tag, renamed) in [('glyf', 'CBDT'), ('cmap', null)]) {
      final font = renamed == null
          ? withSymbolCharacters(roboto())
          : withTableRenamed(withoutAscii(roboto()), tag, renamed);
      expect(fillMissingGlyphs(font, (_) => roboto()), same(font), reason: tag);
    }
  });

  test('a font without TrueType outlines is not changed', () {
    final font = Uint8List.fromList('OTTO and the rest'.codeUnits);
    expect(
      fillMissingGlyphs(font, (_) => fail('It cannot be filled.')),
      same(font),
    );
  });
}
