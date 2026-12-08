// Tests the passport backup rules (passports/{uid}) against the Firestore
// emulator. Run with `npm test` (needs Java 21+, see README.md).
import {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} from '@firebase/rules-unit-testing';
import { readFileSync } from 'node:fs';
import {
  doc,
  setDoc,
  getDoc,
  deleteDoc,
  serverTimestamp,
} from 'firebase/firestore';

const env = await initializeTestEnvironment({
  projectId: 'demo-xp-rules',
  firestore: {
    rules: readFileSync('../firestore.rules', 'utf8'),
    host: '127.0.0.1',
    port: 8085,
  },
});

let passed = 0;
let failed = 0;
async function check(name, expectation) {
  try {
    await expectation();
    console.log('  PASS', name);
    passed++;
  } catch (e) {
    console.log('  FAIL', name, '->', String(e.message).split('\n')[0]);
    failed++;
  }
}

const db = (uid) => env.authenticatedContext(uid).firestore();
const anon = () => env.unauthenticatedContext().firestore();
const passport = (d, uid = 'alice') => doc(d, `passports/${uid}`);
const backup = (over = {}) => ({
  checkIns: [
    { spotId: 'varanasi-assi-ghat', at: '2026-11-24T08:00:00.000', method: 'qr' },
  ],
  spotChoices: { 'trip-1|place-9': 'jaipur-jantar-mantar' },
  number: 'T4821937',
  issuedOn: '2026-12-08T00:00:00.000',
  seenKeys: ['city:varanasi'],
  updatedAt: serverTimestamp(),
  ...over,
});

await env.clearFirestore();
console.log('Passport backup');
await check('the owner backs up her passport', () =>
  assertSucceeds(setDoc(passport(db('alice')), backup())));
await check('the owner reads it back', () =>
  assertSucceeds(getDoc(passport(db('alice')))));
await check('nobody else can read it', () =>
  assertFails(getDoc(passport(db('bob')))));
await check('signed-out users cannot read it', () =>
  assertFails(getDoc(passport(anon()))));
await check('nobody else can write it', () =>
  assertFails(setDoc(passport(db('bob')), backup())));
await check('extra fields are refused', () =>
  assertFails(setDoc(passport(db('alice')), backup({ xp: 9999 }))));
await check('a client clock is refused', () =>
  assertFails(
    setDoc(passport(db('alice')), backup({ updatedAt: new Date(2030, 0, 1) })),
  ));
await check('check-ins must be a list', () =>
  assertFails(setDoc(passport(db('alice')), backup({ checkIns: 'lots' }))));
await check('an empty passport is fine', () =>
  assertSucceeds(
    setDoc(
      passport(db('alice')),
      backup({ checkIns: [], spotChoices: {}, seenKeys: [], number: null }),
    ),
  ));
await check('nobody else can delete it', () =>
  assertFails(deleteDoc(passport(db('bob')))));
await check('the owner deletes it (account deletion)', () =>
  assertSucceeds(deleteDoc(passport(db('alice')))));

console.log(`\n${passed} passed, ${failed} failed`);
await env.cleanup();
process.exit(failed === 0 ? 0 : 1);
