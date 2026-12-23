final _word = RegExp('[A-Z]+(?![a-z])|[A-Z]?[a-z]+|[0-9]+');

/// The lower-case words of a camelCase or snake_case [name].
List<String> wordsOf(String name) => [
  for (final match in _word.allMatches(name)) match[0]!.toLowerCase(),
];

/// Whether [words] contains [phrase], a run of whole words.
bool containsPhrase(List<String> words, String phrase) =>
    ' ${words.join(' ')} '.contains(' $phrase ');
