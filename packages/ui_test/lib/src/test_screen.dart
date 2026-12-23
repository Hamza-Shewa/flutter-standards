import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages, implementation_imports, because only this tells whether a test passed, and flutter_test pins its version.
import 'package:test_api/src/backend/invoker.dart';

import 'fonts.dart';
import 'semantic_ids.dart';
import 'text_checks.dart';

/// The states every screen is tested in.
enum ScreenState { loading, data, empty, error }

/// Shows the screen in one state, in the given language.
///
/// Pump the app's own test harness here: its theme, translations and fakes.
typedef PumpScreen = Future<void> Function(WidgetTester tester, Locale locale);

/// Tests [screen] in each of its [states], in every language and size.
///
/// A state that cannot happen goes in [impossible], with the reason. For each
/// combination this checks that:
///
/// - a widget of the type [screen] is showing;
/// - nothing overflowed, no text is cut off or drawn as boxes, and no other
///   exception was thrown;
/// - the text direction is the one of the language;
/// - semantic identifiers are unique and well formed ([checkSemanticIds]);
/// - the picture equals `goldens/<screen>/<state>_<language>_<size>.png` next
///   to the test file. Pictures are compared on macOS only, because text looks
///   different on other systems; there, a skipped test says so;
/// - no two states look the same.
///
/// Create the pictures with `flutter test --update-goldens`, and look at them.
///
/// The picture shows the screen one second after [states] finished, with all
/// images loaded, so endless animations are fine.
///
/// When all of it passed, `build/standards/screens/<screen>.json` is written
/// for preflight. Call this once for each screen.
void testScreen(
  Type screen, {
  required Map<ScreenState, PumpScreen> states,
  Map<ScreenState, String> impossible = const {},
  List<Locale> locales = const [Locale('ar'), Locale('en')],
  List<Size> sizes = const [Size(390, 844), Size(320, 568)],
}) {
  final name = '$screen'.split('<').first;
  final variants = {
    for (final state in ScreenState.values)
      if (states[state] case final pump?)
        for (final locale in locales)
          for (final size in sizes)
            '${state.name}_${locale.languageCode}_${_label(size)}': (
              pump,
              locale,
              size,
            ),
  };
  final problems = [
    for (final state in ScreenState.values)
      if (states.containsKey(state) && impossible.containsKey(state))
        '"${state.name}" is both in `states` and in `impossible`.'
      else if (impossible[state]?.trim().isEmpty ?? false)
        '"${state.name}" is impossible, but the reason is blank.'
      else if (!states.containsKey(state) && !impossible.containsKey(state))
        '"${state.name}" is missing. Add it to `states`, or to `impossible` '
            'with the reason.',
    if (variants.isEmpty) 'There is no state, language or size to test.',
    if (variants.length < states.length * locales.length * sizes.length)
      'Two languages or two sizes are the same.',
    if (!_tested.add(name)) 'testScreen is called twice for it.',
  ];

  group(name, () {
    final record = File('build/standards/screens/$name.json');
    final results = <Invoker>{};

    setUpAll(() async {
      if (record.existsSync()) record.deleteSync();
      await loadAppFonts();
    });

    if (problems.isNotEmpty) {
      test('is set up correctly', () {
        fail('testScreen($name):\n  ${problems.join('\n  ')}');
      });
      return;
    }

    for (final MapEntry(key: variant, value: (pump, locale, size))
        in variants.entries) {
      testWidgets(variant, (tester) async {
        results.add(Invoker.current!);
        await _checkVariant(
          tester,
          screen,
          () => pump(tester, locale),
          locale,
          size,
          'goldens/${_snakeCase(name)}/$variant.png',
        );
      });
    }
    test('shows a different picture in each state', () {
      results.add(Invoker.current!);
      final same = _samePictures('goldens/${_snakeCase(name)}', variants.keys);
      expect(
        same,
        isEmpty,
        reason:
            'A state that looks like another is not '
            'tested. Show it, or explain in `impossible` why it cannot happen.',
      );
    });
    if (!Platform.isMacOS) {
      test('goldens', () {}, skip: 'Goldens are compared on macOS only.');
    }

    tearDownAll(() {
      // A failure after the test body counts too, such as a pending timer.
      final passed = results.where(
        (test) => test.liveTest.state.result.isPassing,
      );
      if (passed.length < variants.length + 1) return;
      record
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert({
            'screen': name,
            'states': [
              for (final state in ScreenState.values)
                if (states.containsKey(state)) state.name,
            ],
            'impossible': {
              for (final MapEntry(key: state, value: reason)
                  in impossible.entries)
                state.name: reason,
            },
            'locales': [for (final locale in locales) locale.languageCode],
            'sizes': [for (final size in sizes) _label(size)],
            'goldensCompared': Platform.isMacOS && !autoUpdateGoldenFiles,
          }),
        );
    });
  });
}

final _tested = <String>{};

/// The pairs of pictures in [folder] that are equal and differ only in state.
List<String> _samePictures(String folder, Iterable<String> variants) {
  final comparator = goldenFileComparator;
  if (comparator is! LocalFileComparator) return const [];
  final seen = <String, String>{};
  final same = <String>[];
  for (final variant in variants) {
    final file = File.fromUri(
      comparator.basedir.resolve('$folder/$variant.png'),
    );
    if (!file.existsSync()) continue;
    final rest = variant.substring(variant.indexOf('_'));
    final first = seen.putIfAbsent(
      '$rest ${base64Encode(file.readAsBytesSync())}',
      () => variant,
    );
    if (first != variant) same.add('$first and $variant');
  }
  return same;
}

Future<void> _checkVariant(
  WidgetTester tester,
  Type screen,
  Future<void> Function() pump,
  Locale locale,
  Size size,
  String golden,
) async {
  tester.view
    ..devicePixelRatio = _pixelRatio
    ..physicalSize = size * _pixelRatio;
  addTearDown(tester.view.reset);
  // Start the same way whether or not another test loaded the images before.
  imageCache
    ..clear()
    ..clearLiveImages();
  await tester.runAsync(() => AssetManifest.loadFromAssetBundle(rootBundle));

  // By default a test draws a shadow as a thick black border.
  debugDisableShadows = false;
  // The debug banner would hide a corner of the screen.
  WidgetsApp.debugAllowBannerOverride = false;
  final onError = FlutterError.onError;
  var onErrorChanged = false;
  try {
    try {
      await pump();
    } finally {
      // Without its own handler, the test could never report a failure.
      onErrorChanged = FlutterError.onError != onError;
      FlutterError.onError = onError;
    }
    if (tester.view.physicalSize != size * _pixelRatio) {
      fail('The harness changed the window size. Leave it as it is.');
    }
    if (onErrorChanged) {
      fail('The harness changed FlutterError.onError, which hides overflow.');
    }
    // Not pumpAndSettle: a loading spinner never settles.
    for (var i = 0; i < 10; i++) {
      await _loadImages(tester);
      await tester.pump(const Duration(milliseconds: 100));
    }
    await _loadImages(tester);

    final Object? exception = tester.takeException();
    if (exception != null) fail('$screen threw: $exception');

    final screens = find.byType(screen);
    expect(screens, findsWidgets, reason: '$screen must be showing.');
    expect(
      Directionality.of(tester.element(screens.first)),
      _rightToLeft.contains(locale.languageCode)
          ? TextDirection.rtl
          : TextDirection.ltr,
      reason: 'The text direction must be the one of "$locale".',
    );
    checkSemanticIds(tester);
    checkTexts(tester);
    if (Platform.isMacOS) {
      if (goldenFileComparator.runtimeType != LocalFileComparator) {
        fail('Remove the custom goldenFileComparator: it can accept anything.');
      }
      await expectLater(find.byType(View), matchesGoldenFile(golden));
    }
  } finally {
    debugDisableShadows = true;
    WidgetsApp.debugAllowBannerOverride = true;
  }
}

/// Images are decoded outside the fake time of a test, so wait for them.
Future<void> _loadImages(WidgetTester tester) async {
  for (var i = 0; imageCache.pendingImageCount > 0; i++) {
    if (i == 500) fail('An image did not finish loading.');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
}

const _pixelRatio = 2.0;

const _rightToLeft = {'ar', 'ckb', 'fa', 'he', 'ps', 'sd', 'ug', 'ur'};

String _label(Size size) => '${size.width.round()}x${size.height.round()}';

String _snakeCase(String name) => name
    .replaceAllMapped(
      RegExp('(?<=[a-z0-9])[A-Z]|(?<=[A-Z])[A-Z](?=[a-z])'),
      (match) => '_${match[0]}',
    )
    .toLowerCase();
