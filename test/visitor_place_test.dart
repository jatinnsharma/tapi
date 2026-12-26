import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/features/locations/domain/visitor_place.dart';

void main() {
  test('army and government places are left out', () {
    for (final name in [
      '14 Corps',
      'XIV Corps',
      'Punjab Regimental Centre',
      'Police Lines',
      'ITBP Camp',
      'Allahabad High Court',
      'Brigade HQ',
    ]) {
      expect(isVisitorPlace(name), isFalse, reason: name);
    }
  });

  test('memorials, museums and ordinary places stay', () {
    for (final name in [
      'Leh Palace',
      'Kargil War Memorial',
      'Hall of Fame',
      'Army Museum',
      'Police Memorial Park',
      'Shanti Stupa',
      'Corbett Waterfall',
      'Armenian Church',
      'नमग्याल त्सेमो गोम्पा',
    ]) {
      expect(isVisitorPlace(name), isTrue, reason: name);
    }
  });

  test('a name nobody can read is not used when there is another', () {
    expect(readableName({'name': 'آئی بیکس چوک'}), isNull);
    expect(
      readableName({'name': 'آئی بیکس چوک', 'name:en': ' Ibex Chowk '}),
      'Ibex Chowk',
    );
    expect(readableName({'name': 'লেহ', 'name:hi': 'लेह'}), 'लेह');
    expect(readableName({'name': 'Leh Palace'}), 'Leh Palace');
    expect(readableName({}), isNull);
  });
}
