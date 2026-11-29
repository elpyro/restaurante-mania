import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/data/repository.dart';
import 'package:app/features/auth/login_screen.dart';
import 'package:app/core/models/role.dart';
import 'package:app/core/widgets/common.dart';
import 'package:app/features/dashboard/dashboard_screen.dart';
import 'package:app/features/settings/settings_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<RestaurantRepository> loadRepository() async {
    final repository = await RestaurantRepository.load(
      watchConnectivity: false,
    );
    addTearDown(repository.dispose);
    return repository;
  }

  Future<void> pumpScreen(
    WidgetTester tester,
    RestaurantRepository repository,
    Widget child,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ChangeNotifierProvider<RestaurantRepository>.value(
        value: repository,
        child: MaterialApp(home: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('el Inicio del administrador pone Menú y Ingredientes primero', (
    tester,
  ) async {
    final repository = await loadRepository();
    repository.loginAs(UserRole.admin);
    await pumpScreen(
      tester,
      repository,
      const DashboardScreen(onNavigate: _noopNavigate),
    );

    expect(
      tester.widgetList<StatCard>(find.byType(StatCard)).map((c) => c.label),
      [
        'Menú',
        'Ingredientes',
        'Ventas hoy',
        'Pedidos por cobrar',
        'En preparación',
        'Pedidos listos',
        'Ingredientes agotados',
        'Mesas ocupadas',
        'Ver página web',
      ],
    );
  });

  testWidgets('IngredientesResume muestra registrados, bajos y agotados', (
    tester,
  ) async {
    final repository = await loadRepository();
    repository.loginAs(UserRole.admin);
    await pumpScreen(
      tester,
      repository,
      const DashboardScreen(onNavigate: _noopNavigate),
    );

    final ingredientCard = tester
        .widgetList<StatCard>(find.byType(StatCard))
        .firstWhere((card) => card.label == 'Ingredientes');
    final subtitle = ingredientCard.subtitle ?? '';
    expect(subtitle, contains('registrados'));
    expect(subtitle, contains('bajos'));
    expect(subtitle, contains('agotados'));
  });

  testWidgets('Ver página web avisa que el hosting está en proceso', (
    tester,
  ) async {
    final repository = await loadRepository();
    repository.loginAs(UserRole.admin);
    await pumpScreen(
      tester,
      repository,
      const DashboardScreen(onNavigate: _noopNavigate),
    );

    expect(repository.publicWebUrl, isEmpty);
    await tester.tap(find.text('Ver página web'));
    await tester.pumpAndSettle();

    expect(find.text('Página web del restaurante'), findsOneWidget);
    expect(
      find.text(
        'El enlace público estará disponible cuando termine la configuración de hosting. '
        'Información de hosting en proceso.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Entendido'));
    await tester.pumpAndSettle();
    expect(find.text('Página web del restaurante'), findsNothing);
  });

  test('el enlace público usa /menu y el prefijo del tenant', () async {
    final mania = await loadRepository();
    expect(mania.publicWebUrl, isEmpty);
    await mania.updateServerUrl('https://qa.example.com//');
    expect(mania.publicWebUrl, 'https://qa.example.com/menu');

    final otro = await RestaurantRepository.load(
      watchConnectivity: false,
      tenantId: 'fuego',
    );
    addTearDown(otro.dispose);
    await otro.updateServerUrl('https://qa.example.com');
    expect(otro.publicWebUrl, 'https://qa.example.com/menu/restaurante-fuego');
  });

  testWidgets('el selector de restaurante muestra nombre y rol en español', (
    tester,
  ) async {
    String? chosen;
    final memberships = [
      const TenantMembership(
        tenantId: 'los-pollos-hermanos',
        role: 'admin',
        name: 'los pollos hermanos',
      ),
      const TenantMembership(
        tenantId: 'mis-papitas',
        role: 'cook',
        name: 'mis-papitas',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => FilledButton(
            onPressed: () async {
              chosen = await showRestaurantPicker(
                context: context,
                memberships: memberships,
              );
            },
            child: const Text('Elegir'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Elegir'));
    await tester.pumpAndSettle();

    expect(find.text('Selecciona el restaurante'), findsOneWidget);
    expect(find.text('los pollos hermanos · Administrador'), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text('mis-papitas · Cocinero'), findsWidgets);

    await tester.tap(find.text('mis-papitas · Cocinero').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(chosen, 'mis-papitas');
  });

  testWidgets('Configuración abre todos los acordeones cerrados', (
    tester,
  ) async {
    final repository = await loadRepository();
    await pumpScreen(tester, repository, const SettingsScreen());

    final tiles = tester.widgetList<ExpansionTile>(find.byType(ExpansionTile));
    expect(tiles, isNotEmpty);
    expect(tiles.map((tile) => tile.initiallyExpanded), everyElement(isFalse));
    expect(find.text('Apariencia de la web'), findsOneWidget);
    expect(find.text('Apariencia'), findsNothing);
  });
}

void _noopNavigate(_) {}
