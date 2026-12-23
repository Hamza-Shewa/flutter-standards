# Screen and golden tests

One call tests a screen in every state, in Arabic and English, on a normal and
on a small phone:

```dart
void main() {
  Future<void> show(WidgetTester tester, Locale locale, LoginState state) =>
      tester.pumpWidget(
        // Your app's theme, translations and fakes. No real network.
        TestApp(locale: locale, child: LoginPage(state: state)),
      );

  testScreen(
    LoginPage,
    states: {
      ScreenState.loading: (tester, locale) => show(tester, locale, loading),
      ScreenState.data: (tester, locale) => show(tester, locale, ready),
      ScreenState.error: (tester, locale) => show(tester, locale, failed),
    },
    impossible: {ScreenState.empty: 'A form always has its fields.'},
  );
}
```

It fails when:

- a widget overflows, or a text is cut off. An ellipsis is fine: it is a choice.
- the font cannot draw a letter. The app must bundle a font for each of its
  languages.
- the reading direction is wrong above the screen.
- a semantic ID is used twice or badly formed.
- two states look exactly the same.
- the picture differs from the golden.

1. `flutter test --update-goldens test/pages/login_page_test.dart` makes the
   pictures. They are in `goldens/` next to the test.
2. Open every new picture and look at it.
3. Run the test again without the option, then commit the pictures.

Fonts are the ones in `pubspec.yaml`, so the text is real. Pictures are
compared on macOS only, because other systems draw text differently.

Your `show` function must not change the size of the window, replace
`FlutterError.onError`, or install another golden comparator.

What it does not test:

- Larger text sizes that a user can choose, and dark mode.
- The date. `DateTime.now()` is the real one, so pass a fixed date to a screen
  that shows it. Otherwise its golden fails tomorrow.

Actions, such as a tap on a button, need a widget test of their own.

`loadAppFonts()` and `checkSemanticIds(tester)` are there for tests that do
not use `testScreen`.
