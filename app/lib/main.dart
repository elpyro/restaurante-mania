import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'core/data/repository.dart';
import 'core/services/crash_reporter.dart';
import 'core/services/notification_service.dart';
import 'features/splash/splash_screen.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BootstrapApp());
}

class BootstrapApp extends StatefulWidget {
  const BootstrapApp({super.key});

  @override
  State<BootstrapApp> createState() => _BootstrapAppState();
}

class _BootstrapAppState extends State<BootstrapApp> {
  RestaurantRepository? _repository;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  Future<void> _init() async {
    try {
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
      if (!mounted) return;
      setState(() => _repository = repository);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_repository != null) {
      return RestauranteApp(repository: _repository!);
    }
    return MaterialApp(
      title: 'RICO POLLO POS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFEA580C)),
        useMaterial3: true,
      ),
      home: SplashScreen(
        message: _error != null
            ? 'Ocurrió un problema al iniciar. Reinicia la app.'
            : 'Cargando tu experiencia...',
      ),
    );
  }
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
