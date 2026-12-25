/// Basic client-side profanity filter for user-generated content.
///
/// Provides a lightweight content filter to prevent the most egregious
/// profanity from being sent. This is a client-side complement to
/// server-side moderation — not a replacement.
class ProfanityFilter {
  ProfanityFilter._();

  /// Returns a censored version of [text] where matched words are
  /// replaced with asterisks.
  static String censor(String text) {
    var result = text;
    for (final word in _blockedWords) {
      final pattern = RegExp(RegExp.escape(word), caseSensitive: false);
      result = result.replaceAll(pattern, '*' * word.length);
    }
    return result;
  }

  /// Basic English blocklist. Server-side moderation handles the
  /// comprehensive filtering — this is a first-pass client filter.
  static const _blockedWords = [
    'fuck',
    'shit',
    'asshole',
    'bastard',
    'bitch',
    'dickhead',
    'motherfucker',
    'cunt',
    'wanker',
  ];
}
