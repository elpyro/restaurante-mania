import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../services/auth_service.dart';
import 'file_bytes_stub.dart' if (dart.library.io) 'file_bytes_io.dart' as file_bytes;

class MediaUploadException implements Exception {
  const MediaUploadException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Sube banner/logo a Firebase Storage usando la REST API y el idToken de
/// Firebase Auth.
class MediaUploadService {
  MediaUploadService({AuthService? authService})
    : _authService = authService ?? AuthService();

  static const bucket = String.fromEnvironment(
    'FIREBASE_STORAGE_BUCKET',
    defaultValue: 'restaurante-mania-e47a0.firebasestorage.app',
  );

  static const allowedImageMimeTypes = <String>{
    'image/jpeg',
    'image/png',
    'image/webp',
    'image/gif',
  };

  static const allowedVideoMimeTypes = <String>{
    'video/mp4',
    'video/webm',
    'video/quicktime',
  };

  static const allowedMimeTypes = allowedImageMimeTypes;

  static const networkMessage =
      'Sin conexión con Firebase Storage. Revisa internet e inténtalo de nuevo.';
  static const timeoutMessage =
      'Firebase Storage no respondió. Inténtalo de nuevo en unos segundos.';
  static const authMessage =
      'Sesión de Firebase vencida o sin permisos. '
      'Inicia sesión como administrador para continuar.';

  final AuthService _authService;

  static String mimeTypeFromPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    if (lower.endsWith('.mp4')) return 'video/mp4';
    if (lower.endsWith('.webm')) return 'video/webm';
    if (lower.endsWith('.mov')) return 'video/quicktime';
    return '';
  }

  @visibleForTesting
  static String mimeTypeFromBytes(List<int> bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (_startsWith(bytes, [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
      return 'image/png';
    }
    if (_startsWith(bytes, [0x47, 0x49, 0x46, 0x38, 0x37, 0x61]) ||
        _startsWith(bytes, [0x47, 0x49, 0x46, 0x38, 0x39, 0x61])) {
      return 'image/gif';
    }
    if (bytes.length >= 12 &&
        _startsWith(bytes, [0x52, 0x49, 0x46, 0x46]) &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    if (bytes.length >= 12 && _startsWith(bytes, [0x1A, 0x45, 0xDF, 0xA3])) {
      return 'video/webm';
    }
    if (bytes.length >= 12 &&
        bytes[4] == 0x66 &&
        bytes[5] == 0x74 &&
        bytes[6] == 0x79 &&
        bytes[7] == 0x70) {
      final brand = String.fromCharCodes(bytes.sublist(8, 12));
      if (brand == 'qt  ') return 'video/quicktime';
      return 'video/mp4';
    }
    return '';
  }

  static bool _startsWith(List<int> bytes, List<int> signature) {
    if (bytes.length < signature.length) return false;
    for (var i = 0; i < signature.length; i++) {
      if (bytes[i] != signature[i]) return false;
    }
    return true;
  }

  @visibleForTesting
  static String resolveMimeType({
    required String filePath,
    required List<int> bytes,
    Set<String>? allowed,
  }) {
    final byPath = mimeTypeFromPath(filePath);
    final byBytes = mimeTypeFromBytes(bytes);
    final allowedTypes = allowed ?? allowedImageMimeTypes;
    if (byBytes.isEmpty) {
      final hint = allowedTypes.any((t) => t.startsWith('video/'))
          ? 'Usa JPG, PNG, WEBP, GIF, MP4, WEBM o MOV.'
          : 'Usa JPG, PNG, WEBP o GIF.';
      throw MediaUploadException(
        'No se reconoce el formato del archivo. $hint',
      );
    }
    if (!allowedTypes.contains(byBytes)) {
      throw MediaUploadException(
        'El formato ${byBytes.split('/').last} no está permitido para este campo.',
      );
    }
    if (byPath.isNotEmpty && byPath != byBytes) {
      if (byPath == 'image/gif') {
        throw const MediaUploadException(
          'El archivo termina en .gif pero no es un GIF válido. '
          'Guárdalo de nuevo como GIF animado y vuelve a subirlo.',
        );
      }
      final pathIsVideo = byPath.startsWith('video/');
      final bytesIsVideo = byBytes.startsWith('video/');
      if (!(pathIsVideo && bytesIsVideo)) {
        throw MediaUploadException(
          'La extensión (${byPath.split('/').last}) no coincide con el contenido '
          'del archivo (${byBytes.split('/').last}).',
        );
      }
    }
    return byBytes;
  }

  static String objectPath(String url) {
    final marker = '/o/';
    final start = url.indexOf(marker);
    if (start < 0) return '';
    final tail = url.substring(start + marker.length);
    final end = tail.indexOf('?');
    final encoded = end < 0 ? tail : tail.substring(0, end);
    try {
      return Uri.decodeComponent(encoded);
    } catch (_) {
      return encoded;
    }
  }

  static String downloadUrl(String objectName, String token) {
    final encoded = Uri.encodeComponent(objectName);
    return 'https://firebasestorage.googleapis.com/v0/b/$bucket/o/$encoded'
        '?alt=media&token=$token';
  }

  /// Sube el archivo y devuelve una URL pública con token de descarga.
  /// En web pasa [bytes] (y [filePath] como nombre/hint de mime).
  Future<String> uploadFile({
    required String filePath,
    required String objectName,
    int maxBytes = 6 * 1024 * 1024,
    Set<String>? allowedMimeTypes,
    Uint8List? bytes,
  }) async {
    final allowed = allowedMimeTypes ?? allowedImageMimeTypes;
    final Uint8List data;
    if (bytes != null) {
      data = bytes;
    } else {
      try {
        data = await file_bytes.readFileBytes(filePath);
      } catch (e) {
        if (e is MediaUploadException) rethrow;
        throw const MediaUploadException('No se encontró el archivo seleccionado.');
      }
    }
    if (data.isEmpty || data.length > maxBytes) {
      final limit = (maxBytes / (1024 * 1024)).toStringAsFixed(0);
      throw MediaUploadException('El archivo debe pesar menos de $limit MB.');
    }
    final mimeType = resolveMimeType(
      filePath: filePath,
      bytes: data,
      allowed: allowed,
    );

    String token;
    try {
      token = await _authService.getIdToken();
    } on AuthException catch (error) {
      throw MediaUploadException(error.message);
    }

    final uri = Uri.https('firebasestorage.googleapis.com', '/v0/b/$bucket/o', {
      'name': objectName,
    });
    try {
      final response = await http
          .post(
            uri,
            headers: {
              'Authorization': 'Firebase $token',
              'Content-Type': mimeType,
            },
            body: data,
          )
          .timeout(const Duration(seconds: 30));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw _storageError(
          response.statusCode,
          response.body,
          action: 'subir la imagen',
        );
      }
      final decoded = jsonDecode(response.body);
      final name = decoded is Map ? decoded['name'] : null;
      final downloadToken = decoded is Map ? decoded['downloadTokens'] : null;
      if (name is! String || name.isEmpty) {
        throw const MediaUploadException(
          'Firebase no devolvió el archivo subido.',
        );
      }
      final finalToken = downloadToken is String && downloadToken.isNotEmpty
          ? downloadToken
          : 'none';
      return downloadUrl(name, finalToken);
    } on MediaUploadException {
      rethrow;
    } on TimeoutException {
      throw const MediaUploadException(timeoutMessage);
    } catch (error) {
      final msg = error.toString().toLowerCase();
      if (msg.contains('socket') || msg.contains('failed host')) {
        throw const MediaUploadException(networkMessage);
      }
      throw MediaUploadException('No se pudo subir la imagen: $error');
    }
  }

  Future<void> deleteUrl(String url) async {
    final path = objectPath(url);
    if (path.isEmpty) return;
    String token;
    try {
      token = await _authService.getIdToken();
    } on AuthException catch (error) {
      throw MediaUploadException(error.message);
    }
    final uri = Uri.https(
      'firebasestorage.googleapis.com',
      '/v0/b/$bucket/o/${Uri.encodeComponent(path)}',
    );
    try {
      final response = await http
          .delete(
            uri,
            headers: {'Authorization': 'Firebase $token'},
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode >= 400 && response.statusCode != 404) {
        throw _storageError(
          response.statusCode,
          response.body,
          action: 'eliminar la imagen',
        );
      }
    } on MediaUploadException {
      rethrow;
    } on TimeoutException {
      throw const MediaUploadException(timeoutMessage);
    } catch (error) {
      final msg = error.toString().toLowerCase();
      if (msg.contains('socket') || msg.contains('network') || msg.contains('failed')) {
        throw const MediaUploadException(networkMessage);
      }
      rethrow;
    }
  }

  MediaUploadException _storageError(
    int status,
    String body, {
    required String action,
  }) {
    if (status == 401 || status == 403) {
      return const MediaUploadException(authMessage);
    }
    if (status == 413) {
      return const MediaUploadException('La imagen es demasiado grande.');
    }
    return MediaUploadException(
      'Firebase Storage respondió $status al $action: ${_shortBody(body)}',
    );
  }

  @visibleForTesting
  static String friendlyError(int status, String body) {
    final service = MediaUploadService(authService: AuthService());
    return service
        ._storageError(status, body, action: 'subir la imagen')
        .message;
  }

  String _shortBody(String body) {
    final flat = body.replaceAll(RegExp(r'\s+'), ' ').trim();
    return flat.length > 120 ? '${flat.substring(0, 120)}...' : flat;
  }
}
