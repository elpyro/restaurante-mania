import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/data/repository.dart';
import 'package:app/features/orders/new_order_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('confirmar pedido predetermina En mesa cuando hay mesas', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = await RestaurantRepository.load(
      watchConnectivity: false,
    );
    addTearDown(repository.dispose);
    await repository.updateSettings(
      repository.settings.copyWith(
        tableCount: 4,
        deliveryOptions: const {
          'pickup': true,
          'delivery': true,
          'table': true,
        },
      ),
      publishToWeb: false,
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<RestaurantRepository>.value(
        value: repository,
        child: const MaterialApp(home: NewOrderScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Agregar').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();

    expect(find.text('Confirmar pedido'), findsOneWidget);

    final mesa = find.widgetWithText(ChoiceChip, 'En mesa');
    final recoger = find.widgetWithText(ChoiceChip, 'Para recoger');
    expect(mesa, findsOneWidget);
    expect(recoger, findsOneWidget);
    expect(tester.widget<ChoiceChip>(mesa).selected, isTrue);
    expect(tester.widget<ChoiceChip>(recoger).selected, isFalse);
    expect(
      tester.getTopLeft(mesa).dx,
      lessThan(tester.getTopLeft(recoger).dx),
    );
  });
}
