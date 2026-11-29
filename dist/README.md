# Distribución APK — Restaurante Manía

## Archivo

- `restaurante-mania-v2.0.0.apk` — 63,7 MB
- Versión pubspec: `2.0.0+2`
- Paquete Android: `com.softwaremania.restaurantemania`
- SHA256: `84678c98bc718d8ec2ee9562a2afa9d53b9696137537b695e72e916b74098a4c`
  (también en `restaurante-mania-v2.0.0.apk.sha256`)

## Compilación

Generada desde el commit local `e204b38` de `feature/app-admin-terminologia-notificaciones`:

```powershell
flutter build apk --release \
  --dart-define=DIRECT_FIRESTORE=true \
  --dart-define=FIREBASE_PROJECT_ID=restaurante-mania-e47a0 \
  --dart-define=FIREBASE_WEB_API_KEY=<clave-web-publica>
```

La clave web es pública (cliente Firebase); no se incluyen secretos en la APK.

## Instalación

```powershell
adb install -r restaurante-mania-v2.0.0.apk
```

Para verificar la integridad antes de instalar:

```powershell
certutil -hashfile restaurante-mania-v2.0.0.apk SHA256
```

## Incluye

- Login multi-restaurante con resolución de perfil desde `all_user` (Admin SDK).
- Altas de usuario con UID real de Firebase; cola offline `rm_pending_user_creates_v1`.
- Conservación de sesión offline; solo el logout explícito borra la sesión.
- Reparación aplicada en Firestore: perfiles `u-…` migrados a UID real en
  `mis-papitas` y `los-pollos-hermanos`, con `uid`, `createdAt` y `status`.
- Cloud Functions activas: `createTenantUser`, `getMyTenantProfile` y
  `syncAllUserOnUserWrite` (memberships orden-independientes).

## Limitación

La APK está firmada con la clave debug de Flutter: es instalable por sideload,
pero **no es válida para Google Play**. Para publicación en Play Store hace falta
generar un keystore de release y un AAB firmado.
