import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Tipos de aviso que produce el POS.
enum AppNotificationType {
  newOrder('new_order', 'Nuevo pedido', 'toCollect'),
  orderReady('order_ready', 'Pedido listo', 'ready'),
  paidOrder('paid_order', 'Pedido cobrado', 'paid'),
  lowStock('low_stock', 'Stock bajo', 'all'),
  outOfStock('out_of_stock', 'Sin stock', 'all'),
  shiftClosed('shift_closed', 'Cierre de caja', 'all'),
  callWaiter('call_waiter', 'Llamado de mesa', 'toCollect');

  const AppNotificationType(this.value, this.label, this.orderFilter);

  final String value;
  final String label;
  final String orderFilter;

  static AppNotificationType? fromValue(String? value) {
    for (final type in AppNotificationType.values) {
      if (type.value == value) return type;
    }
    return null;
  }
}

enum NotificationTone {
  classic('Clásico', 'classic'),
  chime('Campana', 'chime'),
  bell('Campanita', 'bell'),
  double('Doble', 'double'),
  soft('Suave', 'soft'),
  ring('Timbre', 'ring'),
  triple('Triple', 'triple'),
  pulse('Pulso', 'pulse'),
  alarm('Alarma', 'alarm');

  const NotificationTone(this.label, this.value);

  final String label;
  final String value;

  static NotificationTone fromValue(String? value) {
    for (final tone in NotificationTone.values) {
      if (tone.value == value) return tone;
    }
    return NotificationTone.classic;
  }
}

enum NotificationImportance {
  high('Alta', 'high'),
  normal('Normal', 'default'),
  low('Baja', 'low');

  const NotificationImportance(this.label, this.value);
  final String label;
  final String value;

  static NotificationImportance fromValue(String? value) {
    for (final importance in NotificationImportance.values) {
      if (importance.value == value) return importance;
    }
    return NotificationImportance.high;
  }
}

class NotificationPreferences {
  const NotificationPreferences({
    this.silentAll = false,
    Map<AppNotificationType, bool>? enabled,
    Map<AppNotificationType, NotificationTone>? tones,
    Map<AppNotificationType, NotificationImportance>? importances,
  })  : enabled = enabled ?? const {
          AppNotificationType.newOrder: true,
          AppNotificationType.orderReady: true,
          AppNotificationType.paidOrder: true,
          AppNotificationType.lowStock: true,
          AppNotificationType.outOfStock: true,
          AppNotificationType.shiftClosed: true,
          AppNotificationType.callWaiter: true,
        },
        tones = tones ?? const {
          AppNotificationType.newOrder: NotificationTone.classic,
          AppNotificationType.orderReady: NotificationTone.chime,
          AppNotificationType.paidOrder: NotificationTone.bell,
          AppNotificationType.lowStock: NotificationTone.double,
          AppNotificationType.outOfStock: NotificationTone.double,
          AppNotificationType.shiftClosed: NotificationTone.soft,
          AppNotificationType.callWaiter: NotificationTone.bell,
        },
        importances = importances ?? const {
          AppNotificationType.newOrder: NotificationImportance.high,
          AppNotificationType.orderReady: NotificationImportance.high,
          AppNotificationType.paidOrder: NotificationImportance.high,
          AppNotificationType.lowStock: NotificationImportance.normal,
          AppNotificationType.outOfStock: NotificationImportance.high,
          AppNotificationType.shiftClosed: NotificationImportance.low,
          AppNotificationType.callWaiter: NotificationImportance.high,
        };

  static const storageKey = 'rm_notification_preferences_v1';

  final bool silentAll;
  final Map<AppNotificationType, bool> enabled;
  final Map<AppNotificationType, NotificationTone> tones;
  final Map<AppNotificationType, NotificationImportance> importances;

  bool isEnabled(AppNotificationType type) =>
      !silentAll && (enabled[type] ?? true);

  NotificationTone toneFor(AppNotificationType type) =>
      tones[type] ?? NotificationTone.classic;

  NotificationImportance importanceFor(AppNotificationType type) =>
      importances[type] ?? NotificationImportance.high;

  NotificationPreferences copyWith({
    bool? silentAll,
    Map<AppNotificationType, bool>? enabled,
    Map<AppNotificationType, NotificationTone>? tones,
    Map<AppNotificationType, NotificationImportance>? importances,
  }) {
    return NotificationPreferences(
      silentAll: silentAll ?? this.silentAll,
      enabled: enabled ?? Map.from(this.enabled),
      tones: tones ?? Map.from(this.tones),
      importances: importances ?? Map.from(this.importances),
    );
  }

  Map<String, dynamic> toJson() => {
        'silentAll': silentAll,
        'enabled': {
          for (final entry in enabled.entries) entry.key.value: entry.value,
        },
        'tones': {
          for (final entry in tones.entries) entry.key.value: entry.value.value,
        },
        'importances': {
          for (final entry in importances.entries)
            entry.key.value: entry.value.value,
        },
      };

  factory NotificationPreferences.fromJson(Map<String, dynamic> json) {
    final rawEnabled = json['enabled'];
    final enabled = <AppNotificationType, bool>{
      for (final type in AppNotificationType.values) type: true,
    };
    if (rawEnabled is Map) {
      for (final type in AppNotificationType.values) {
        final value = rawEnabled[type.value];
        if (value is bool) enabled[type] = value;
      }
    }
    final rawTones = json['tones'];
    final tones = <AppNotificationType, NotificationTone>{
      for (final type in AppNotificationType.values)
        type: const NotificationPreferences().toneFor(type),
    };
    if (rawTones is Map) {
      for (final type in AppNotificationType.values) {
        tones[type] = NotificationTone.fromValue(rawTones[type.value]?.toString());
      }
    }
    final rawImportances = json['importances'];
    final importances = <AppNotificationType, NotificationImportance>{
      for (final type in AppNotificationType.values)
        type: const NotificationPreferences().importanceFor(type),
    };
    if (rawImportances is Map) {
      for (final type in AppNotificationType.values) {
        importances[type] = NotificationImportance.fromValue(
          rawImportances[type.value]?.toString(),
        );
      }
    }
    return NotificationPreferences(
      silentAll: json['silentAll'] == true,
      enabled: enabled,
      tones: tones,
      importances: importances,
    );
  }

  static Future<NotificationPreferences> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) return const NotificationPreferences();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const NotificationPreferences();
      }
      return NotificationPreferences.fromJson(decoded);
    } catch (_) {
      return const NotificationPreferences();
    }
  }

  Future<void> save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(storageKey, jsonEncode(toJson()));
    } catch (_) {}
  }
}

bool isNotificationActor(String? actor, {String? uid, String? email}) {
  final value = actor?.trim().toLowerCase();
  if (value == null || value.isEmpty) return false;
  return value == uid?.trim().toLowerCase() || value == email?.trim().toLowerCase();
}

class NotificationTarget {
  const NotificationTarget({required this.type, required this.orderFilter, this.orderId});
  final AppNotificationType type;
  final String orderFilter;
  final String? orderId;
}

// No-op en web (sin FCM background).
Future<void> firebaseMessagingBackgroundHandler(dynamic message) async {}

/// Stub web: avisos solo in-app mientras la pestaña está abierta.
class NotificationEvent {
  const NotificationEvent({
    required this.type,
    required this.title,
    required this.body,
    this.orderId,
  });

  final AppNotificationType type;
  final String title;
  final String body;
  final String? orderId;
}

/// Web: avisos in-app mientras la pestaña está abierta (sin FCM/push).
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  NotificationPreferences _preferences = const NotificationPreferences();

  NotificationPreferences get preferences => _preferences;
  final _events = StreamController<NotificationEvent>.broadcast();

  Stream<NotificationEvent> get events => _events.stream;

  Future<void> initialize({
    required NotificationPreferences preferences,
    required void Function(Map<String, dynamic> data) onTap,
    void Function(String token)? onTokenRefresh,
  }) async {
    _preferences = preferences;
  }

  Future<void> initializeForBackground() async {
    _preferences = await NotificationPreferences.load();
  }

  Future<void> setPreferences(NotificationPreferences preferences) async {
    _preferences = preferences;
    await preferences.save();
  }

  Future<String?> getToken() async => null;

  Future<void> deleteToken() async {}

  Future<void> showRemote(dynamic message) async {}

  Future<void> showLocal({
    required AppNotificationType type,
    required String tenantId,
    required String title,
    required String body,
    String? orderId,
  }) async {
    if (!_preferences.isEnabled(type)) return;
    _events.add(
      NotificationEvent(type: type, title: title, body: body, orderId: orderId),
    );
  }

  Future<void> cancelAll() async {}
}
