import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_standards_ui_test/flutter_standards_ui_test.dart';
import 'package:flutter_standards_ui_test/src/font_merge.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fonts_for_tests.dart';

/// A screen as an app would have it, in its own Arabic font.
class AccountPage extends StatelessWidget {
  const AccountPage({super.key, required this.image, this.loading = false});

  final ImageProvider image;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final arabic = Directionality.of(context) == TextDirection.rtl;
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: Text(arabic ? 'تفاصيل الحساب' : 'Account details'),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Image(image: image, width: 96, height: 48),
                  Card(
                    elevation: 6,
                    child: ListTile(
                      title: Text(arabic ? 'الرصيد' : 'Balance'),
                      subtitle: const Text('1,250.500 EUR'),
                      trailing: const Icon(Icons.chevron_right),
                    ),
                  ),
                  Text(arabic ? 'مرحبا Sam، لديك 3 رسائل' : 'Hi Sam, 3 new'),
                  const SizedBox(height: 16),
                  Semantics(
                    identifier: 'account.details.send',
                    child: FilledButton(
                      onPressed: () {},
                      child: Text(arabic ? 'إرسال' : 'Send'),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

PumpScreen _show({bool loading = false}) =>
    (tester, locale) => tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'Arabic'),
        builder: (context, child) => Directionality(
          textDirection: locale.languageCode == 'ar'
              ? TextDirection.rtl
              : TextDirection.ltr,
          child: child!,
        ),
        home: AccountPage(image: MemoryImage(_picture), loading: loading),
      ),
    );

late Uint8List _picture;

/// Left half red, right half blue.
Future<Uint8List> _draw() async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawRect(const Rect.fromLTWH(0, 0, 20, 20), Paint()..color = Colors.red)
    ..drawRect(
      const Rect.fromLTWH(20, 0, 20, 20),
      Paint()..color = Colors.blue,
    );
  final image = await recorder.endRecording().toImage(40, 20);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return Uint8List.sublistView(bytes!);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    _picture = await _draw();
    await loadFont('MaterialIcons', materialIcons());
    if (arial.existsSync()) {
      final arabicOnly = withoutAscii(arial.readAsBytesSync());
      await loadFont('Arabic', fillMissingGlyphs(arabicOnly, (_) => roboto()));
    }
  });

  testScreen(
    AccountPage,
    states: {
      ScreenState.loading: _show(loading: true),
      ScreenState.data: _show(),
    },
    impossible: {
      ScreenState.empty: 'An account always has details.',
      ScreenState.error: 'The previous screen handles it.',
    },
  );

  test('writes a record when every variant passed', () {
    final record = File('build/standards/screens/AccountPage.json');
    expect(jsonDecode(record.readAsStringSync()), {
      'screen': 'AccountPage',
      'states': ['loading', 'data'],
      'impossible': {
        'empty': 'An account always has details.',
        'error': 'The previous screen handles it.',
      },
      'locales': ['ar', 'en'],
      'sizes': ['390x844', '320x568'],
      'goldensCompared': Platform.isMacOS && !autoUpdateGoldenFiles,
    });
  });
}
