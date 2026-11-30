# Distribución APK — Restaurante Manía

## Archivo

- `restaurante-mania-v2.0.0.apk` — 63,7 MB (66.786.924 bytes)
- Versión pubspec: `2.0.0+2`
- Paquete Android: `com.softwaremania.restaurantemania`
- SHA256: `adf4700b866b3e6704e2f7550e8eea1ca6816e26a5924bb22d44e5746d240e48`
  (también en `restaurante-mania-v2.0.0.apk.sha256`)

## Compilación

Generada desde el commit local `017c3c5` de `feature/app-admin-terminologia-notificaciones`:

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
- Firestore manda en pedidos: los campos presentes en el remoto ganan sobre la
  caché, salvo los pedidos offline o con cambio pendiente (cola
  `rm_pending_order_updates_v1`). Cambios de estado/pago y ediciones se publican
  con `PATCH /api/orders/{id}` también en pedidos creados desde la APK.
- Botón de cobro visible con teclado y barra de gestos; «Mesas» disponible para
  cocina; «Surtir» destacado; «Nuevo ingrediente» sin kilogramos ni litros.

## Limitación

La APK está firmada con la clave debug de Flutter: es instalable por sideload,
pero **no es válida para Google Play**. Para publicación en Play Store hace falta
generar un keystore de release y un AAB firmado.
