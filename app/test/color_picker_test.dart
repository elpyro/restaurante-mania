import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/appearance/appearance_screen.dart';

void main() {
  test('el toque en el cuadro HSV calcula saturación y brillo reales', () {
    final sv = colorPickerSV(
      const Offset(25, 128),
      const Size(100, 160),
    );

    expect(sv.saturation, closeTo(0.25, 0.001));
    expect(sv.value, closeTo(0.2, 0.001));
  });

  test('el indicador baja cuando el brillo elegido es bajo', () {
    final alignment = colorPickerAlignment(
      colorPickerSV(const Offset(25, 128), const Size(100, 160)),
    );

    expect(alignment.x, closeTo(-0.5, 0.001));
    expect(alignment.y, greaterThan(0));
  });

  test('el indicador sube cuando el brillo elegido es alto', () {
    final alignment = colorPickerAlignment(
      colorPickerSV(const Offset(75, 16), const Size(100, 160)),
    );

    expect(alignment.x, closeTo(0.5, 0.001));
    expect(alignment.y, lessThan(0));
  });
}
