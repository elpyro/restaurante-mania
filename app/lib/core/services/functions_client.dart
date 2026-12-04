import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../data/api_transport.dart';
import 'auth_service.dart';

/// Llamada a una Cloud Function callable. Se inyecta en tests para no depender
/// de la red; en producción usa HTTPS con el idToken de Firebase.
typedef FunctionsCall =
    Future<Map<String, dynamic>?> Function(
      String name,
      Map<String, dynamic> data,
    );

/// Cliente mínimo de Firebase Functions (callables) sin SDK nativo.
class FunctionsClient {
  FunctionsClient({AuthService? auth, String? projectId, FunctionsCall? call})
    : _auth = auth ?? AuthService(),
      _projectId =
          projectId ??
          const String.fromEnvironment(
            'FIREBASE_PROJECT_ID',
            defaultValue: 'restaurante-mania-e47a0',
          ),
      _injectedCall = call;

  final AuthService _auth;
  final String _projectId;
  final FunctionsCall? _injectedCall;

  static const _region = 'us-central1';

  /// Devuelve el resultado de la callable, o `null` si no hay sesión, no hay
  /// red o la función respondió un error. Nunca lanza para no romper el arranque
  /// offline; los callers aplican su propio fallback.
  Future<Map<String, dynamic>?> call(
    String name,
    Map<String, dynamic> data,
  ) async {
    final injected = _injectedCall;
    if (injected != null) return injected(name, data);
    if (!_auth.hasApiKey) return null;
    return _callHttp(name, data);
  }

  Future<Map<String, dynamic>?> _callHttp(
    String name,
    Map<String, dynamic> data,
  ) async {
    String token;
    try {
      token = await _auth.getIdToken();
    } on AuthException {
      return null;
    }
    if (token.isEmpty) return null;

    final uri = Uri.https('$_region-$_projectId.cloudfunctions.net', '/$name');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.postUrl(uri);
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      request.add(utf8.encode(jsonEncode({'data': data})));
      final response = await request.close();
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        // Propaga permiso denegado para que la UI pueda cerrar sesión.
        try {
          final decoded = jsonDecode(body);
          if (decoded is Map && decoded['error'] is Map) {
            final err = Map<String, dynamic>.from(decoded['error'] as Map);
            final status = (err['status'] ?? '').toString();
            if (status == 'PERMISSION_DENIED' || status == 'UNAUTHENTICATED') {
              return {
                '__error__': status.toLowerCase(),
                '__message__': (err['message'] ?? '').toString(),
              };
            }
          }
        } catch (_) {}
        return null;
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map || decoded['data'] is! Map) return null;
      return Map<String, dynamic>.from(decoded['data'] as Map);
    } on ApiAuthException {
      return null;
    } catch (error) {
      debugPrint('FunctionsClient.$name: $error');
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
