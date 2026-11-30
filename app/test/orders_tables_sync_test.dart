import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/data/api_transport.dart';
import 'package:app/core/data/repository.dart';
import 'package:app/core/models/order.dart';
import 'package:app/core/models/restaurant_table.dart';
import 'package:app/core/services/auth_service.dart';
import 'package:app/core/services/functions_client.dart';

class _Recorded {
  const _Recorded(this.method, this.path, this.body, this.query);

  final String method;
  final String path;
  final Map<String, dynamic>? body;
  final Map<String, String>? query;
}

class _TokenAuth extends AuthService {
  @override
  Future<bool> get isSignedIn async => true;

  @override
  Future<String> getIdToken() async => 'firebase-token';
}

class _LoginAuth extends AuthService {
  @override
  bool get hasApiKey => true;

  @override
  Future<String> signIn(String email, String password) async => 'uid-qa';

  @override
  Future<bool> get isSignedIn async => true;

  @override
  Future<String> getIdToken() async => 'firebase-token';
}

class _SyncTransport extends FirestoreTransport {
  _SyncTransport({this.remoteTables = const [], this.failTableWrites = false})
    : super(auth: _TokenAuth(), projectId: 'demo', tenantId: 'mania');

  final List<Map<String, dynamic>> remoteTables;
  bool failTableWrites;
  Map<String, dynamic>? allUser;
  Map<String, String> tenantNames = const {};
  final requests = <_Recorded>[];

  @override
  Future<ApiResponse> send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool authorized = true,
  }) async {
    requests.add(_Recorded(method, path, body, query));
    if (method == 'GET' && path == '/api/tables') {
      return ApiResponse(200, jsonEncode({'tables': remoteTables}));
    }
    if (path.startsWith('/api/tables/') && method == 'PATCH') {
      return ApiResponse(failTableWrites ? 500 : 200, '{}');
    }
    if (method == 'GET' && path == '/api/orders') {
      return ApiResponse(200, jsonEncode({'orders': const []}));
    }
    if (method == 'GET' && path.startsWith('/api/all-users/')) {
      return ApiResponse(200, jsonEncode({'allUser': allUser ?? {}}));
    }
    if (method == 'GET' && path.startsWith('/api/tenants/')) {
      final id = Uri.decodeComponent(path.split('/').last);
      return ApiResponse(
        200,
        jsonEncode({
          'tenant': {'name': tenantNames[id] ?? id},
        }),
      );
    }
    return ApiResponse(200, '{}');
  }
}

Future<RestaurantRepository> _load(_SyncTransport transport) async {
  final repository = await RestaurantRepository.load(
    watchConnectivity: true,
    transport: transport,
    authService: _TokenAuth(),
  );
  addTearDown(repository.dispose);
  return repository;
}

List<CartLine> _cart() => const [
  CartLine(
    menuItemId: 'item-ajiaco',
    name: 'Ajiaco',
    price: 32900,
    quantity: 1,
    emoji: '🍲',
  ),
];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('un pedido creado con red se publica en Firestore', () async {
    final transport = _SyncTransport();
    final repository = await _load(transport);

    final order = await repository.createOrder(
      lines: _cart(),
      customerName: 'Ana Pérez',
      customerPhone: '300 123 4567',
      type: OrderType.pickup,
    );

    expect(order.synced, isFalse);
    await repository.syncPendingOrders();

    final posts = transport.requests.where(
      (request) => request.method == 'POST' && request.path == '/api/orders',
    );
    expect(posts, hasLength(1));
    expect(posts.single.query?['id'], order.id);
    expect(posts.single.body?['source'], 'app');
    expect(repository.orderById(order.id)?.synced, isTrue);
    expect(repository.pendingSyncCount, 0);
  });

  test('crear pedido de mesa publica el estado de la mesa', () async {
    final transport = _SyncTransport();
    final repository = await _load(transport);
    await repository.updateSettings(
      repository.settings.copyWith(tableCount: 10),
      publishToWeb: false,
    );

    final order = await repository.createOrder(
      lines: _cart(),
      type: OrderType.table,
      tableNumber: 4,
    );
    await repository.syncPendingOrders();

    final tablePatch = transport.requests.lastWhere(
      (request) =>
          request.method == 'PATCH' && request.path == '/api/tables/table-4',
    );
    expect(tablePatch.body?['status'], 'esperandoPedido');
    expect(tablePatch.body?['currentOrderId'], order.id);
  });

  test('cambiar el estado de una mesa publica PATCH parcial', () async {
    final transport = _SyncTransport();
    final repository = await _load(transport);

    await repository.updateTableStatus(3, TableStatus.ocupada);

    final patch = transport.requests.lastWhere(
      (request) =>
          request.method == 'PATCH' && request.path == '/api/tables/table-3',
    );
    expect(patch.body?['number'], 3);
    expect(patch.body?['status'], 'ocupada');
  });

  test('un cambio de mesa pendiente no es sobrescrito por el pull', () async {
    final transport = _SyncTransport(
      failTableWrites: true,
      remoteTables: [
        {
          'id': 'table-2',
          'number': 2,
          'status': 'libre',
          'capacity': 4,
          'currentOrderId': null,
        },
      ],
    );
    SharedPreferences.setMockInitialValues({
      'rm_orders_v1': jsonEncode([
        {
          'id': 'o-local',
          'type': 'table',
          'tableNumber': 2,
          'status': 'preparing',
          'paymentStatus': 'pending',
          'createdAt': '2026-11-29T10:00:00.000Z',
        },
      ]),
      'rm_tables_v1': jsonEncode([
        {
          'id': 'table-2',
          'number': 2,
          'status': 'ocupada',
          'capacity': 4,
          'currentOrderId': 'o-local',
        },
      ]),
      'rm_pending_table_updates_v1': jsonEncode(['table-2']),
    });
    final repository = await _load(transport);

    await repository.pullServerTables();

    expect(repository.tableByNumber(2)?.status, TableStatus.ocupada);
    expect(repository.tableByNumber(2)?.currentOrderId, 'o-local');
  });

  test('ampliar el número de mesas publica las mesas nuevas', () async {
    final transport = _SyncTransport();
    final repository = await _load(transport);

    await repository.updateSettings(
      repository.settings.copyWith(tableCount: 12),
      publishToWeb: false,
    );

    for (final number in [11, 12]) {
      expect(
        transport.requests.any(
          (request) =>
              request.method == 'PATCH' &&
              request.path == '/api/tables/table-$number' &&
              request.body?['status'] == 'libre',
        ),
        isTrue,
      );
    }
  });

  test('el pull no resucita mesas retiradas en ajustes', () async {
    final transport = _SyncTransport(
      remoteTables: [
        {
          'id': 'table-12',
          'number': 12,
          'status': 'libre',
          'capacity': 4,
          'currentOrderId': null,
        },
      ],
    );
    final repository = await _load(transport);
    await repository.updateSettings(
      repository.settings.copyWith(tableCount: 10),
      publishToWeb: false,
    );

    await repository.pullServerTables();

    expect(repository.tableByNumber(12), isNull);
  });

  test('el pull incorpora mesas que solo existen en Firestore', () async {
    final transport = _SyncTransport(
      remoteTables: [
        {
          'id': 'table-12',
          'number': 12,
          'status': 'esperandoPedido',
          'capacity': 6,
          'currentOrderId': 'o-remoto',
        },
      ],
    );
    final repository = await _load(transport);

    await repository.pullServerTables();

    final table = repository.tableByNumber(12);
    expect(table, isNotNull);
    expect(table!.status, TableStatus.esperandoPedido);
    expect(table.capacity, 6);
    expect(table.currentOrderId, 'o-remoto');
  });

  test('un PATCH fallido deja la mesa en la cola y se reintenta', () async {
    final transport = _SyncTransport(failTableWrites: true);
    final repository = await _load(transport);
    final prefs = await SharedPreferences.getInstance();

    await repository.updateTableStatus(5, TableStatus.ocupada);
    expect(
      jsonDecode(prefs.getString('rm_pending_table_updates_v1') ?? '[]'),
      contains('table-5'),
    );

    transport.failTableWrites = false;
    await repository.refreshAll();

    expect(
      jsonDecode(prefs.getString('rm_pending_table_updates_v1') ?? '[]'),
      isEmpty,
    );
    expect(
      transport.requests.any(
        (request) =>
            request.method == 'PATCH' && request.path == '/api/tables/table-5',
      ),
      isTrue,
    );
  });

  test(
    'el selector recibe el restaurante, no el nombre de la persona',
    () async {
      final transport = _SyncTransport()
        ..allUser = {
          'memberships': [
            {
              'tenantId': 'los-pollos-hermanos',
              'role': 'admin',
              'name': 'soy yo',
              'email': 'castellanoseloy@gmail.com',
            },
            {
              'tenantId': 'mis-papitas',
              'role': 'cook',
              'name': 'eloy',
              'email': 'castellanoseloy@gmail.com',
            },
          ],
        }
        ..tenantNames = {
          'los-pollos-hermanos': 'los pollos hermanos',
          'mis-papitas': 'mis papitas',
        };
      final repository = await RestaurantRepository.load(
        watchConnectivity: true,
        authService: _LoginAuth(),
        transport: transport,
        functionsClient: FunctionsClient(call: (_, _) async => null),
      );
      addTearDown(repository.dispose);

      try {
        await repository.loginWithFirebase(
          'castellanoseloy@gmail.com',
          'clave',
        );
        fail('una cuenta con dos restaurantes debe pedir selección');
      } on TenantSelectionRequiredException catch (error) {
        expect(
          error.memberships.map((membership) => membership.tenantName).toList(),
          ['los pollos hermanos', 'mis papitas'],
        );
        expect(error.memberships.first.name, 'soy yo');
        expect(error.memberships.last.name, 'eloy');
      }
    },
  );
}
