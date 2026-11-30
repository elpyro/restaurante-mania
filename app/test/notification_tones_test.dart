import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/services/notification_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('los nueve tonos se serializan y se restauran', () async {
    const expected = <String>[
      'classic',
      'chime',
      'bell',
      'double',
      'soft',
      'ring',
      'triple',
      'pulse',
      'alarm',
    ];
    expect(NotificationTone.values.map((tone) => tone.value), expected);
    for (final tone in NotificationTone.values) {
      expect(NotificationTone.fromValue(tone.value), tone);
    }
    expect(NotificationTone.fromValue('desconocido'), NotificationTone.classic);

    final preferences = NotificationPreferences(
      tones: {
        for (final type in AppNotificationType.values)
          type: NotificationTone.bell,
      },
    );
    await preferences.save();
    final restored = await NotificationPreferences.load();
    for (final type in AppNotificationType.values) {
      expect(restored.toneFor(type), NotificationTone.bell);
    }
  });

  test('el plugin nativo y los assets cubren todos los tonos', () {
    // `Platform.script` apunta al paquete en flutter test; se admiten ambos
    // niveles para que la prueba también funcione si se ejecuta desde la raíz.
    Uri tonePath(String relative) {
      final direct = Platform.script.resolve(relative);
      // Para directorios, `File.existsSync()` no sirve de sonda: se comprueba
      // un asset conocido dentro de `raw/`.
      final probe = relative.endsWith('/') ? 'alert_sound.ogg' : '';
      if (File.fromUri(direct.resolve(probe)).existsSync()) return direct;
      return Platform.script.resolve('../$relative');
    }

    const pluginRelative =
        'plugins/notification_sound/android/src/main/kotlin/'
        'com/example/app/notificationsound/NotificationSoundPlugin.kt';
    const rawRelative = 'plugins/notification_sound/android/src/main/res/raw/';
    final plugin = File.fromUri(tonePath(pluginRelative)).readAsStringSync();
    final raw = tonePath(rawRelative);
    const resources = <String, String>{
      'classic': 'alert_sound.ogg',
      'chime': 'tone_chime.wav',
      'bell': 'tone_bell.wav',
      'double': 'tone_double.wav',
      'soft': 'tone_soft.wav',
      'ring': 'tone_ring.wav',
      'triple': 'tone_triple.wav',
      'pulse': 'tone_pulse.wav',
      'alarm': 'tone_alarm.wav',
    };
    for (final entry in resources.entries) {
      expect(plugin, contains('"${entry.key}"'));
      expect(File.fromUri(raw.resolve(entry.value)).existsSync(), isTrue);
    }
    expect(
      File.fromUri(raw.resolve('tone_bell.wav')).lengthSync(),
      greaterThan(10000),
    );
  });

  test('quien origina el cambio no recibe su aviso', () {
    expect(
      isNotificationActor('u-123', uid: 'U-123', email: 'caja@test.com'),
      isTrue,
    );
    expect(
      isNotificationActor('CAJA@test.com', email: 'caja@test.com'),
      isTrue,
    );
    expect(
      isNotificationActor(
        'otro@test.com',
        uid: 'u-123',
        email: 'caja@test.com',
      ),
      isFalse,
    );
    expect(isNotificationActor('', uid: 'u-123'), isFalse);
    expect(isNotificationActor('u-123'), isFalse);
  });
}
