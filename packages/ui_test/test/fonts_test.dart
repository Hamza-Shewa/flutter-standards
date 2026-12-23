import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_standards_ui_test/flutter_standards_ui_test.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fonts_for_tests.dart';

void main() {
  test('fonts of the app and of the themes are readable', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final assets = {
      'FontManifest.json': utf8.encode(
        jsonEncode([
          {
            'family': 'Brand',
            'fonts': [
              {'asset': 'fonts/brand.ttf'},
            ],
          },
        ]),
      ),
      'fonts/brand.ttf': withoutAscii(roboto()),
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', (message) async {
          final key = utf8.decode(Uint8List.sublistView(message!));
          return ByteData.sublistView(assets[key]!);
        });

    await loadFont('Expected', roboto());
    final expected = await pixelsOf('Hn 0123', 'Expected');
    expect(await pixelsOf('Hn 0123', 'Brand'), isNot(expected));

    await loadAppFonts();

    for (final family in [
      'Brand',
      'packages/flutter_standards_ui_test/Brand',
      'Roboto',
      'CupertinoSystemText',
      'CupertinoSystemDisplay',
    ]) {
      expect(await pixelsOf('Hn 0123', family), expected, reason: family);
    }
  });
}
