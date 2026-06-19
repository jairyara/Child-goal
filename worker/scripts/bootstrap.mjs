// Genera el SQL de arranque (familia + padre + niño con PINs hasheados).
// No toca la base directamente: produce `bootstrap.sql` para aplicarlo con
// wrangler. Así el primer padre existe sin necesidad de un endpoint admin.
//
// Uso:
//   FAMILY_ID=casa PARENT_PIN=123456 CHILD_PIN=654321 CHILD_NICK=Pibe \
//     node scripts/bootstrap.mjs
//   wrangler d1 execute child-goal-db --remote --file=bootstrap.sql

import { webcrypto as crypto } from "node:crypto";
import { writeFileSync } from "node:fs";

// Mismos parámetros que src/auth/pin.ts (PBKDF2-SHA256, 100k, 256 bits).
function toHex(buf) {
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
async function hashPin(pin) {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(pin),
    "PBKDF2",
    false,
    ["deriveBits"]
  );
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", salt, iterations: 100_000, hash: "SHA-256" },
    key,
    256
  );
  return { salt: toHex(salt.buffer), hash: toHex(bits) };
}

const familyId = process.env.FAMILY_ID ?? "casa";
const parentPin = process.env.PARENT_PIN;
const childPin = process.env.CHILD_PIN;
const childNick = process.env.CHILD_NICK ?? "Niño";
if (!parentPin || !childPin) {
  console.error("Faltan PARENT_PIN y/o CHILD_PIN");
  process.exit(1);
}

const parentUid = crypto.randomUUID();
const childUid = crypto.randomUUID();
const p = await hashPin(parentPin);
const ch = await hashPin(childPin);
const esc = (s) => s.replace(/'/g, "''");

const sql = `
INSERT INTO families (id, name, created_at) VALUES ('${esc(familyId)}', '${esc(familyId)}', ${Date.now()});
INSERT INTO members (family_id, uid, role, display_name) VALUES ('${esc(familyId)}', '${parentUid}', 'parent', 'Padre');
INSERT INTO members (family_id, uid, role, display_name) VALUES ('${esc(familyId)}', '${childUid}', 'child', '${esc(childNick)}');
INSERT INTO secrets (family_id, profile_id, uid, role, salt, hash, failed_attempts) VALUES ('${esc(familyId)}', 'parent', '${parentUid}', 'parent', '${p.salt}', '${p.hash}', 0);
INSERT INTO secrets (family_id, profile_id, uid, role, salt, hash, failed_attempts) VALUES ('${esc(familyId)}', 'child', '${childUid}', 'child', '${ch.salt}', '${ch.hash}', 0);
`.trim();

writeFileSync("bootstrap.sql", sql + "\n");
console.log("Escrito bootstrap.sql");
console.log("  familyId:", familyId, "| profileIds: 'parent', 'child'");
console.log("Aplícalo con:");
console.log("  wrangler d1 execute child-goal-db --remote --file=bootstrap.sql");
