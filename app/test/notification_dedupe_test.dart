import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/notification_service.dart';

void main() {
  test('FCM y polling comparten la misma clave de dedupe', () {
    const fcm = 'new_order:tenant-1:order-9:1760000000000';
    const local = 'new_order:tenant-1:order-9:local';

    expect(
      NotificationService.dedupeKey(fcm),
      'new_order:tenant-1:order-9',
    );
    expect(
      NotificationService.dedupeKey(local),
      NotificationService.dedupeKey(fcm),
    );
  });

  test('Pedido cobrado FCM y local comparten la misma clave de dedupe', () {
    const fcm = 'paid_order:tenant-1:order-9:2026-11-30T08:27:24.051096';
    const local = 'paid_order:tenant-1:order-9:local';

    expect(
      NotificationService.dedupeKey(fcm),
      'paid_order:tenant-1:order-9',
    );
    expect(
      NotificationService.dedupeKey(local),
      NotificationService.dedupeKey(fcm),
    );
  });

  test('Todos los tipos de aviso comparten clave entre FCM y polling', () {
    for (final type in AppNotificationType.values) {
      final fcm = '${type.value}:tenant-1:order-9:1760000000000';
      final local = '${type.value}:tenant-1:order-9:local';
      expect(
        NotificationService.dedupeKey(fcm),
        NotificationService.dedupeKey(local),
        reason: type.value,
      );
    }
  });

  test('la clave respeta tipo, tenant e identificador', () {
    expect(
      NotificationService.dedupeKey('low_stock:t1:cafe:123'),
      isNot(NotificationService.dedupeKey('low_stock:t2:cafe:123')),
    );
    expect(
      NotificationService.dedupeKey('out_of_stock:t1:cafe:123'),
      isNot(NotificationService.dedupeKey('low_stock:t1:cafe:123')),
    );
    expect(
      NotificationService.dedupeKey('evento-sin-formato'),
      'evento-sin-formato',
    );
  });
}
