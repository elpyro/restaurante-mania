# Restaurante Manía - Landing (huérfana)

Landing promocional independiente del resto del proyecto. No comparte rutas, componentes ni configuración con `web/`.

## Desarrollo

```bash
cd landing
npm install
npm run dev
```

## Build

```bash
npm run build
npm run preview
```

## Deploy en Firebase Hosting (mismo proyecto)

La configuración de hosting está en `../firebase/firebase.json` con target `restaurant-mania-soluccion`.

1. Crear el sitio en Firebase (solo la primera vez):

```bash
cd ../firebase
firebase hosting:sites:create restaurant-mania-soluccion
```

2. Construir la landing:

```bash
cd ../landing
npm install
npm run build
```

3. Desplegar:

```bash
cd ../firebase
firebase deploy --only hosting:restaurant-mania-soluccion
```

## Configuración rápida

Editar `src/config.ts`:

- `whatsappNumber` / mensajes de WhatsApp
- `youtubeVideoId`: pega el ID o URL de YouTube para mostrar el video demo
