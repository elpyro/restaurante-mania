import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/data/api_transport.dart';
import 'package:app/core/data/repository.dart';
import 'package:app/core/data/seed_data.dart';
import 'package:app/core/data/tenant.dart';
import 'package:app/core/models/role.dart';
import 'package:app/core/services/auth_service.dart';
import 'package:app/core/services/functions_client.dart';

class _Auth extends AuthService {
  _Auth() : super(storage: FlutterSecureStorage());

  @override
  bool get hasApiKey => true;

  @override
  Future<bool> get isSignedIn async => true;

  @override
  Future<bool> get wasLoggedOut async => false;

  @override
  Future<String> signIn(String email, String password) async => 'id-token';

  @override
  Future<String> getIdToken() async => 'id-token';

  @override
  Future<String?> currentUid() async => 'Y72Vea5qAFcdW6AgBqBy0dSfyH92';
}

class _NoopTransport extends FirestoreTransport {
  _NoopTransport({required super.auth})
    : super(projectId: 'test-project', tenantId: 'mania');

  @override
  Future<ApiResponse> send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool authorized = true,
  }) async {
    return const ApiResponse(200, '{}');
  }
}

class _Functions extends FunctionsClient {
  _Functions({this.result});

  final Map<String, dynamic>? result;
  final List<String> calls = [];

  @override
  Future<Map<String, dynamic>?> call(
    String name,
    Map<String, dynamic> data,
  ) async {
    calls.add(name);
    return result;
  }
}

class _RoleMembershipTransport extends FirestoreTransport {
  _RoleMembershipTransport({
    required super.auth,
    required this.membershipRole,
  }) : super(projectId: 'test-project', tenantId: 'mis-papitas');

  final String membershipRole;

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
                'tenantId': 'mis-papitas',
                'role': membershipRole,
                'name': 'Eloy',
                'email': 'castellanoseloy@gmail.com',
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
    registerTenant(
      const TenantDefinition(
        id: 'mis-papitas',
        label: 'Mis papitas',
        description: '',
        emoji: '🥔',
      ),
    );
  });

  test(
    'login usa la membership global aunque el UID local sea antiguo',
    () async {
      final functions = _Functions(
        result: {
          'uid': 'Y72Vea5qAFcdW6AgBqBy0dSfyH92',
          'name': 'eloy',
          'email': 'castellanoseloy@gmail.com',
          'role': 'cook',
        },
      );
      final auth = _Auth();
      final repository = await RestaurantRepository.load(
        watchConnectivity: true,
        authService: auth,
        requireFirebaseSignIn: true,
        transport: _NoopTransport(auth: auth),
        functionsClient: functions,
      );
      addTearDown(repository.dispose);
      await repository.setOnlineForDemo(true);

      final user = await repository.loginWithFirebase(
        'castellanoseloy@gmail.com',
        'pass',
        tenantId: 'mis-papitas',
      );

      expect(user.id, 'Y72Vea5qAFcdW6AgBqBy0dSfyH92');
      expect(user.role, UserRole.cook);
      expect(repository.tenantId, 'mis-papitas');
      expect(repository.isAuthenticated, isTrue);
      expect(functions.calls, contains('getMyTenantProfile'));
    },
  );

  test('alta online guarda el UID real devuelto por la callable', () async {
    SharedPreferences.setMockInitialValues({
      'rm_session_v1': jsonEncode(SeedData.users.first.toJson()),
    });
    final functions = _Functions(
      result: {
        'uid': 'real-uid-cajera',
        'name': 'Nueva Cajera',
        'email': 'nueva@restaurante.com',
        'role': 'cashier',
      },
    );
    final auth = _Auth();
    final repository = await RestaurantRepository.load(
      watchConnectivity: true,
      authService: auth,
      requireFirebaseSignIn: true,
      transport: _NoopTransport(auth: auth),
      functionsClient: functions,
    );
    addTearDown(repository.dispose);
    await repository.setOnlineForDemo(true);

    final user = await repository.addUser(
      name: 'Nueva Cajera',
      email: 'nueva@restaurante.com',
      role: UserRole.cashier,
    );

    expect(user.id, 'real-uid-cajera');
    expect(repository.users.any((u) => u.id == 'real-uid-cajera'), isTrue);
    expect(functions.calls, contains('createTenantUser'));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('rm_pending_user_creates_v1'), isNull);
  });

  test('alta offline se encola y se regulariza al reconectar', () async {
    SharedPreferences.setMockInitialValues({
      'rm_session_v1': jsonEncode(SeedData.users.first.toJson()),
    });
    final functions = _Functions(
      result: {
        'uid': 'real-uid-offline',
        'name': 'Cocinero offline',
        'email': 'cocinero@restaurante.com',
        'role': 'cook',
      },
    );
    final auth = _Auth();
    final repository = await RestaurantRepository.load(
      watchConnectivity: true,
      authService: auth,
      requireFirebaseSignIn: true,
      transport: _NoopTransport(auth: auth),
      functionsClient: functions,
    );
    addTearDown(repository.dispose);
    await repository.setOnlineForDemo(false);

    await repository.addUser(
      name: 'Cocinero offline',
      email: 'cocinero@restaurante.com',
      role: UserRole.cook,
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('rm_pending_user_creates_v1'), isNotNull);
    expect(functions.calls, isEmpty);

    await repository.setOnlineForDemo(true);
    await repository.refreshAll();

    expect(functions.calls, contains('createTenantUser'));
    expect(repository.users.any((u) => u.id == 'real-uid-offline'), isTrue);
    final after = await SharedPreferences.getInstance();
    expect(after.getString('rm_pending_user_creates_v1'), isNull);
  });

  test(
    'login usa el rol actualizado de la membresía aunque el caché local esté viejo',
    () async {
      SharedPreferences.setMockInitialValues({
        'rm_mis-papitas_users_v1': jsonEncode([
          {
            'id': 'legacy-cashier',
            'name': 'Eloy',
            'email': 'castellanoseloy@gmail.com',
            'role': 'cashier',
          },
        ]),
      });
      FlutterSecureStorage.setMockInitialValues({});
      final functions = _Functions(result: null);
      final auth = _Auth();
      final repository = await RestaurantRepository.load(
        watchConnectivity: true,
        authService: auth,
        requireFirebaseSignIn: true,
        transport: _RoleMembershipTransport(
          auth: auth,
          membershipRole: 'cook',
        ),
        functionsClient: functions,
        tenantId: 'mis-papitas',
      );
      addTearDown(repository.dispose);
      await repository.setOnlineForDemo(true);

      final user = await repository.loginWithFirebase(
        'castellanoseloy@gmail.com',
        'pass',
      );

      expect(user.role, UserRole.cook);
      expect(repository.currentUser?.role, UserRole.cook);
      final cached = repository.users
          .where((u) => u.email == 'castellanoseloy@gmail.com')
          .first;
      expect(cached.role, UserRole.cook);
    },
  );
}
