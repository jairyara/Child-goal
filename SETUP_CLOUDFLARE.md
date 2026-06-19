# Setup Cloudflare (Workers + D1 + KV) — sin tarjeta, sin GCP

El backend autoritativo vive en `worker/`. El motor económico es el mismo que
ya está testeado (23 tests). Estos pasos son tuyos (interactivos); en la sesión
de Claude Code puedes correrlos con `! <comando>`.

## 0. Cuenta + login

Crea una cuenta gratis en cloudflare.com (no pide tarjeta para Workers/D1/KV).

```bash
cd worker
npm install
npx wrangler login
```

## 1. Crear D1 (base de datos)

```bash
npx wrangler d1 create child-goal-db
```

Copia el `database_id` que imprime y pégalo en `worker/wrangler.toml`
(reemplaza `REEMPLAZAR_TRAS_CREAR_D1`).

## 2. Crear KV (para las fotos de evidencia)

```bash
npx wrangler kv namespace create EVIDENCE
```

Copia el `id` y pégalo en `wrangler.toml` (reemplaza `REEMPLAZAR_TRAS_CREAR_KV`).

## 3. Aplicar el esquema

```bash
npm run db:apply:remote     # crea las tablas en la D1 de producción
# (opcional, para dev local: npm run db:apply:local)
```

## 4. Secreto del JWT

```bash
npx wrangler secret put JWT_SECRET
# pega una cadena larga y aleatoria (p.ej. salida de: openssl rand -hex 32)
```

Para `wrangler dev` local, crea `worker/.dev.vars` con:
```
JWT_SECRET=algo-largo-aleatorio
```

## 5. Bootstrap (familia + padre + niño)

```bash
FAMILY_ID=casa PARENT_PIN=123456 CHILD_PIN=654321 CHILD_NICK=Pibe \
  node scripts/bootstrap.mjs
npx wrangler d1 execute child-goal-db --remote --file=bootstrap.sql
```

Esto crea la familia `casa` con perfiles `parent` y `child`. (Borra
`bootstrap.sql` después; contiene los hashes.)

## 6. Desplegar el Worker

```bash
npm run deploy
```

Te da una URL tipo `https://child-goal.<tu-subdominio>.workers.dev`. Esa es la
`API_BASE`.

## 7. Correr la app apuntando al Worker

```bash
cd ..
flutter run --dart-define=API_BASE=https://child-goal.<tu-subdominio>.workers.dev
```

Entra como **Niño** o **Padre**, familia `casa`, con el PIN que pusiste.

### Notas

- **Dev local:** `cd worker && npm run dev` sirve en `http://localhost:8787`.
  Para iOS simulator usa esa URL; para **Android emulator** usa
  `http://10.0.2.2:8787` (y habilita cleartext, o simplemente usa la URL HTTPS
  del Worker desplegado, que es lo más simple).
- **Firebase quedó obsoleto:** `functions/`, `firestore.rules`, `storage.rules`,
  `firebase.json`, `firestore.indexes.json` y `SETUP_FIREBASE.md` ya no se usan;
  puedes borrarlos cuando quieras.
