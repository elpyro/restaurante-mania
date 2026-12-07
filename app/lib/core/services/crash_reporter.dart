import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../firebase_options.dart';

import 'crash_reporter_stub.dart'
    if (dart.library.io) 'crash_reporter_native.dart' as impl;

/// Reporting de errores fatales con Firebase Crashlytics.
///
/// La inicialización es best-effort: si no están los archivos nativos de
/// configuración (`google-services.json` en Android, `GoogleService-Info.plist`
/// en iOS) la app sigue arrancando en modo demo y los reportes se omiten.
/// En web Crashlytics no está soportado; solo se inicializa Firebase.
class CrashReporter {
  CrashReporter._();

  static bool _enabled = false;

  static bool get isEnabled => _enabled;

  static Future<void> initialize() async {
    try {
      if (kIsWeb) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      } else {
        await Firebase.initializeApp();
      }
      _enabled = await impl.enableCrashReporting();
    } catch (_) {
      // Sin configuración nativa no hay proyecto al que enviar los crashes.
      _enabled = false;
    }
  }

  /// Fuerza un crash fatal para verificar que la consola recibe el evento.
  /// Solo se debe llamar desde un disparador explícito de QA.
  static Future<void> sendTestCrash() async {
    await impl.sendTestCrash(enabled: _enabled);
  }
}

