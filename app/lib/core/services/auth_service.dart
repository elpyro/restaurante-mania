import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

/// Punto de red inyectable en tests; producción usa HTTP.
typedef AuthPost =
    Future<Map<String, dynamic>> Function(
      Uri uri,
      Map<String, dynamic> payload,
    );

class AuthException implements Exception {
  const AuthException(this.message, {this.code});

  final String message;

  /// Código devuelto por Firebase (por ejemplo `EMAIL_NOT_FOUND`).
  final String? code;

  @override
  String toString() => message;
}

/// Autenticación Firebase mediante la REST API.
class AuthService {
  AuthService({FlutterSecureStorage? storage, AuthPost? post})
    : _storage = storage ?? const FlutterSecureStorage(),
      _postJson = post ?? _postHttp;

  static const _productionFirebaseApiKey =
      'AIzaSyBycOm9eJ1KlhTXwxUcaGx2ZZwvfE5TJns';
  static const _compiledApiKey = String.fromEnvironment(
    'FIREBASE_WEB_API_KEY',
    defaultValue: '',
  );
  static String get firebaseApiKey =>
      _compiledApiKey.isNotEmpty ? _compiledApiKey : _productionFirebaseApiKey;

  bool get hasApiKey => firebaseApiKey.isNotEmpty;

  static const idTokenKey = 'rm_firebase_id_token_v1';
  static const refreshTokenKey = 'rm_firebase_refresh_token_v1';
  static const expiryKey = 'rm_firebase_token_expiry_v1';
  static const loggedOutKey = 'rm_logged_out_v1';

  static const _tokenMargin = Duration(seconds: 60);
  static const _signInPath = '/v1/accounts:signInWithPassword';
  static const _signUpPath = '/v1/accounts:signUp';
  static const _refreshPath = '/v1/token';
  static const _passwordResetPath = '/v1/accounts:sendOobCode';

  final FlutterSecureStorage _storage;
  final AuthPost _postJson;

  Future<bool> get wasLoggedOut async {
    try {
      return (await _read(loggedOutKey)) == 'true';
    } catch (_) {
      return false;
    }
  }

  Future<bool> get isSignedIn async {
    try {
      final token = await _read(idTokenKey);
      return token != null && token.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _read(String key) async {
    try {
      return await _storage.read(key: key);
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> _write(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } on MissingPluginException {
      throw const AuthException(
        'El almacenamiento seguro no está disponible en este dispositivo.',
      );
    }
  }

  Future<void> _delete(String key) async {
    try {
      await _storage.delete(key: key);
    } on MissingPluginException {
      // Nada que limpiar si la plataforma no soporta el almacén seguro.
    }
  }

  Future<void> _syncFirebaseAuthSdk(String email, String password) async {
    try {
      if (Firebase.apps.isEmpty) return;
      final current = fb_auth.FirebaseAuth.instance.currentUser;
      if (current != null && current.email == email.trim()) return;
      await fb_auth.FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } catch (_) {
      // El SDK nativo de Firestore puede quedar sin auth; el REST sigue funcionando.
    }
  }

  Future<String> signIn(String email, String password) async {
    if (!hasApiKey) {
      throw const AuthException(
        'Falta FIREBASE_WEB_API_KEY. Configura la clave pública de Firebase.',
      );
    }
    final normalizedEmail = email.trim();
    if (normalizedEmail.isEmpty || password.isEmpty) {
      throw const AuthException('Escribe tu correo y contraseña.');
    }

    final body = await _post(
      Uri.https('identitytoolkit.googleapis.com', _signInPath, {
        'key': AuthService.firebaseApiKey,
      }),
      {
        'email': normalizedEmail,
        'password': password,
        'returnSecureToken': true,
      },
    );
    final uid = await _saveTokenResponse(body, isRefresh: false);
    await _syncFirebaseAuthSdk(normalizedEmail, password);
    return uid;
  }

  Future<String> signUp(String email, String password) async {
    if (!hasApiKey) {
      throw const AuthException(
        'Falta FIREBASE_WEB_API_KEY. Configura la clave pública de Firebase.',
      );
    }
    final normalizedEmail = email.trim();
    if (normalizedEmail.isEmpty || password.length < 6) {
      throw const AuthException(
        'Escribe un correo válido y una contraseña de al menos 6 caracteres.',
      );
    }
    final body = await _post(
      Uri.https('identitytoolkit.googleapis.com', _signUpPath, {
        'key': AuthService.firebaseApiKey,
      }),
      {
        'email': normalizedEmail,
        'password': password,
        'returnSecureToken': true,
      },
    );
    return _saveTokenResponse(body, isRefresh: false);
  }

  Future<void> sendPasswordReset(String email) async {
    if (!hasApiKey) {
      throw const AuthException(
        'Falta FIREBASE_WEB_API_KEY. Configura la clave pública de Firebase.',
      );
    }
    final normalizedEmail = email.trim();
    if (normalizedEmail.isEmpty) {
      throw const AuthException('Escribe tu correo.');
    }
    await _post(
      Uri.https('identitytoolkit.googleapis.com', _passwordResetPath, {
        'key': AuthService.firebaseApiKey,
      }),
      {'requestType': 'PASSWORD_RESET', 'email': normalizedEmail},
    );
  }

  Future<String> refresh() async {
    if (!hasApiKey) {
      throw const AuthException(
        'Falta FIREBASE_WEB_API_KEY. Configura la clave pública de Firebase.',
      );
    }
    final refreshToken = await _read(refreshTokenKey);
    if (refreshToken == null || refreshToken.isEmpty) {
      throw const AuthException('Sesión caducada. Vuelve a iniciar sesión.');
    }

    final body = await _post(
      Uri.https('securetoken.googleapis.com', _refreshPath, {
        'key': AuthService.firebaseApiKey,
      }),
      {'grant_type': 'refresh_token', 'refresh_token': refreshToken},
    );
    return _saveTokenResponse(body, isRefresh: true);
  }

  Future<String> getIdToken() async {
    final idToken = await _read(idTokenKey);
    if (idToken == null || idToken.isEmpty) {
      throw const AuthException(
        'Inicia sesión con Firebase para publicar los cambios pendientes.',
      );
    }
    final expiry = DateTime.tryParse(await _read(expiryKey) ?? '');
    if (expiry != null && DateTime.now().add(_tokenMargin).isBefore(expiry)) {
      return idToken;
    }
    return refresh();
  }

  Future<String?> currentUid() async {
    final idToken = await _read(idTokenKey);
    if (idToken == null || idToken.isEmpty) return null;
    return decodeUidFromIdToken(idToken);
  }

  @visibleForTesting
  static String? decodeUidFromIdToken(String idToken) {
    final parts = idToken.split('.');
    if (parts.length < 2) return null;
    try {
      final normalized = base64Url.normalize(parts[1]);
      final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
      if (payload is! Map) return null;
      final userId = payload['user_id'] ?? payload['sub'];
      return userId is String && userId.isNotEmpty ? userId : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> logout() async {
    await _delete(idTokenKey);
    await _delete(refreshTokenKey);
    await _delete(expiryKey);
    try {
      await _write(loggedOutKey, 'true');
    } on AuthException {
      // Sin almacén seguro no hay sesión que marcar.
    }
  }

  Future<void> clear() => logout();

  Future<Map<String, dynamic>> _post(Uri uri, Map<String, dynamic> payload) =>
      _postJson(uri, payload);

  static Future<Map<String, dynamic>> _postHttp(
    Uri uri,
    Map<String, dynamic> payload,
  ) async {
    try {
      final response = await http
          .post(
            uri,
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));
      final body = response.body;
      Map<String, dynamic> decoded;
      try {
        decoded = jsonDecode(body) as Map<String, dynamic>;
      } catch (_) {
        throw const AuthException('Respuesta de autenticación no válida.');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = decoded['error'];
        final code = error is Map
            ? error['message'] as String?
            : decoded['message'] as String?;
        throw AuthException(
          _friendlyMessage(code ?? 'ERROR_DE_AUTENTICACION'),
          code: code,
        );
      }
      return decoded;
    } on AuthException {
      rethrow;
    } catch (error) {
      final msg = error.toString().toLowerCase();
      if (msg.contains('socket') || msg.contains('network') || msg.contains('failed host')) {
        throw const AuthException(
          'Sin conexión. No se pudo verificar tu cuenta.',
        );
      }
      throw AuthException('No se pudo iniciar sesión: $error');
    }
  }

  Future<String> _saveTokenResponse(
    Map<String, dynamic> body, {
    required bool isRefresh,
  }) async {
    final idToken = (isRefresh ? body['id_token'] : body['idToken']) as String?;
    final refreshToken =
        (isRefresh ? body['refresh_token'] : body['refreshToken']) as String?;
    final expiresIn =
        (isRefresh ? body['expires_in'] : body['expiresIn']) as Object?;
    if (idToken == null ||
        idToken.isEmpty ||
        refreshToken == null ||
        refreshToken.isEmpty) {
      throw const AuthException('Firebase no devolvió tokens válidos.');
    }
    final seconds = switch (expiresIn) {
      final String value => int.tryParse(value) ?? 3600,
      final int value => value,
      _ => 3600,
    };
    final expiry = DateTime.now()
        .add(Duration(seconds: seconds > 0 ? seconds : 3600))
        .toIso8601String();
    await _write(idTokenKey, idToken);
    await _write(refreshTokenKey, refreshToken);
    await _write(expiryKey, expiry);
    await _write(loggedOutKey, 'false');
    return idToken;
  }

  @visibleForTesting
  static String friendlyMessage(String code) => _friendlyMessage(code);

  static String _friendlyMessage(String code) => switch (code) {
    'EMAIL_NOT_FOUND' ||
    'INVALID_EMAIL' => 'No existe una cuenta con ese correo.',
    'EMAIL_EXISTS' =>
      'Ya existe una cuenta con ese correo. Usa tu contraseña actual.',
    'WEAK_PASSWORD' => 'La contraseña debe tener al menos 6 caracteres.',
    'INVALID_PASSWORD' ||
    'INVALID_LOGIN_CREDENTIALS' => 'Correo o contraseña incorrectos.',
    'USER_DISABLED' => 'Esta cuenta está desactivada.',
    'TOO_MANY_ATTEMPTS_TRY_LATER' =>
      'Demasiados intentos. Intenta de nuevo más tarde.',
    'NETWORK_ERROR' => 'Sin conexión con Firebase.',
    _ => 'Error de Firebase: $code',
  };
}
