import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/data/repository.dart';
import 'package:app/features/auth/login_screen.dart';
import 'package:app/core/models/role.dart';
import 'package:app/core/widgets/common.dart';
import 'package:app/features/dashboard/dashboard_screen.dart';
import 'package:app/features/inventory_losses/inventory_losses_screen.dart';
import 'package:app/features/menu/menu_admin_screen.dart';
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
    expect(ingredientCard.value, isNull);
    expect(ingredientCard.lines.map((line) => line.label), [
      'registrados',
      'bajos',
      'agotados',
    ]);
    expect(
      ingredientCard.lines.map((line) => line.value).join('/'),
      '${repository.ingredients.length}/'
      '${repository.lowStockIngredients.length}/'
      '${repository.ingredients.where((i) => i.stock <= 0).length}',
    );
    // Los números se pintan con peso 800 para que destaquen sobre el texto.
    final row = tester.widget<Row>(
      find.ancestor(of: find.text('registrados'), matching: find.byType(Row)),
    );
    expect((row.children.first as Text).style?.fontWeight, FontWeight.w800);
  });

  testWidgets('Ver página web apunta a la apariencia en Configuración', (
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
    expect(find.text('Cambiar apariencia en Configuración'), findsWidgets);
    await tester.tap(find.text('Ver página web'));
    await tester.pumpAndSettle();

    expect(find.text('Página web del restaurante'), findsOneWidget);
    expect(
      find.text(
        'El enlace público estará disponible cuando termine la configuración de hosting. '
        'Cambiar apariencia en Configuración.',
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
        name: 'soy yo',
        tenantName: 'los pollos hermanos',
      ),
      const TenantMembership(
        tenantId: 'mis-papitas',
        role: 'cook',
        name: 'eloy',
        tenantName: 'mis papitas',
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
    expect(find.text('soy yo · Administrador'), findsNothing);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text('mis papitas · Cocinero'), findsWidgets);
    expect(find.text('eloy · Cocinero'), findsNothing);

    await tester.tap(find.text('mis papitas · Cocinero').last);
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

  testWidgets(
    'El editor de producto sube Ingredientes por porción y quita emoji y SKU',
    (tester) async {
      final repository = await loadRepository();
      repository.loginAs(UserRole.admin);
      await pumpScreen(
        tester,
        repository,
        const MenuAdminScreen(showAppBar: true),
      );

      await tester.tap(find.text('Nuevo plato'));
      await tester.pumpAndSettle();

      expect(find.text('Emoji'), findsNothing);
      expect(find.text('SKU'), findsNothing);
      expect(find.text('Ingredientes por porción'), findsOneWidget);
      expect(
        find.text('Receta y preparación (Visto solo por cocina)'),
        findsOneWidget,
      );
      expect(find.text('Favorito'), findsOneWidget);
      expect(find.text('Se muestra en el carrusel de la web'), findsOneWidget);
      expect(find.text('Guardar'), findsOneWidget);
    },
  );

  testWidgets('La cantidad de la receta usa la unidad del ingrediente', (
    tester,
  ) async {
    final repository = await loadRepository();
    repository.loginAs(UserRole.admin);
    await pumpScreen(
      tester,
      repository,
      const MenuAdminScreen(showAppBar: true),
    );

    await tester.tap(find.text('Nuevo plato'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ingredientes por porción'));
    await tester.pumpAndSettle();

    String labelFor(String unit) =>
        '${unit[0].toUpperCase()}${unit.substring(1)} por porción';

    final first = repository.ingredients.first;
    expect(find.text(labelFor(first.unit.label)), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    final second = repository.ingredients[1];
    await tester.tap(find.text(second.name).last);
    await tester.pumpAndSettle();
    expect(find.text(labelFor(second.unit.label)), findsOneWidget);
  });

  testWidgets('El editor guarda el plato como favorito', (tester) async {
    final repository = await loadRepository();
    repository.loginAs(UserRole.admin);
    await pumpScreen(
      tester,
      repository,
      const MenuAdminScreen(showAppBar: true),
    );

    await tester.tap(find.text('Nuevo plato'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('Nombre *'), 'Plato favorito');
    await tester.enterText(_field('Precio *'), '15000');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar').last);
    await tester.pumpAndSettle();

    expect(
      repository.menuItems.where((item) => item.name == 'Plato favorito'),
      hasLength(1),
    );
    expect(
      repository.menuItems
          .firstWhere((item) => item.name == 'Plato favorito')
          .featured,
      isTrue,
    );
  });

  testWidgets('La receta puede crear un ingrediente que aún no existe', (
    tester,
  ) async {
    final repository = await loadRepository();
    repository.loginAs(UserRole.admin);
    await pumpScreen(
      tester,
      repository,
      const MenuAdminScreen(showAppBar: true),
    );

    await tester.tap(find.text('Nuevo plato'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ingredientes por porción'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crear ingrediente'));
    await tester.pumpAndSettle();

    expect(find.text('Nuevo ingrediente'), findsOneWidget);
    await tester.enterText(_field('Nombre *').last, 'Aji dulce');
    await tester.enterText(_field('Stock actual *').last, '100');
    await tester.enterText(_field('Stock mínimo *').last, '10');
    await tester.tap(find.text('Guardar').last);
    await tester.pumpAndSettle();

    expect(
      repository.ingredients.map((ingredient) => ingredient.name),
      contains('Aji dulce'),
    );
    expect(find.text('Aji dulce'), findsWidgets);
    await tester.tap(find.text('Agregar'));
    await tester.pumpAndSettle();
    expect(find.text('1 ingrediente(s) en la receta'), findsOneWidget);
  });

  testWidgets('La ayuda de pérdidas explica el descuento del inventario', (
    tester,
  ) async {
    final repository = await loadRepository();
    repository.loginAs(UserRole.admin);
    await pumpScreen(tester, repository, const RegisterLossScreen());

    expect(
      find.textContaining(
        'Registra pérdidas de ingredientes para descontarlas del inventario',
      ),
      findsOneWidget,
    );

    await pumpScreen(tester, repository, const InventoryLossesScreen());
    expect(
      find.textContaining(
        'Registra pérdidas de ingredientes para descontarlas del inventario',
      ),
      findsOneWidget,
    );
  });

  testWidgets('El Inicio del administrador cabe en una pantalla pequeña', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = await loadRepository();
    repository.loginAs(UserRole.admin);
    await tester.pumpWidget(
      ChangeNotifierProvider<RestaurantRepository>.value(
        value: repository,
        child: const MaterialApp(
          home: DashboardScreen(onNavigate: _noopNavigate),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

void _noopNavigate(_) {}
