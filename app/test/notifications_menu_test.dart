import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/data/repository.dart';
import 'package:app/core/models/role.dart';
import 'package:app/features/notifications/notifications_screen.dart';
import 'package:app/features/shell/app_shell.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<RestaurantRepository> pumpShell(
    WidgetTester tester,
    UserRole role,
  ) async {
    final repository = await RestaurantRepository.load(
      watchConnectivity: false,
    );
    addTearDown(repository.dispose);
    repository.loginAs(role);
    await tester.pumpWidget(
      ChangeNotifierProvider<RestaurantRepository>.value(
        value: repository,
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.pumpAndSettle();
    return repository;
  }

  for (final role in [UserRole.cashier, UserRole.waiter, UserRole.cook]) {
    testWidgets('${role.name} ve Notificaciones en la barra inferior', (
      tester,
    ) async {
      await pumpShell(tester, role);

      final menu = find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Notificaciones'),
      );
      expect(menu, findsOneWidget);

      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(find.byType(NotificationsScreen), findsOneWidget);
      expect(find.text('Pedido cobrado'), findsOneWidget);
      expect(find.text('Cierre de caja'), findsNothing);
    });
  }

  testWidgets('el administrador ajusta los avisos desde Configuración', (
    tester,
  ) async {
    await pumpShell(tester, UserRole.admin);

    expect(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Notificaciones'),
      ),
      findsNothing,
    );
  });

  testWidgets('el administrador ve la categoría Cierre de caja', (
    tester,
  ) async {
    final repository = await RestaurantRepository.load(
      watchConnectivity: false,
    );
    addTearDown(repository.dispose);
    repository.loginAs(UserRole.admin);
    await tester.pumpWidget(
      ChangeNotifierProvider<RestaurantRepository>.value(
        value: repository,
        child: const MaterialApp(home: NotificationsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cierre de caja'), findsOneWidget);
  });
}
