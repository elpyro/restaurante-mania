# Distribución APK — Restaurante Manía

## Archivo

- `restaurante-mania-v2.0.0-ajustes-ui3.apk` — 64,0 MB (67.052.368 bytes)
- Versión pubspec: `2.0.0+2`
- Paquete Android: `com.softwaremania.restaurantemania`
- SHA256: `fbdfaeae5d4d72a3a7d6b2a0504dd1b4c7a60f212b6ef8ac140107d660e4a5d7`
  (también en `restaurante-mania-v2.0.0-ajustes-ui3.apk.sha256`)

## Compilación

Generada desde `feature/app-admin-terminologia-notificaciones` con ajustes de UI
(receta por unidad, modal de mesas desplazable, texto de apariencia web y sin
FAB de pérdidas para cocinero):

```powershell
flutter build apk --release \
  --dart-define=DIRECT_FIRESTORE=true \
  --dart-define=FIREBASE_PROJECT_ID=restaurante-mania-e47a0 \
  --dart-define=FIREBASE_WEB_API_KEY=<clave-web-publica>
```

La clave web es pública (cliente Firebase); no se incluyen secretos en la APK.

## Instalación

```powershell
adb install -r restaurante-mania-v2.0.0-ajustes-ui3.apk
```

Para verificar la integridad antes de instalar:

```powershell
certutil -hashfile restaurante-mania-v2.0.0-ajustes-ui3.apk SHA256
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

### Notificaciones y auditoría (2026-11-30)

- **Nueve tonos:** `classic`, `chime`, `bell` («Campanita»), `double`, `soft`,
  `ring`, `triple`, `pulse` y `alarm`. `chime` y `bell` son melodías distintas;
  los cinco nuevos WAV se empaquetan en el plugin nativo.
- **«Notificaciones» como pestaña inferior** para cajero, mesero y cocinero; el
  administrador sigue ajustando los avisos desde el acordeón de Configuración.
- **Aviso «Pedido cobrado» (`paid_order`):** tono Campanita, importancia alta y
  filtro «Cobrados». Llega a todos los roles; el dispositivo que originó el cobro
  se excluye por `paidBy`/`lastChangedBy`/`updatedBy`. `shift_closed` solo se
  envía a administradores.
- **Trigger `notifyOrderPaid`** añadido a Cloud Functions (TypeScript, Admin SDK,
  stateless), compilado con `tsc` y **desplegado** en `restaurante-mania-e47a0`
  (v2, `us-central1`, activo según `firebase functions:list`). La APK además
  avisa por su cuenta con `showLocal`; el push a otros dispositivos ya está
  operativo.
- **Auditoría estable:** `mergeOrderAudits()` fusiona el historial local y el
  remoto sin duplicados y lo ordena cronológicamente. Un documento remoto más
  viejo que la última escritura local ya no revierte el estado/cobro ni borra las
  entradas recientes. El `auditLog` viaja en el `PATCH` de Firestore directo.
- **Foto de plato:** «Elegir de la galería» y «Tomar foto» comprimen a
  `imageQuality: 90`, máximo `2048×2048`. Al guardar un plato con imagen nueva se
  borra de Storage la foto anterior (si pertenece al bucket); un fallo de red no
  impide el guardado.
- **Línea de estados:** helper compartido `orderStatusTimeline()` y versión
  compacta en la lista de pedidos (puntos/conectores + etiqueta del estado).

### Web: carrito y bucle de redirecciones

El carrito **no usa Firestore**: se guarda en `localStorage`
(`rm_<tenant>_cart_v1`, o `rm_cart_v1` para `mania`). Por tanto
`firestore.rules` no podía impedir «Agregar al carrito». La causa real era el
proxy de Next 16: al reescribir `/menu/restaurante-<id>/...` a la ruta interna
`/inicio`, la siguiente evaluación trataba `/inicio` como ruta pública y
redirigía a `/menu` → `mania`, hasta agotar las redirecciones. La página nunca
cargaba y el botón no existía. `src/proxy.ts` marca ahora el rewrite con
`x-rm-rewritten` y deja pasar las rutas internas. Verificado en `next start`:
la menú del tenant carga con 200 y clic en «Agregar» escribe
`rm_los-pollos-hermanos_cart_v1`. Web: `build`, `typecheck` y 140 tests OK.

## Ajustes UI (2026-11-30)

- **Receta «Cantidad por porción»:** la etiqueta del modal muestra la unidad
  configurada del ingrediente seleccionado, por ejemplo «Gramos por porción»,
  «Mililitros por porción» o «Unidades por porción».
- **Modal Mesa N:** la ficha usa `SingleChildScrollView` con padding inferior
  seguro (`viewInsets`) para que el botón «Tomar pedido» no quede tapado en
  pantallas pequeñas o con barras de gestos/teclado.
- **Inicio admin / «Ver página web»:** el texto «Información de hosting en
  proceso» se reemplazó por «Cambiar apariencia en Configuración», tanto en la
  tarjeta como en el diálogo informativo.
- **Cocinero:** se eliminó el FAB flotante «Registrar pérdida» del dashboard;
  el acceso a pérdidas sigue disponible desde la tarjeta/sección correspondiente
  cuando aplica.

## Nota para la prueba

Los pedidos antiguos que ya estaban marcados como sincronizados en la copia local
del dispositivo no se reenvían automáticamente (el listado REST puede paginar y
reenviarlos podría duplicarlos). Para probar, crea pedidos y mueve mesas **con esta
APK** y verifícalos en Firestore.

## Limitación

La APK está firmada con la clave debug de Flutter: es instalable por sideload,
pero **no es válida para Google Play**. Para publicación en Play Store hace falta
generar un keystore de release y un AAB firmado.
