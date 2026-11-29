import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/data/api_transport.dart';
import 'package:app/core/data/repository.dart';
import 'package:app/core/services/auth_service.dart';

class _RecordedRequest {
  const _RecordedRequest(this.method, this.path);

  final String method;
  final String path;

  @override
  String toString() => '$method $path';
}

class _FakeTransport implements ApiTransport {
  final requests = <_RecordedRequest>[];
  Map<String, dynamic> response = const {};
  bool failDelete = false;

  @override
  Future<ApiResponse> send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool authorized = true,
  }) async {
    requests.add(_RecordedRequest(method, path));
    if (method == 'DELETE' && failDelete) {
      return const ApiResponse(500, '');
    }
    return ApiResponse(200, jsonEncode(response));
  }

  int get deleteCount =>
      requests.where((request) => request.method == 'DELETE').length;
}

class _TokenAuth extends AuthService {
  @override
  Future<bool> get isSignedIn async => true;

  @override
  Future<String> getIdToken() async => 'firebase-token';
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'rm_server_url_v1': 'http://localhost:3001',
    });
  });

  test(
    'borrar un plato envía DELETE y no lo devuelve el catálogo ni el seed',
    () async {
      final transport = _FakeTransport();
      final repository = await RestaurantRepository.load(
        watchConnectivity: true,
        authService: _TokenAuth(),
        transport: transport,
      );
      addTearDown(repository.dispose);
      await repository.setOnlineForDemo(true);

      final item = repository.menuItems.first;
      await repository.deleteMenuItem(item.id);

      expect(repository.menuItemById(item.id), isNull);
      expect(
        transport.requests.map((request) => request.toString()),
        contains('DELETE /api/menu/${item.id}'),
      );

      // El backend todavía publica el plato (borrado remoto en curso): el
      // tombstone local debe impedir que reaparezca en la lista.
      transport.response = {
        'items': [item.toJson()],
      };
      final pulled = await repository.pullServerMenuCatalog();
      expect(pulled, 0);
      expect(repository.menuItemById(item.id), isNull);

      // Al reiniciar la app, ni la caché ni la semilla demo lo reinsertan.
      final reloaded = await RestaurantRepository.load(
        watchConnectivity: false,
        authService: _TokenAuth(),
        transport: transport,
      );
      addTearDown(reloaded.dispose);
      expect(reloaded.menuItemById(item.id), isNull);
    },
  );

  test(
    'un DELETE fallido se reintenta en la siguiente sincronización',
    () async {
      final transport = _FakeTransport()..failDelete = true;
      final repository = await RestaurantRepository.load(
        watchConnectivity: true,
        authService: _TokenAuth(),
        transport: transport,
      );
      addTearDown(repository.dispose);
      await repository.setOnlineForDemo(true);

      final item = repository.menuItems.first;
      await repository.deleteMenuItem(item.id);
      expect(transport.deleteCount, 1);
      expect(repository.menuItemById(item.id), isNull);

      transport.failDelete = false;
      await repository.refreshAll();
      expect(transport.deleteCount, greaterThanOrEqualTo(2));
    },
  );
}
