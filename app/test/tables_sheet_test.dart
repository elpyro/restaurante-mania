import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/data/repository.dart';
import 'package:app/core/models/role.dart';
import 'package:app/features/tables/tables_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('La ficha de mesa se desplaza hasta Tomar pedido', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = await RestaurantRepository.load(
      watchConnectivity: false,
    );
    addTearDown(repository.dispose);
    repository.loginAs(UserRole.admin);

    await tester.pumpWidget(
      ChangeNotifierProvider<RestaurantRepository>.value(
        value: repository,
        child: const MaterialApp(home: TablesScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final number = repository.tables.first.number;
    await tester.tap(find.text('Mesa $number').first);
    await tester.pumpAndSettle();

    expect(find.text('Tomar pedido'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('Tomar pedido'),
        matching: find.byType(SingleChildScrollView),
      ),
      findsOneWidget,
    );
  });
}
