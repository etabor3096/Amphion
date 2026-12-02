// Rules tests (P0-04, RC-01, RC-02). They run against the local emulators, never a real Firebase project: the
// project ID starts with "demo-", which the emulators treat as offline. Run with `npm run test:emulators`.
import { readFileSync } from 'node:fs';
import { afterAll, beforeAll, beforeEach, describe, it } from 'vitest';
import {
  assertFails,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import { doc, getDoc, setDoc, deleteDoc } from 'firebase/firestore';
import { ref, getBytes, uploadBytes } from 'firebase/storage';

let env;

beforeAll(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-amphion',
    firestore: { rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8') },
    storage: { rules: readFileSync(new URL('../storage.rules', import.meta.url), 'utf8') },
  });
});

beforeEach(async () => {
  await env.clearFirestore();
  await env.clearStorage();
});

afterAll(async () => {
  await env?.cleanup();
});

describe('Firestore denies everything by default', () => {
  it('denies an unauthenticated read', async () => {
    const db = env.unauthenticatedContext().firestore();
    await assertFails(getDoc(doc(db, 'songs/any-song')));
  });

  it('denies an unauthenticated write', async () => {
    const db = env.unauthenticatedContext().firestore();
    await assertFails(setDoc(doc(db, 'songs/any-song'), { title: 'x' }));
  });

  it('denies a signed-in user their own data until the owner rules exist (P2-04)', async () => {
    const db = env.authenticatedContext('alice').firestore();
    await assertFails(getDoc(doc(db, 'users/alice/songs/any-song')));
    await assertFails(setDoc(doc(db, 'users/alice/songs/any-song'), { title: 'x' }));
  });

  it('denies a signed-in user someone else\'s data', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'users/bob/songs/s1'), { title: 'bob song' });
    });
    const db = env.authenticatedContext('alice').firestore();
    await assertFails(getDoc(doc(db, 'users/bob/songs/s1')));
    await assertFails(deleteDoc(doc(db, 'users/bob/songs/s1')));
  });
});

describe('Storage denies everything by default', () => {
  it('denies an unauthenticated read', async () => {
    const storage = env.unauthenticatedContext().storage();
    await assertFails(getBytes(ref(storage, 'audio/any.mp3')));
  });

  it('denies an unauthenticated write', async () => {
    const storage = env.unauthenticatedContext().storage();
    await assertFails(uploadBytes(ref(storage, 'audio/any.mp3'), new Uint8Array([1, 2, 3])));
  });

  it('denies a signed-in user until the owner rules exist (P2-04)', async () => {
    const storage = env.authenticatedContext('alice').storage();
    await assertFails(getBytes(ref(storage, 'users/alice/audio/any.mp3')));
    await assertFails(uploadBytes(ref(storage, 'users/alice/audio/any.mp3'), new Uint8Array([1])));
  });
});
