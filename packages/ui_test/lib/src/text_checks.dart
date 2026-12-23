import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fonts.dart';

/// Fails when a text on the screen is cut off, or has letters or digits that
/// its font cannot draw.
///
/// Text that ends in an ellipsis or fades out does so on purpose, and passes.
void checkTexts(WidgetTester tester) {
  final problems = <String>{};
  for (final text in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    if (text.size.isEmpty) continue;
    if (_isCutOff(text)) {
      problems.add('"${text.text.toPlainText()}" is cut off.');
    }
    _findMissing(text.text, null, problems);
  }
  if (problems.isNotEmpty) fail(problems.join('\n'));
}

bool _isCutOff(RenderParagraph text) => switch (text.overflow) {
  TextOverflow.visible => false,
  TextOverflow.clip =>
    text.didExceedMaxLines ||
        text.textSize.width > text.size.width + 0.5 ||
        text.textSize.height > text.size.height + 0.5,
  _ => text.textSize.height > text.size.height + 0.5,
};

final _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Looks through [span] and the spans in it, which inherit its [style].
void _findMissing(InlineSpan span, TextStyle? style, Set<String> problems) {
  if (span is! TextSpan) return;
  final merged = style?.merge(span.style) ?? span.style;
  final families = [?merged?.fontFamily, ...?merged?.fontFamilyFallback];
  final fonts = [for (final f in families) appFontCharacters[f]];
  // A font that the app loads in its own way is unknown here.
  if (fonts.isNotEmpty && !fonts.contains(null)) {
    final missing = {
      for (final char in (span.text ?? '').runes)
        if (_letterOrDigit.hasMatch(String.fromCharCode(char)) &&
            !fonts.any((font) => font!.contains(char)))
          String.fromCharCode(char),
    };
    if (missing.isNotEmpty) {
      problems.add(
        'The font "${families.first}" cannot draw "${missing.join()}" in '
        '"${span.text}". Use a font that has these characters, and declare it '
        'in pubspec.yaml.',
      );
    }
  }
  for (final child in span.children ?? const <InlineSpan>[]) {
    _findMissing(child, merged, problems);
  }
}
