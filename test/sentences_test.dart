import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/core/utils/sentences.dart';

void main() {
  test('one sentence to a line', () {
    expect(
      sentences(
        'You arrive around 7:30 AM after the overnight bus: keep it easy. '
        'Carry some cash for small shops. Kept Day 1 light after the journey.',
      ),
      [
        'You arrive around 7:30 AM after the overnight bus: keep it easy.',
        'Carry some cash for small shops.',
        'Kept Day 1 light after the journey.',
      ],
    );
  });

  test('short ones and abbreviations stay in the line', () {
    expect(sentences('Best at sunrise over the valley. Go early.'), [
      'Best at sunrise over the valley. Go early.',
    ]);
    expect(sentences('The house of Dr. Ambedkar is a museum today.'), [
      'The house of Dr. Ambedkar is a museum today.',
    ]);
    expect(sentences('About Rs. 50 a head at the counter.'), hasLength(1));
    expect(sentences('  '), isEmpty);
  });

  test('Hindi sentences too', () {
    expect(
      sentences('सुबह जल्दी निकलें, धूप अच्छी मिलती है। छोटी दुकानों के लिए नकद रखें।'),
      hasLength(2),
    );
  });
}
