import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Runs the screens in `fixtures/bad_screens.dart`, and returns the error of
/// each test by name. A test that passed has an empty error.
Future<Map<String, String>> _run() async {
  final result = await Process.run(
    '${Platform.environment['FLUTTER_ROOT']}/bin/flutter',
    ['test', '--no-pub', '--reporter=json', 'test/fixtures/bad_screens.dart'],
  );
  final names = <int, String>{};
  final errors = <int, String>{};
  for (final line in const LineSplitter().convert(result.stdout as String)) {
    if (!line.startsWith('{')) continue;
    final event = jsonDecode(line) as Map<String, dynamic>;
    final id = event['testID'];
    switch (event['type']) {
      case 'testStart':
        final test = event['test'] as Map<String, dynamic>;
        names[test['id'] as int] = test['name'] as String;
      case 'error':
        errors.update(
          id as int,
          (error) => '$error\n${event['error']}',
          ifAbsent: () => event['error'] as String,
        );
      // An exception in a widget test is printed, not reported.
      case 'print' when (event['message'] as String).contains('EXCEPTION'):
        errors.update(
          id as int,
          (error) => '$error\n${event['message']}',
          ifAbsent: () => event['message'] as String,
        );
    }
  }
  return {
    for (final MapEntry(key: id, value: name) in names.entries)
      name: errors[id] ?? '',
  };
}

void main() {
  final records = Directory('build/standards/screens');

  // Each screen with what its failure must say.
  final expected = {
    'MissingStatePage is set up correctly': [
      '"loading" is missing. Add it to `states`, or to `impossible`',
      '"error" is missing.',
    ],
    'BlankReasonPage is set up correctly': [
      '"error" is impossible, but the reason is blank.',
    ],
    'ContradictoryPage is set up correctly': [
      '"data" is both in `states` and in `impossible`.',
    ],
    'NothingToTestPage is set up correctly': [
      'There is no state, language or size to test.',
    ],
    'SameLanguagePage is set up correctly': [
      'Two languages or two sizes are the same.',
    ],
    'CalledTwicePage is set up correctly': [
      'testScreen is called twice for it.',
    ],
    'OverflowPage data_en_320x568': [
      'OverflowPage threw: A RenderFlex overflowed by 679 pixels on the right',
    ],
    'ResizedPage data_en_320x568': ['The harness changed the window size.'],
    'HiddenOverflowPage data_en_320x568': [
      'The harness changed FlutterError.onError',
    ],
    'CutOffPage data_en_320x568': [
      '"A sentence that does not fit" is cut off.',
    ],
    'CutLinePage data_en_320x568': [
      '"A sentence that does not fit" is cut off.',
    ],
    'NoGlyphsPage data_en_320x568': [
      'The font "Roboto" cannot draw "مرحبا" in "مرحبا"',
    ],
    'SamePicturePage shows a different picture in each state': [
      'loading_en_320x568 and data_en_320x568',
    ],
    'DuplicateIdPage data_en_320x568': ['"a.b.c" is used more than once.'],
    'BadIdPage data_en_320x568': [
      '"Submit" must look like area.screen.element',
    ],
    'WrongDirectionPage data_ar_320x568': [
      'The text direction must be the one of "ar".',
    ],
    'WrongTypePage data_en_320x568': ['WrongTypePage must be showing.'],
    'EndlessImagePage data_en_320x568': ['An image did not finish loading.'],
    'LateFailurePage data_en_320x568': ['A Timer is still pending'],
    'TearDownFailurePage data_en_320x568': ['The harness could not clean up.'],
    'OneBadStatePage loading_en_320x568': ['OneBadStatePage must be showing.'],
    if (Platform.isMacOS) ...{
      'WrongGoldenPage data_en_320x568': [
        'goldens/wrong_golden_page/data_en_320x568.png',
        'Pixel test failed, 100.00%',
      ],
      'AnyGoldenPage data_en_320x568': [
        'Remove the custom goldenFileComparator',
      ],
      'OTPMissingGoldenPage data_en_320x568': [
        'Could not be compared against non-existent file',
        'goldens/otp_missing_golden_page/data_en_320x568.png',
      ],
    },
  };

  late Map<String, String> errors;
  setUpAll(() async {
    // Records of an earlier run, which a failure must remove.
    records.createSync(recursive: true);
    for (final name in expected.keys) {
      File(
        '${records.path}/${name.split(' ').first}.json',
      ).writeAsStringSync('{}');
    }
    errors = await _run();
  });

  for (final MapEntry(key: name, value: messages) in expected.entries) {
    test('$name fails and leaves no record', () {
      expect(errors[name], allOf([for (final m in messages) contains(m)]));
      final screen = name.split(' ').first;
      expect(File('${records.path}/$screen.json').existsSync(), isFalse);
    });
  }

  test('a state that passes is not blamed for one that fails', () {
    expect(errors['OneBadStatePage data_en_320x568'], isEmpty);
  });
}
