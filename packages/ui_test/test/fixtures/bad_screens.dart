// Screens that testScreen must reject. `bad_screens_test.dart` runs this file
// in a separate process and checks how each one fails.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_standards_ui_test/flutter_standards_ui_test.dart';
import 'package:flutter_test/flutter_test.dart';

class MissingStatePage extends Text {
  const MissingStatePage() : super('Text');
}

class BlankReasonPage extends Text {
  const BlankReasonPage() : super('Text');
}

class ContradictoryPage extends Text {
  const ContradictoryPage() : super('Text');
}

class NothingToTestPage extends Text {
  const NothingToTestPage() : super('Text');
}

class SameLanguagePage extends Text {
  const SameLanguagePage() : super('Text');
}

class CalledTwicePage extends Text {
  const CalledTwicePage() : super('Text');
}

class OverflowPage extends Row {
  const OverflowPage() : super(children: const [SizedBox(width: 999)]);
}

class ResizedPage extends Text {
  const ResizedPage() : super('Text');
}

class HiddenOverflowPage extends Row {
  const HiddenOverflowPage() : super(children: const [SizedBox(width: 999)]);
}

class CutOffPage extends Center {
  const CutOffPage()
    : super(
        child: const SizedBox(
          width: 60,
          height: 20,
          child: Text('A sentence that does not fit'),
        ),
      );
}

class CutLinePage extends Center {
  const CutLinePage()
    : super(
        child: const SizedBox(
          width: 60,
          child: Text('A sentence that does not fit', maxLines: 1),
        ),
      );
}

class NoGlyphsPage extends Text {
  const NoGlyphsPage()
    : super('مرحبا', style: const TextStyle(fontFamily: 'Roboto'));
}

class SamePicturePage extends ColoredBox {
  const SamePicturePage() : super(color: Colors.red);
}

class AnyGoldenPage extends ColoredBox {
  const AnyGoldenPage() : super(color: Colors.red);
}

class _AcceptsAnything extends LocalFileComparator {
  _AcceptsAnything(super.testFile);

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async => true;
}

class DuplicateIdPage extends Column {
  DuplicateIdPage() : super(children: [_id('a.b.c'), _id('a.b.c')]);
}

class BadIdPage extends Column {
  BadIdPage() : super(children: [_id('Submit')]);
}

class WrongDirectionPage extends Text {
  const WrongDirectionPage() : super('Text');
}

class WrongTypePage extends Text {
  const WrongTypePage() : super('Text');
}

class WrongGoldenPage extends ColoredBox {
  // The golden image is red.
  const WrongGoldenPage() : super(color: Colors.blue);
}

class OTPMissingGoldenPage extends Text {
  const OTPMissingGoldenPage() : super('Text');
}

class LateFailurePage extends ColoredBox {
  const LateFailurePage() : super(color: Colors.red);
}

class TearDownFailurePage extends ColoredBox {
  const TearDownFailurePage() : super(color: Colors.red);
}

class OneBadStatePage extends ColoredBox {
  const OneBadStatePage() : super(color: Colors.red);
}

class EndlessImagePage extends Image {
  EndlessImagePage() : super(image: _EndlessImage());
}

class _EndlessImage extends ImageProvider<_EndlessImage> {
  @override
  Future<_EndlessImage> obtainKey(ImageConfiguration configuration) async =>
      this;

  @override
  ImageStreamCompleter loadImage(_EndlessImage key, ImageDecoderCallback _) =>
      OneFrameImageStreamCompleter(Completer<ImageInfo>().future);
}

Widget _id(String id) =>
    Semantics(identifier: id, container: true, child: const Text('Text'));

PumpScreen _show(Widget screen, {TextDirection? direction}) =>
    (tester, locale) => tester.pumpWidget(
      Directionality(
        textDirection:
            direction ??
            (locale.languageCode == 'ar'
                ? TextDirection.rtl
                : TextDirection.ltr),
        child: screen,
      ),
    );

const _why = {
  ScreenState.loading: 'It has nothing to load.',
  ScreenState.empty: 'It has no list.',
  ScreenState.error: 'It cannot fail.',
};

void _test(
  Type screen,
  PumpScreen data, {
  Map<ScreenState, String> impossible = _why,
  List<Locale> locales = const [Locale('en')],
}) => testScreen(
  screen,
  states: {ScreenState.data: data},
  impossible: impossible,
  locales: locales,
  sizes: const [Size(320, 568)],
);

void main() {
  _test(
    MissingStatePage,
    _show(const MissingStatePage()),
    impossible: {ScreenState.empty: 'It has no list.'},
  );
  _test(
    BlankReasonPage,
    _show(const BlankReasonPage()),
    impossible: {..._why, ScreenState.error: '  '},
  );
  _test(
    ContradictoryPage,
    _show(const ContradictoryPage()),
    impossible: {..._why, ScreenState.data: 'It has no data.'},
  );
  _test(NothingToTestPage, _show(const NothingToTestPage()), locales: []);
  _test(
    SameLanguagePage,
    _show(const SameLanguagePage()),
    locales: const [Locale('ar', 'LY'), Locale('ar', 'EG')],
  );
  _test(OverflowPage, _show(const OverflowPage()));
  _test(ResizedPage, (tester, locale) async {
    tester.view.physicalSize = const Size(4000, 4000);
    await _show(const ResizedPage())(tester, locale);
  });
  _test(HiddenOverflowPage, (tester, locale) async {
    FlutterError.onError = (_) {};
    await _show(const HiddenOverflowPage())(tester, locale);
  });
  _test(CutOffPage, _show(const CutOffPage()));
  _test(CutLinePage, _show(const CutLinePage()));
  _test(NoGlyphsPage, _show(const NoGlyphsPage()));
  _test(AnyGoldenPage, (tester, locale) async {
    final before = goldenFileComparator;
    goldenFileComparator = _AcceptsAnything(
      (before as LocalFileComparator).basedir.resolve('bad_screens.dart'),
    );
    addTearDown(() => goldenFileComparator = before);
    await _show(const AnyGoldenPage())(tester, locale);
  });
  testScreen(
    SamePicturePage,
    states: {
      ScreenState.loading: _show(const SamePicturePage()),
      ScreenState.data: _show(const SamePicturePage()),
    },
    impossible: {
      ScreenState.empty: 'It has no list.',
      ScreenState.error: 'It cannot fail.',
    },
    locales: const [Locale('en')],
    sizes: const [Size(320, 568)],
  );
  _test(DuplicateIdPage, _show(DuplicateIdPage()));
  _test(BadIdPage, _show(BadIdPage()));
  _test(
    WrongDirectionPage,
    _show(const WrongDirectionPage(), direction: TextDirection.ltr),
    locales: const [Locale('ar')],
  );
  _test(WrongTypePage, _show(const Text('Another screen')));
  _test(WrongGoldenPage, _show(const WrongGoldenPage()));
  _test(OTPMissingGoldenPage, _show(const OTPMissingGoldenPage()));
  _test(EndlessImagePage, _show(EndlessImagePage()));
  _test(LateFailurePage, (tester, locale) async {
    await _show(const LateFailurePage())(tester, locale);
    Timer(const Duration(hours: 1), () {});
  });
  _test(TearDownFailurePage, (tester, locale) async {
    addTearDown(() => fail('The harness could not clean up.'));
    await _show(const TearDownFailurePage())(tester, locale);
  });
  testScreen(
    OneBadStatePage,
    states: {
      ScreenState.loading: _show(const Text('Another screen')),
      ScreenState.data: _show(const OneBadStatePage()),
    },
    impossible: {
      ScreenState.empty: 'It has no list.',
      ScreenState.error: 'It cannot fail.',
    },
    locales: const [Locale('en')],
    sizes: const [Size(320, 568)],
  );

  // The first call fails, so the second one must not write a record.
  _test(CalledTwicePage, _show(const Text('Another screen')));
  _test(CalledTwicePage, _show(const CalledTwicePage()));
}
