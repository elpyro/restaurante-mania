# Distribución APK — Restaurante Manía

## Archivo

- `restaurante-mania-v2.0.0.apk` — 63,7 MB (66.786.924 bytes)
- Versión pubspec: `2.0.0+2`
- Paquete Android: `com.softwaremania.restaurantemania`
- SHA256: `de217011d9afadc65b39749eb8d3003125153d91d075a53549506c845ed06110`
  (también en `restaurante-mania-v2.0.0.apk.sha256`)

## Compilación

Generada desde `feature/app-admin-terminologia-notificaciones` con los arreglos
de sincronización de pedidos/mesas y del selector de restaurante:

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

## Novedades de esta compilación

- **Pedidos de la APK:** todo pedido nace con `synced: false` y entra en la cola,
  también con red. `syncPendingOrders()` hace el `POST /api/orders` y aplica
  después el estado real con `PATCH`; repite hasta vaciar la cola. Antes se creaba
  con `synced: isOnline` y en caliente nunca se publicaba.
- **Mesas:** nueva ruta `GET /api/tables` y `PATCH /api/tables/table-N` con ID
  estable y `updateMask` parcial. Se publican los cambios de estado, la liberación,
  la creación de pedido de mesa y las mesas nuevas al ampliar `tableCount`.
  Cola local `rm_pending_table_updates_v1`; el pull respeta los cambios pendientes
  y no resucita mesas retiradas en ajustes.
- **Login multi-restaurante:** el selector muestra el nombre del restaurante
  (`tenants/{id}.name|label`, con caché local y fallback al ID) junto al rol, en
  vez del nombre de la persona guardado en `all_user`.
- Sin cambios en `firestore.rules`, `firestore.indexes.json` ni en la frecuencia
  de sondeo (sigue en 12 s). Sin `onSnapshot`.

## Nota para la prueba

Los pedidos antiguos que ya estaban marcados como sincronizados en la copia local
del dispositivo no se reenvían automáticamente (el listado REST puede paginar y
reenviarlos podría duplicarlos). Para probar, crea pedidos y mueve mesas **con esta
APK** y verifícalos en Firestore.

## Limitación

La APK está firmada con la clave debug de Flutter: es instalable por sideload,
pero **no es válida para Google Play**. Para publicación en Play Store hace falta
generar un keystore de release y un AAB firmado.
