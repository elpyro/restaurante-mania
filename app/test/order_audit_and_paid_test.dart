import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/data/api_transport.dart';
import 'package:app/core/data/repository.dart';
import 'package:app/core/models/order.dart';
import 'package:app/core/services/auth_service.dart';
import 'package:app/core/services/notification_service.dart';

class _TokenAuth extends AuthService {
  @override
  Future<bool> get isSignedIn async => true;

  @override
  Future<String> getIdToken() async => 'firebase-token';
}

class _Transport extends FirestoreTransport {
  _Transport(this.remoteOrders)
    : super(auth: _TokenAuth(), projectId: 'demo', tenantId: 'mania');

  final List<Map<String, dynamic>> remoteOrders;

  @override
  Future<ApiResponse> send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool authorized = true,
  }) async {
    if (method == 'GET' && path == '/api/orders') {
      return ApiResponse(200, jsonEncode({'orders': remoteOrders}));
    }
    return ApiResponse(200, '{}');
  }
}

Map<String, dynamic> _order({
  required String status,
  required String updatedAt,
  required List<Map<String, dynamic>> auditLog,
  String paymentStatus = 'pending',
}) =>
    {
      'id': 'o-audit-1',
      'code': 'RM-AUDIT-1',
      'customerName': 'QA Auditoría',
      'customerPhone': '3001234567',
      'type': 'pickup',
      'tableNumber': null,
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
      'paymentStatus': paymentStatus,
      'paymentMethod': 'cash',
      'createdAt': '2026-11-29T10:00:00.000Z',
      'updatedAt': updatedAt,
      'source': 'app',
      'synced': true,
      'inventoryDeducted': true,
      'auditLog': auditLog,
    };

Map<String, dynamic> _entry(String action, String timestamp) => {
      'action': action,
      'timestamp': timestamp,
      'actorName': 'QA',
      'detail': '$action QA',
    };

Future<RestaurantRepository> _load(
  List<Map<String, dynamic>> remoteOrders,
  Map<String, dynamic> local,
) async {
  SharedPreferences.setMockInitialValues({
    'rm_orders_v1': jsonEncode([local]),
  });
  final repository = await RestaurantRepository.load(
    watchConnectivity: false,
    transport: _Transport(remoteOrders),
    authService: _TokenAuth(),
  );
  addTearDown(repository.dispose);
  return repository;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('mergeOrderAudits conserva entradas de ambos lados sin duplicados', () {
    final older = OrderAuditEntry(
      action: 'Pedido creado',
      timestamp: DateTime.utc(2026, 11, 29, 10),
    );
    final newer = OrderAuditEntry(
      action: 'Estado actualizado',
      timestamp: DateTime.utc(2026, 11, 29, 10, 5),
      detail: 'Pendiente → Preparando',
    );
    final merged = mergeOrderAudits([older, newer], [older]);

    expect(merged, hasLength(2));
    expect(merged.first.action, 'Pedido creado');
    expect(merged.last.action, 'Estado actualizado');
  });

  test('un pull con auditoría remota vieja no borra la auditoría local', () async {
    final created = _entry('Pedido creado', '2026-11-29T10:00:00.000Z');
    final localChange = _entry(
      'Estado actualizado',
      '2026-11-29T10:10:00.000Z',
    );
    final repository = await _load(
      [
        _order(
          status: 'ready',
          updatedAt: '2026-11-29T10:09:00.000Z',
          auditLog: [created],
        ),
      ],
      _order(
        status: 'preparing',
        updatedAt: '2026-11-29T10:10:00.000Z',
        auditLog: [created, localChange],
      ),
    );

    await repository.pullServerOrders();

    final order = repository.orderById('o-audit-1')!;
    expect(order.status, OrderStatus.preparing);
    expect(
      order.auditLog.map((entry) => entry.action),
      contains('Estado actualizado'),
    );
    expect(order.auditLog, hasLength(2));
  });

  test('un cambio remoto reciente gana pero conserva la auditoría local', () async {
    final created = _entry('Pedido creado', '2026-11-29T10:00:00.000Z');
    final localChange = _entry(
      'Estado actualizado',
      '2026-11-29T10:10:00.000Z',
    );
    final repository = await _load(
      [
        _order(
          status: 'ready',
          updatedAt: '2026-11-29T10:12:00.000Z',
          auditLog: [created],
        ),
      ],
      _order(
        status: 'preparing',
        updatedAt: '2026-11-29T10:10:00.000Z',
        auditLog: [created, localChange],
      ),
    );

    await repository.pullServerOrders();

    final order = repository.orderById('o-audit-1')!;
    expect(order.status, OrderStatus.ready);
    expect(
      order.auditLog.map((entry) => entry.action),
      contains('Estado actualizado'),
    );
  });

  test('el aviso de cobro usa campana, prioridad alta y filtro de cobrados', () async {
    const type = AppNotificationType.paidOrder;
    expect(type.value, 'paid_order');
    expect(type.label, 'Pedido cobrado');
    expect(type.orderFilter, 'paid');

    SharedPreferences.setMockInitialValues({});
    final preferences = await NotificationPreferences.load();
    expect(preferences.isEnabled(type), isTrue);
    expect(preferences.toneFor(type), NotificationTone.bell);
    expect(preferences.importanceFor(type), NotificationImportance.high);
  });

  test('Functions publica paid_order a todos los roles menos al autor', () {
    final first = Platform.script.resolve('../firebase/functions/src/index.ts');
    final second = Platform.script.resolve(
      '../../firebase/functions/src/index.ts',
    );
    final uri = File.fromUri(first).existsSync() ? first : second;
    final source = File.fromUri(uri).readAsStringSync();

    expect(
      source,
      contains('paid_order: ["admin", "cashier", "waiter", "cook"]'),
    );
    expect(source, contains('export const notifyOrderPaid'));
    expect(source, contains('"paidBy",\n        "lastChangedBy",\n        "updatedBy"'));
  });
}
