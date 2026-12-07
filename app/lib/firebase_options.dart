import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show kIsWeb;

/// Opciones de Firebase para web. Las plataformas nativas (Android/iOS)
/// usan su configuraci�n nativa (google-services.json / GoogleService-Info.plist).
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    throw UnsupportedError(
      'DefaultFirebaseOptions no configurado para esta plataforma; usa la config nativa.',
    );
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyBycOm9eJ1KlhTXwxUcaGx2ZZwvfE5TJns',
    authDomain: 'restaurante-mania-e47a0.firebaseapp.com',
    projectId: 'restaurante-mania-e47a0',
    storageBucket: 'restaurante-mania-e47a0.firebasestorage.app',
    messagingSenderId: '815344581484',
    appId: '1:815344581484:web:d29a716690981d3f375149',
    measurementId: 'G-M9ZZ47T3T1',
  );
}
