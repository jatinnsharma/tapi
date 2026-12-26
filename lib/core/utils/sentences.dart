/// A dot that doesn't end a sentence: "Dr. Ambedkar", "Rs. 50".
final _abbreviated = RegExp(
  r'\b(Dr|Mr|Mrs|Ms|St|Sh|Smt|Rs|No|vs|approx|e\.g|i\.e)\.$',
);

/// [text] with one sentence to a line, so a long tip can be read at a
/// glance. A very short one ("Go early.") stays with the one before it.
List<String> sentences(String text) {
  final out = <String>[];
  for (final piece in text.trim().split(
    RegExp(r'(?<=[.!?।])\s+(?=[A-Z\u0900-\u097F"“(])'),
  )) {
    if (out.isNotEmpty &&
        (piece.length < 18 || _abbreviated.hasMatch(out.last))) {
      out.last = '${out.last} $piece';
    } else if (piece.isNotEmpty) {
      out.add(piece);
    }
  }
  return out;
}
