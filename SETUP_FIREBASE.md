# Fase 2 — Setup de Firebase (pasos interactivos)

Estos pasos requieren tu cuenta de Google y son interactivos, así que los corres
tú. En la sesión de Claude Code puedes ejecutarlos escribiendo `! <comando>`.

## 1. Instalar herramientas (una sola vez)

```bash
npm install -g firebase-tools
dart pub global activate flutterfire_cli
```

## 2. Login y crear el proyecto

```bash
firebase login
firebase projects:create child-goal-app   # o créalo en console.firebase.google.com
```

Elige región **europe-west** al crear Firestore si te aplica GDPR.

## 3. Conectar la app Flutter a Firebase

Desde la raíz del repo:

```bash
flutterfire configure --project=child-goal-app
```

Esto genera `lib/firebase_options.dart` y registra las apps Android/iOS/web.

## 4. Añadir dependencias

```bash
flutter pub add firebase_core firebase_auth cloud_firestore cloud_functions
```

> Hasta aquí no se toca `main.dart`. La inicialización de Firebase se conecta en
> la Fase 4 (UI). El motor económico (`lib/economy/`) y los mappers
> (`lib/data/`) ya están listos y son Firebase-free.

## 5. Desplegar las reglas (ya escritas en este repo)

```bash
firebase deploy --only firestore:rules,firestore:indexes
```

## 6. Probar con el emulador (sin tocar producción)

```bash
firebase emulators:start
```

---

# Diseño de autenticación (PIN de 6 dígitos por rol)

La autoridad de rol son los **custom claims** del token: `{ role, familyId }`.
Solo el backend los asigna → un niño no puede auto-promoverse.

## Flujo (se implementa en la Fase 3, Cloud Functions)

1. La app llama a una función `verifyPin({ familyId, profileId, pin })`.
2. La función:
   - Busca el hash del PIN del perfil en una colección **no legible por
     clientes** (reglas `read/write: if false`; solo Admin SDK).
   - Verifica con **bcrypt/scrypt + salt por perfil** (nunca PIN en claro).
   - Aplica **rate-limit**: 5 intentos fallidos → bloqueo temporal (contador en
     doc server-only). Esto cierra la fuerza bruta a 1M combinaciones.
   - Si es válido, emite un **custom token** con
     `admin.auth().createCustomToken(uid, { role, familyId })`.
3. La app hace `signInWithCustomToken(token)` → ya tiene el claim correcto.

## Puntos clave de seguridad

- **Dos PINs distintos por rol**: el del niño (sesión + gasto) y el del
  padre/tutor (aprobar). El PIN del padre es el que protege la economía.
- El PIN **nunca** se valida ni se almacena en el dispositivo del niño: la
  comparación ocurre en la función, contra un hash que el cliente no puede leer.
- Upgrade futuro sin cambiar el modelo de datos: el padre pasa a Firebase Auth
  real (email/contraseña) y el niño sigue con PIN.

---

# Esquema de Firestore

```
families/{familyId}
  ├─ members/{uid}          # rol legible para UI (autoridad = claim)   [backend write]
  ├─ taskTemplates/{id}     # title, estimatedMinutes, tier, evidencia   [padre/tutor write]
  ├─ taskInstances/{id}     # templateId, childUid, status, evidence     [niño crea pending]
  ├─ ledgerEntries/{id}     # APPEND-ONLY, fuente de verdad del saldo     [SOLO backend]
  ├─ wallets/{childUid}     # caché de saldo derivada del ledger          [SOLO backend]
  └─ config/{economy}       # topes y ventanas                            [padre/tutor write]
```

Las reglas en `firestore.rules` ya implementan exactamente este modelo, con
`ledgerEntries` y `wallets` cerrados a todo cliente (`allow write: if false`).
La aprobación de tareas (transición a `approved` + asiento en el ledger) está
reservada al backend, que usa Admin SDK y por diseño ignora las reglas.

La colección `secrets/{profileId}` (hashes de PIN) NO está declarada en las
reglas, por lo que cae en el deny por defecto: solo el Admin SDK la lee/escribe.

---

# Fase 3 — Cloud Functions (ya escritas en `functions/`)

Callables implementadas (región `europe-west1`):

| Función | Quién | Qué hace |
|---|---|---|
| `verifyPin` | cualquiera | Verifica el PIN (scrypt) con rate-limit (5 intentos → bloqueo 5 min) y emite un custom token con claims `{role, familyId}`. |
| `setPin` | solo padre | Crea/actualiza el PIN hasheado de un perfil. |
| `approveTask` | padre/tutor | Reusa el motor económico, calcula puntos y escribe el ledger + wallet en una transacción (idempotente por `earn_{instanceId}`). |
| `spendGameTime` | niño | Valida ventana, tope diario, saldo y conduct hold; debita el ledger. |

## 1. Instalar deps y compilar

```bash
cd functions
npm install
npm run build   # tsc
npm test        # 20 tests espejo del motor (vitest)
```

## 2. Bootstrap del primer padre y niño (una sola vez)

`setPin` exige un padre con claims, pero el primer padre aún no los tiene. El
script `functions/scripts/bootstrap.mjs` lo resuelve con el Admin SDK:

```bash
# Descarga serviceAccount.json: Console > Project settings > Service accounts
export GOOGLE_APPLICATION_CREDENTIALS=/ruta/serviceAccount.json
cd functions
FAMILY_ID=casa PARENT_PIN=123456 CHILD_PIN=654321 CHILD_NICK=Pibe \
  node scripts/bootstrap.mjs
```

Imprime el `familyId` y los `profileId` ('parent' / 'child') que la app usa para
llamar a `verifyPin`.

## 3. Probar local con emuladores

```bash
firebase emulators:start
```

## 4. Desplegar

```bash
firebase deploy --only functions,firestore:rules,firestore:indexes
```

> El cliente Flutter debe inicializar `cloud_functions` apuntando a la región
> `europe-west1`. La conexión real de la app se hace en la Fase 4.

---

# Fase 5 — Endurecimiento

## Cambios de seguridad

- **Racha calculada en el servidor.** `approveTask` deriva la racha del ledger
  (`computeStreakDays`); el cliente ya NO la envía → no se puede falsear el bonus.
- **Evidencia con foto in-app.** El niño captura SOLO con cámara (no galería); se
  sube a Storage y se guarda su hash SHA-256. El backend rechaza el reúso del
  mismo hash (`duplicateEvidence`). Reglas en `storage.rules` (solo familia,
  ≤5 MB, `image/*`).

## Desplegar Storage

```bash
firebase deploy --only storage
```

## Backups de Firestore (export programado)

Firestore no tiene "deshacer"; programa exports a un bucket de Cloud Storage.

```bash
# Bucket de backups (una vez)
gsutil mb -l europe-west1 gs://child-goal-app-backups

# Export manual de prueba
gcloud firestore export gs://child-goal-app-backups/$(date +%Y%m%d) \
  --project=child-goal-app

# Export diario automático (Cloud Scheduler + función, o el comando vía cron):
gcloud firestore export gs://child-goal-app-backups/$(date +%Y%m%d)
```

Programa ese comando en un cron diario (o un Cloud Scheduler job). Restaurar:
`gcloud firestore import gs://child-goal-app-backups/<fecha>`.

## Pruebas contra el emulador (recomendado antes de cada deploy)

```bash
cd functions && npm test     # 23 tests del motor (incluye racha)
firebase emulators:start     # auth + firestore + functions + storage
```
