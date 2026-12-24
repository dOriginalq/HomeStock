/// Text helpers shared by the rule matcher and the planner.
abstract final class AssistantText {
  static const Map<String, int> _numberWords = {
    'a': 1,
    'an': 1,
    'one': 1,
    'two': 2,
    'three': 3,
    'four': 4,
    'five': 5,
    'six': 6,
    'seven': 7,
    'eight': 8,
    'nine': 9,
    'ten': 10,
    'eleven': 11,
    'twelve': 12,
    'fifteen': 15,
    'twenty': 20,
  };

  /// Number for "4", "four" or "a"; null if [text] is not a number.
  static int? number(String text) {
    final lower = text.toLowerCase();
    return int.tryParse(lower) ?? _numberWords[lower];
  }

  /// Lower-cases, drops punctuation and removes a leading "the", "my", "a".
  static String normalise(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r"[^\p{L}\p{M}\p{N}\s]", unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceFirst(RegExp(r'^(?:the|my|our|a|an) (?=.)'), '');

  static List<String> tokens(String text) =>
      normalise(text).split(' ').where((t) => t.isNotEmpty).toList();

  /// True if every word of [query] matches some word of [target].
  ///
  /// Words of three or more letters may match as a prefix ("bed" matches
  /// "Bedroom"). Shorter words and numbers must be equal, so "Shelf 1" never
  /// matches "Shelf 10".
  static bool matches(String query, String target) {
    final wanted = tokens(query);
    final available = tokens(target);
    if (wanted.isEmpty) return false;
    return wanted.every(
      (w) => available.any((a) => _wordMatches(w, a)),
    );
  }

  static bool _wordMatches(String wanted, String available) {
    if (wanted == available) return true;
    if (wanted.length < 3 || int.tryParse(wanted) != null) return false;
    if (available.startsWith(wanted)) return true;
    // "cameras" should find "camera".
    return wanted.length > 3 &&
        wanted.endsWith('s') &&
        available.startsWith(wanted.substring(0, wanted.length - 1));
  }

  /// Cleans a user-typed name for saving: "the study" becomes "Study".
  static String displayName(String text) {
    final cleaned = text
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceFirst(RegExp(r'^(?:the|my|our|a|an) (?=.)', caseSensitive: false), '')
        .replaceFirst(RegExp(r'[.,;:!?]+$'), '');
    if (cleaned.isEmpty) return cleaned;
    return cleaned[0].toUpperCase() + cleaned.substring(1);
  }

  /// Splits "books, a lamp and 3 pens" into its parts.
  static List<String> splitList(String text) => text
      .split(RegExp(r'\s*,\s*(?:and\s+)?|\s+and\s+|\s*&\s*', caseSensitive: false))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  /// Reads "3 pens" or "3x pens" as (3, "pens"). Defaults to a quantity of 1.
  static ({int quantity, String name}) quantity(String text) {
    final match = RegExp(
      r'^(\d{1,4}|an?|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|fifteen|twenty)\s*(?:x\s+|\s)\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(text.trim());
    if (match == null) return (quantity: 1, name: text.trim());
    return (quantity: number(match[1]!) ?? 1, name: match[2]!.trim());
  }
}
