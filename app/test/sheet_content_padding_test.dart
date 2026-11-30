import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/widgets/common.dart';

void main() {
  testWidgets('SheetContent suma la barra del sistema al espacio del teclado', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(
          viewPadding: EdgeInsets.only(bottom: 34),
          viewInsets: EdgeInsets.only(bottom: 300),
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Material(
            child: SheetContent(child: Text('Confirmar pago')),
          ),
        ),
      ),
    );

    final padding = tester
        .widget<AnimatedPadding>(find.byType(AnimatedPadding))
        .padding
        .resolve(TextDirection.ltr);
    expect(padding.bottom, 334);
  });

  testWidgets('el modal de pago usa el mismo margen inferior compartido', (
    tester,
  ) async {
    late double inset;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          viewPadding: EdgeInsets.only(bottom: 34),
          viewInsets: EdgeInsets.only(bottom: 18),
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (context) {
              inset = sheetBottomInset(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    expect(inset, 52);
  });
}
