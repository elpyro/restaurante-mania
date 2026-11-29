import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/data/api_transport.dart';
import 'package:app/core/data/repository.dart';
import 'package:app/core/data/seed_data.dart';
import 'package:app/core/data/tenant.dart';
import 'package:app/core/services/auth_service.dart';

class _StoredSessionAuth extends AuthService {
  _StoredSessionAuth({super.post}) : super(storage: FlutterSecureStorage());

  int logoutCalls = 0;

  @override
  bool get hasApiKey => true;

  @override
  Future<bool> get isSignedIn async => true;

  @override
  Future<bool> get wasLoggedOut async => false;

  @override
  Future<void> logout() async {
    logoutCalls++;
  }
}

class _TokenExpiredAuth extends _StoredSessionAuth {
  @override
  Future<String> getIdToken() async =>
      throw const AuthException('TOKEN_EXPIRED', code: 'TOKEN_EXPIRED');
}

class _SignInAuth extends _StoredSessionAuth {
  @override
  Future<String> signIn(String email, String password) async => 'new-token';

  @override
  Future<String> getIdToken() async => 'new-token';

  @override
  Future<String?> currentUid() async => 'uid-qa';
}

class _AuthFailureTransport extends FirestoreTransport {
  _AuthFailureTransport({
    required super.auth,
    required super.projectId,
    required super.tenantId,
  });

  @override
  Future<ApiResponse> send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool authorized = true,
  }) async {
    try {
      await auth.getIdToken();
    } on AuthException {
      throw const ApiAuthException('TOKEN_EXPIRED');
    }
    return const ApiResponse(200, '{}');
  }
}

class _MembershipTransport extends FirestoreTransport {
  _MembershipTransport({
    required super.auth,
    required super.projectId,
    required super.tenantId,
  });

  @override
  Future<ApiResponse> send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool authorized = true,
  }) async {
    if (path.startsWith('/api/all-users/')) {
      return ApiResponse(
        200,
        jsonEncode({
          'allUser': {
            'memberships': [
              {
                'tenantId': 'mania',
                'role': 'admin',
                'uid': 'u1',
                'name': 'Multi Tenant',
                'email': 'multi@example.com',
              },
              {
                'tenantId': 'fuego',
                'role': 'cashier',
                'uid': 'u1',
                'name': 'Multi Tenant',
                'email': 'multi@example.com',
              },
            ],
          },
        }),
      );
    }
    return const ApiResponse(200, '{}');
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('arranca offline con un tenant dinámico guardado en caché', () async {
    const tenantId = 'offline-qa-tenant';
    final sessionKey = 'rm_${tenantId}_session_v1';
    SharedPreferences.setMockInitialValues({
      tenantPreferenceKey: tenantId,
      tenantRegistryKey: jsonEncode([
        {
          'id': tenantId,
          'label': 'Offline QA',
          'description': 'Restaurante de prueba sin red',
          'emoji': '🍽️',
        },
      ]),
      sessionKey: jsonEncode(SeedData.users.first.toJson()),
    });

    final repository = await RestaurantRepository.load(
      watchConnectivity: false,
      authService: _StoredSessionAuth(),
      requireFirebaseSignIn: true,
    );
    addTearDown(repository.dispose);

    expect(repository.tenantId, tenantId);
    expect(repository.isAuthenticated, isTrue);
    expect(normalizeTenantId(tenantId), tenantId);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(sessionKey), isNotNull);
  });

  test('refresh con TOKEN_EXPIRED no borra tokens ni escribe logout', () async {
    const idToken = 'id-token-antiguo';
    const refreshToken = 'refresh-token';
    FlutterSecureStorage.setMockInitialValues({
      AuthService.idTokenKey: idToken,
      AuthService.refreshTokenKey: refreshToken,
      AuthService.expiryKey: DateTime.now().toIso8601String(),
    });
    final auth = _StoredSessionAuth(
      post: (uri, payload) async {
        throw const AuthException('Token expirado', code: 'TOKEN_EXPIRED');
      },
    );

    await expectLater(
      auth.refresh(),
      throwsA(
        isA<AuthException>().having(
          (error) => error.code,
          'code',
          'TOKEN_EXPIRED',
        ),
      ),
    );

    final storage = FlutterSecureStorage();
    expect(await storage.read(key: AuthService.idTokenKey), idToken);
    expect(await storage.read(key: AuthService.refreshTokenKey), refreshToken);
    expect(await auth.wasLoggedOut, isFalse);
  });

  test('TOKEN_EXPIRED marca relogin sin descartar la sesión local', () async {
    SharedPreferences.setMockInitialValues({
      'rm_session_v1': jsonEncode(SeedData.users.first.toJson()),
    });
    final auth = _TokenExpiredAuth();
    final repository = await RestaurantRepository.load(
      watchConnectivity: false,
      authService: auth,
      requireFirebaseSignIn: true,
      transport: _AuthFailureTransport(
        auth: auth,
        projectId: 'test-project',
        tenantId: 'mania',
      ),
    );
    addTearDown(repository.dispose);

    // Fuerza un _request autorizado: el transporte convierte el AuthException
    // en ApiAuthException y el repositorio marca la necesidad de re-login.
    await repository.pullServerOrders();

    expect(repository.needsFirebaseReLogin, isTrue);
    expect(repository.hasFirebaseSession, isFalse);
    expect(repository.isAuthenticated, isTrue);
    expect(auth.logoutCalls, 0);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('rm_session_v1'), isNotNull);
  });

  test('cancelar el selector de tenant no cierra la sesión previa', () async {
    SharedPreferences.setMockInitialValues({
      'rm_session_v1': jsonEncode(SeedData.users.first.toJson()),
    });
    final auth = _SignInAuth();
    final repository = await RestaurantRepository.load(
      watchConnectivity: true,
      authService: auth,
      requireFirebaseSignIn: true,
      transport: _MembershipTransport(
        auth: auth,
        projectId: 'test-project',
        tenantId: 'mania',
      ),
    );
    addTearDown(repository.dispose);
    await repository.setOnlineForDemo(true);

    await expectLater(
      repository.loginWithFirebase('multi@example.com', 'pass'),
      throwsA(isA<TenantSelectionRequiredException>()),
    );

    expect(auth.logoutCalls, 0);
    expect(repository.isAuthenticated, isTrue);
    expect(repository.hasFirebaseSession, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('rm_session_v1'), isNotNull);
  });
}
