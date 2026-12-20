import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/duo_laptop.dart';

Map<String, Object> hinge(double angle, {bool horizontal = true}) => {
  'available': true,
  'status': 2,
  'angle': angle,
  'foldX': horizontal ? 0.0 : 462.0,
  'foldY': horizontal ? 657.0 : 0.0,
  'foldWidth': horizontal ? 924.0 : 0.0,
  'foldHeight': horizontal ? 0.0 : 1314.0,
};

void main() {
  const tall = Size(924, 1314);

  test('a horizontal fold between 80 and 140 degrees is laptop posture', () {
    final posture = DuoLaptopPosture();
    for (final angle in [80.0, 110.0, 140.0]) {
      posture.onHinge(hinge(angle));
      expect(posture.splitFor(tall), 657, reason: '$angle degrees');
    }
    for (final angle in [79.0, 141.0]) {
      final fresh = DuoLaptopPosture()..onHinge(hinge(angle));
      expect(fresh.splitFor(tall), isNull, reason: '$angle degrees');
    }
  });

  test('once in laptop posture, the range widens by 5 degrees', () {
    final posture = DuoLaptopPosture();
    posture.onHinge(hinge(110));
    posture.onHinge(hinge(76));
    expect(posture.fold.value, isNotNull);
    posture.onHinge(hinge(144));
    expect(posture.fold.value, isNotNull);
    posture.onHinge(hinge(146));
    expect(posture.fold.value, isNull);
    // Back out of the posture, the narrow range applies again.
    posture.onHinge(hinge(77));
    expect(posture.fold.value, isNull);
  });

  test(
    'book posture, closed hinges and devices without one are not laptop',
    () {
      final posture = DuoLaptopPosture();
      posture.onHinge(hinge(110, horizontal: false));
      expect(posture.fold.value, isNull);
      posture.onHinge(hinge(0));
      expect(posture.fold.value, isNull);
      posture.onHinge({'available': false});
      expect(posture.fold.value, isNull);
      posture.onHinge(null);
      expect(posture.fold.value, isNull);
    },
  );

  test('the split needs the fold across the window, near its middle', () {
    final posture = DuoLaptopPosture();
    posture.onHinge(hinge(110));
    expect(posture.splitFor(tall), 657);
    // A window wider than the fold line reaches.
    expect(posture.splitFor(const Size(1000, 1314)), isNull);
    // The fold at the edge of a short window.
    expect(posture.splitFor(const Size(924, 700)), isNull);
  });
}
