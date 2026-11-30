import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/data/api_transport.dart';
import 'package:app/core/data/repository.dart';
import 'package:app/core/models/order.dart';
import 'package:app/core/services/auth_service.dart';

class _Recorded {
  const _Recorded(this.method, this.path, this.body);

  final String method;
  final String path;
  final Map<String, dynamic>? body;
}

class _TokenAuth extends AuthService {
  @override
  Future<bool> get isSignedIn async => true;

  @override
  Future<String> getIdToken() async => 'firebase-token';
}

class _RecordingFirestoreTransport extends FirestoreTransport {
  _RecordingFirestoreTransport(this.remoteOrders)
    : super(auth: _TokenAuth(), projectId: 'demo', tenantId: 'mania');

  final List<Map<String, dynamic>> remoteOrders;
  final requests = <_Recorded>[];

  @override
  Future<ApiResponse> send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool authorized = true,
  }) async {
    requests.add(_Recorded(method, path, body));
    if (method == 'GET' && path == '/api/orders') {
      return ApiResponse(200, jsonEncode({'orders': remoteOrders}));
    }
    return ApiResponse(200, '{}');
  }
}

Map<String, dynamic> localOrder({
  String status = 'preparing',
  bool synced = true,
}) {
  return {
    'id': 'o-app-1',
    'code': 'RM-20261129-1',
    'customerName': 'QA Mesa 1',
    'customerPhone': '3001234567',
    'type': 'table',
    'tableNumber': 1,
    'items': [
      {
        'menuItemId': 'demo-1',
        'name': 'Plato QA',
        'price': 1000,
        'quantity': 1,
        'emoji': '🍽️',
      },
    ],
    'subtotal': 1000,
    'tax': 0,
    'total': 1000,
    'status': status,
    'paymentStatus': 'pending',
    'paymentMethod': 'cash',
    'createdAt': '2026-11-29T10:00:00.000Z',
    'updatedAt': '2026-11-29T10:05:00.000Z',
    'source': 'app',
    'synced': synced,
    'inventoryDeducted': true,
    'auditLog': const [],
  };
}

Map<String, dynamic> remoteOrder() => {
  ...localOrder(status: 'ready'),
  'paymentStatus': 'paid',
  'updatedAt': '2026-11-29T10:09:00.000Z',
  'paidAt': '2026-11-29T10:09:00.000Z',
  'paidBy': 'u-cook',
  'paidByName': 'Cocinero QA',
  'updatedBy': 'u-cook',
  'updatedByName': 'Cocinero QA',
  'auditLog': const [],
};

Future<RestaurantRepository> _loadRepo({
  required _RecordingFirestoreTransport transport,
  Map<String, String> extraPrefs = const {},
  bool watchConnectivity = false,
}) async {
  SharedPreferences.setMockInitialValues({
    'rm_orders_v1': jsonEncode([localOrder()]),
    ...extraPrefs,
  });
  final repository = await RestaurantRepository.load(
    watchConnectivity: watchConnectivity,
    transport: transport,
    authService: _TokenAuth(),
  );
  return repository;
}

void main() {
  test('el estado remoto gana en pedidos creados desde la APK', () async {
    final transport = _RecordingFirestoreTransport([remoteOrder()]);
    final repository = await _loadRepo(transport: transport);
    addTearDown(repository.dispose);

    expect(repository.orderById('o-app-1')!.status, OrderStatus.preparing);

    await repository.pullServerOrders();

    final updated = repository.orderById('o-app-1')!;
    expect(updated.status, OrderStatus.ready);
    expect(updated.paymentStatus, PaymentStatus.paid);
    expect(updated.paidByName, 'Cocinero QA');
    expect(updated.source, 'app');
    expect(updated.updatedAt, DateTime.utc(2026, 11, 29, 10, 9));
    expect(
      updated.auditLog.map((entry) => entry.action),
      contains('Estado actualizado desde la web'),
    );
  });

  test('un pedido aún no sincronizado conserva su estado local', () async {
    final transport = _RecordingFirestoreTransport([remoteOrder()]);
    SharedPreferences.setMockInitialValues({
      'rm_orders_v1': jsonEncode([localOrder(synced: false)]),
    });
    final repository = await RestaurantRepository.load(
      watchConnectivity: false,
      transport: transport,
      authService: _TokenAuth(),
    );
    addTearDown(repository.dispose);

    await repository.pullServerOrders();

    final order = repository.orderById('o-app-1')!;
    expect(order.status, OrderStatus.preparing);
    expect(order.paymentStatus, PaymentStatus.pending);
    expect(order.synced, isFalse);
  });

  test('un cambio de estado pendiente de subir no es sobrescrito', () async {
    final transport = _RecordingFirestoreTransport([remoteOrder()]);
    final repository = await _loadRepo(
      transport: transport,
      extraPrefs: {
        'rm_pending_order_updates_v1': jsonEncode(['o-app-1']),
      },
    );
    addTearDown(repository.dispose);

    await repository.pullServerOrders();

    final order = repository.orderById('o-app-1')!;
    expect(order.status, OrderStatus.preparing);
    expect(order.paymentStatus, PaymentStatus.pending);
  });

  test('cambiar el estado publica el PATCH incluso en pedidos de la APK', () async {
    final transport = _RecordingFirestoreTransport([]);
    final repository = await _loadRepo(
      transport: transport,
      watchConnectivity: true,
    );
    addTearDown(repository.dispose);

    await repository.updateOrderStatus('o-app-1', OrderStatus.ready);

    final patches = transport.requests.where(
      (request) =>
          request.method == 'PATCH' && request.path == '/api/orders/o-app-1',
    );
    expect(patches, isNotEmpty);
    expect(patches.last.body?['status'], 'ready');
  });
}
