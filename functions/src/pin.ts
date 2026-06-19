// Hashing de PIN con scrypt (crypto nativo de Node, sin dependencias).
// El PIN nunca se guarda en claro ni se valida en el dispositivo: solo aquí.

import { randomBytes, scryptSync, timingSafeEqual } from "node:crypto";

const KEYLEN = 64;

export function hashPin(pin: string): { salt: string; hash: string } {
  const salt = randomBytes(16).toString("hex");
  const hash = scryptSync(pin, salt, KEYLEN).toString("hex");
  return { salt, hash };
}

export function verifyPinHash(pin: string, salt: string, hash: string): boolean {
  const computed = scryptSync(pin, salt, KEYLEN);
  const expected = Buffer.from(hash, "hex");
  // Comparación en tiempo constante (anti timing attack).
  if (computed.length !== expected.length) return false;
  return timingSafeEqual(computed, expected);
}
