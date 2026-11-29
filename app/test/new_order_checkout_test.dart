import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/data/repository.dart';
import 'package:app/core/data/seed_data.dart';
import 'package:app/features/orders/new_order_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('confirmar pedido predetermina En mesa cuando hay mesas', (
    tester,
  ) async {
    // El widget usa CachedNetworkImage: sin red, sus reintentos mantienen
    // frames pendientes y pumpAndSettle nunca termina. Semilla sin URLs.
    SharedPreferences.setMockInitialValues({
      'rm_menu_items_v1': jsonEncode(
        SeedData.menuItemsWithRecipes()
            .map((item) => item.copyWith(imageUrl: '').toJson())
            .toList(),
      ),
    });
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
    // CachedNetworkImage mantiene reintentos periódicos: pump finito en vez
    // de esperar a que no quede ningún frame programado.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Agregar').first);
    // CachedNetworkImage mantiene reintentos periódicos: pump finito en vez
    // de esperar a que no quede ningún frame programado.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Continuar'));
    // CachedNetworkImage mantiene reintentos periódicos: pump finito en vez
    // de esperar a que no quede ningún frame programado.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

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
