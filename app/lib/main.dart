import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'core/data/repository.dart';
import 'core/services/crash_reporter.dart';
import 'core/services/notification_service.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _ensureFirebaseInitialized();
  await CrashReporter.initialize();
  final repository = await RestaurantRepository.load();
  await NotificationService.instance.initialize(
    preferences: repository.notificationPreferences,
    onTap: repository.handleNotificationTap,
    onTokenRefresh: (_) => unawaited(repository.registerDeviceId()),
  );
  // Sesión restaurada: mantener el dispositivo registrado en all_user.
  await repository.registerDeviceId();
  runApp(RestauranteApp(repository: repository));
}

Future<void> _ensureFirebaseInitialized() async {
  try {
    if (Firebase.apps.isNotEmpty) return;
    if (kIsWeb) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    } else {
      await Firebase.initializeApp();
    }
  } catch (_) {
    // Se reintenta en servicios que lo requieran; la app puede seguir en modo local.
  }
}
