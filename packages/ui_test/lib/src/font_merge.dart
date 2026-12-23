import 'dart:math';
import 'dart:typed_data';

/// Returns [font] with the characters it lacks added from another font, or
/// [font] itself when it has all of ASCII.
///
/// [fillerFor] gets the weight of [font] (400 is regular) and returns a
/// TrueType font to take the characters from. Characters that [font] has keep
/// their shape, and so do its line height and its Arabic shaping rules.
///
/// shortcut: only fonts with TrueType outlines can be extended. One with
/// PostScript outlines (most .otf files) is returned as it is. Extend this if
/// an app has such a font without Latin letters or digits.
Uint8List fillMissingGlyphs(
  Uint8List font,
  Uint8List Function(int weight) fillerFor,
) {
  const trueType = 0x00010000;
  if (ByteData.sublistView(font).getUint32(0) != trueType) return font;
  final base = _Font(font);
  final chars = base.readCharacters();
  // A font of symbols, or of bitmaps such as emoji.
  if (chars.isEmpty || !base.tables.containsKey('glyf')) return font;
  final hasAscii = Iterable<int>.generate(
    0x7f - 0x20,
    (i) => 0x20 + i,
  ).every(chars.containsKey);
  if (hasAscii) return font;

  final weight = base.tables['OS/2']?.getUint16(4) ?? 400;
  final filler = _Font(fillerFor(weight));
  final first = base.glyphCount;
  final total = first + filler.glyphCount;
  if (total > 0xffff) return font;
  final scale = base.unitsPerEm / filler.unitsPerEm;

  final glyphs = [
    for (var i = 0; i < first; i++) base.glyph(i),
    for (var i = 0; i < filler.glyphCount; i++)
      _moveGlyph(filler.glyph(i), scale, first),
  ];
  final outlines = _Bytes();
  final offsets = _Bytes()..u32(0);
  for (final glyph in glyphs) {
    outlines
      ..data(glyph)
      ..align();
    offsets.u32(outlines.length);
  }

  final metrics = _Bytes();
  for (var i = 0; i < first; i++) {
    final (advance, bearing) = base.metrics(i);
    metrics
      ..u16(advance)
      ..u16(bearing);
  }
  for (var i = 0; i < filler.glyphCount; i++) {
    final (advance, bearing) = filler.metrics(i);
    metrics
      ..u16((advance * scale).round())
      ..u16((bearing * scale).round());
  }

  for (final MapEntry(key: char, value: glyph)
      in filler.readCharacters().entries) {
    chars.putIfAbsent(char, () => first + glyph);
  }

  final head = _copy(base.tables['head']!)..setUint16(50, 1); // Long offsets.
  final hhea = _copy(base.tables['hhea']!)..setUint16(34, total);
  final maxp = _copy(base.tables['maxp']!)..setUint16(4, total);
  final fillerMaxp = filler.tables['maxp']!;
  // Points and contours of a glyph, and parts and depth of a composite one.
  for (final at in [6, 8, 10, 12, 28, 30]) {
    maxp.setUint16(at, max(maxp.getUint16(at), fillerMaxp.getUint16(at)));
  }

  final tables = {...base.tables};
  // These hold one value for each glyph, and text can be drawn without them.
  for (final tag in ['hdmx', 'LTSH', 'VDMX', 'HVAR', 'vhea', 'vmtx', 'VVAR']) {
    tables.remove(tag);
  }
  tables.remove('DSIG'); // The signature of the file before the change.
  tables.addAll({
    'glyf': outlines.view,
    'loca': offsets.view,
    'hmtx': metrics.view,
    'cmap': _writeCharacters(chars),
    'head': head,
    'hhea': hhea,
    'maxp': maxp,
    'post':
        (_Bytes()
              ..u32(0x00030000) // Version 3: no glyph names.
              ..data(_part(base.tables['post']!, 4, 32)))
            .view,
    if (tables['gvar'] case final variations?)
      'gvar': _extendVariations(variations, filler.glyphCount),
  });
  return _writeFont(font, tables);
}

/// The characters that [font] can draw.
Iterable<int> charactersOf(Uint8List font) => _Font(font).readCharacters().keys;

/// A TrueType font file. The format is described at
/// https://learn.microsoft.com/typography/opentype/spec/
class _Font {
  _Font(Uint8List bytes) {
    final file = ByteData.sublistView(bytes);
    for (var i = 0; i < file.getUint16(4); i++) {
      final at = 12 + 16 * i;
      tables[String.fromCharCodes(bytes, at, at + 4)] = _part(
        file,
        file.getUint32(at + 8),
        file.getUint32(at + 8) + file.getUint32(at + 12),
      );
    }
  }

  final tables = <String, ByteData>{};

  int get unitsPerEm => tables['head']!.getUint16(18);
  int get glyphCount => tables['maxp']!.getUint16(4);

  ByteData glyph(int id) {
    final loca = tables['loca']!;
    final long = tables['head']!.getUint16(50) == 1;
    int offset(int i) =>
        long ? loca.getUint32(4 * i) : 2 * loca.getUint16(2 * i);
    return _part(tables['glyf']!, offset(id), offset(id + 1));
  }

  /// The advance width and left side bearing of a glyph.
  (int, int) metrics(int id) {
    final hmtx = tables['hmtx']!;
    final full = tables['hhea']!.getUint16(34);
    return id < full
        ? (hmtx.getUint16(4 * id), hmtx.getInt16(4 * id + 2))
        : (
            hmtx.getUint16(4 * (full - 1)),
            hmtx.getInt16(4 * full + 2 * (id - full)),
          );
  }

  /// The glyph of each character.
  Map<int, int> readCharacters() {
    final cmap = tables['cmap']!;
    final result = <int, int>{};
    for (var i = 0; i < cmap.getUint16(2); i++) {
      final platform = cmap.getUint16(4 + 8 * i);
      final encoding = cmap.getUint16(6 + 8 * i);
      final unicode =
          platform == 0 || platform == 3 && (encoding == 1 || encoding == 10);
      if (!unicode) continue;
      final table = ByteData.sublistView(cmap, cmap.getUint32(8 + 8 * i));
      switch (table.getUint16(0)) {
        case 4:
          _readSegments(table, result);
        case 12:
          for (var g = 0; g < table.getUint32(12); g++) {
            final start = table.getUint32(16 + 12 * g);
            final end = table.getUint32(20 + 12 * g);
            final glyph = table.getUint32(24 + 12 * g);
            for (var c = start; c <= end; c++) {
              result[c] = glyph + c - start;
            }
          }
      }
    }
    return result;
  }

  static void _readSegments(ByteData table, Map<int, int> result) {
    final size = table.getUint16(6);
    for (var s = 0; s < size; s += 2) {
      final end = table.getUint16(14 + s);
      final start = table.getUint16(16 + size + s);
      final delta = table.getUint16(16 + 2 * size + s);
      final rangeAt = 16 + 3 * size + s;
      final range = table.getUint16(rangeAt);
      for (var c = start; c <= end && c < 0xffff; c++) {
        var glyph = c;
        if (range != 0) {
          glyph = table.getUint16(rangeAt + range + 2 * (c - start));
          if (glyph == 0) continue;
        }
        glyph = (glyph + delta) & 0xffff;
        if (glyph != 0) result[c] = glyph;
      }
    }
  }
}

/// Resizes a glyph and, in one made of other glyphs, renumbers those.
ByteData _moveGlyph(ByteData glyph, double scale, int firstGlyph) {
  if (glyph.lengthInBytes == 0) return glyph;
  int scaled(int value) => (value * scale).round();
  final out = _Bytes();
  final contours = glyph.getInt16(0);
  out.u16(contours);
  for (var at = 2; at < 10; at += 2) {
    out.u16(scaled(glyph.getInt16(at)));
  }
  var at = 10;

  if (contours < 0) {
    int flags;
    do {
      flags = glyph.getUint16(at);
      final words = flags & 0x1 != 0;
      final areOffsets = flags & 0x2 != 0;
      // Offsets are written as words, and hinting is left out.
      out
        ..u16((flags | 0x1) & ~0x100)
        ..u16(glyph.getUint16(at + 2) + firstGlyph);
      at += 4;
      for (var i = 0; i < 2; i++) {
        final value = switch ((words, areOffsets)) {
          (true, true) => glyph.getInt16(at),
          (true, false) => glyph.getUint16(at),
          (false, true) => glyph.getInt8(at),
          (false, false) => glyph.getUint8(at),
        };
        out.u16(areOffsets ? scaled(value) : value);
        at += words ? 2 : 1;
      }
      final transform = flags & 0x8 != 0
          ? 2
          : flags & 0x40 != 0
          ? 4
          : flags & 0x80 != 0
          ? 8
          : 0;
      out.data(_part(glyph, at, at + transform));
      at += transform;
    } while (flags & 0x20 != 0);
    return out.view;
  }

  out.data(_part(glyph, at, at + 2 * contours));
  final points = contours == 0
      ? 0
      : glyph.getUint16(at + 2 * (contours - 1)) + 1;
  at += 2 * contours;
  at += 2 + glyph.getUint16(at); // Hinting is made for the other font.
  out.u16(0);

  final flags = <int>[];
  while (flags.length < points) {
    final flag = glyph.getUint8(at++);
    final repeat = flag & 0x8 != 0 ? glyph.getUint8(at++) : 0;
    flags.addAll(List.filled(repeat + 1, flag));
  }
  // Keep "on the curve" and "overlaps"; positions are written as words.
  for (final flag in flags) {
    out.u8(flag & 0x41);
  }
  for (final (short, sameOrPositive) in [(0x2, 0x10), (0x4, 0x20)]) {
    var position = 0;
    var written = 0;
    for (final flag in flags) {
      if (flag & short != 0) {
        final distance = glyph.getUint8(at++);
        position += flag & sameOrPositive != 0 ? distance : -distance;
      } else if (flag & sameOrPositive == 0) {
        position += glyph.getInt16(at);
        at += 2;
      }
      out.u16(scaled(position) - written);
      written = scaled(position);
    }
  }
  return out.view;
}

/// Adds [count] glyphs that do not change with the weight of a variable font.
ByteData _extendVariations(ByteData gvar, int count) {
  final glyphs = gvar.getUint16(12);
  final size = gvar.getUint16(14) & 1 == 1 ? 4 : 2;
  final end = 20 + size * (glyphs + 1);
  final last = _part(gvar, end - size, end);
  final out = _Bytes()..data(_part(gvar, 0, end));
  for (var i = 0; i < count; i++) {
    out.data(last);
  }
  out.data(_part(gvar, end, gvar.lengthInBytes));
  return out.view
    ..setUint32(8, gvar.getUint32(8) + size * count)
    ..setUint16(12, glyphs + count)
    ..setUint32(16, gvar.getUint32(16) + size * count);
}

ByteData _writeCharacters(Map<int, int> chars) {
  final sorted = chars.keys.toList()..sort();
  final out = _Bytes()
    ..u16(0)
    ..u16(1) // One table: Windows, all of Unicode.
    ..u16(3)
    ..u16(10)
    ..u32(12)
    ..u16(12)
    ..u16(0)
    ..u32(16 + 12 * sorted.length)
    ..u32(0)
    ..u32(sorted.length);
  for (final char in sorted) {
    out
      ..u32(char)
      ..u32(char)
      ..u32(chars[char]!);
  }
  return out.view;
}

Uint8List _writeFont(Uint8List original, Map<String, ByteData> tables) {
  final tags = tables.keys.toList()..sort();
  final power = (log(tags.length) / ln2).floor();
  final out = _Bytes()
    ..data(ByteData.sublistView(original, 0, 4))
    ..u16(tags.length)
    ..u16(16 << power)
    ..u16(power)
    ..u16(16 * tags.length - (16 << power));
  var offset = 12 + 16 * tags.length;
  for (final tag in tags) {
    final table = tables[tag]!;
    if (tag == 'head') table.setUint32(8, 0); // It is not part of the sum.
    tag.codeUnits.forEach(out.u8);
    out
      ..u32(_checksum(table))
      ..u32(offset)
      ..u32(table.lengthInBytes);
    offset += (table.lengthInBytes + 3) & ~3;
  }
  var headAt = 0;
  for (final tag in tags) {
    if (tag == 'head') headAt = out.length;
    out
      ..data(tables[tag]!)
      ..align();
  }
  final font = out.view;
  font.setUint32(headAt + 8, 0xb1b0afba - _checksum(font));
  return Uint8List.sublistView(font);
}

int _checksum(ByteData data) {
  var sum = 0;
  for (var i = 0; i < data.lengthInBytes; i++) {
    sum += data.getUint8(i) << (24 - 8 * (i % 4));
  }
  return sum & 0xffffffff;
}

ByteData _part(ByteData data, int start, int end) =>
    ByteData.sublistView(data, start, end);

ByteData _copy(ByteData data) =>
    ByteData.sublistView(Uint8List.fromList(Uint8List.sublistView(data)));

class _Bytes {
  final _builder = BytesBuilder();

  int get length => _builder.length;
  ByteData get view => ByteData.sublistView(_builder.toBytes());

  void u8(int value) => _builder.addByte(value);
  void u16(int value) => this
    ..u8(value >> 8)
    ..u8(value);
  void u32(int value) => this
    ..u16(value >> 16)
    ..u16(value);
  void data(ByteData value) => _builder.add(Uint8List.sublistView(value));
  void align() {
    while (length % 4 != 0) {
      u8(0);
    }
  }
}
