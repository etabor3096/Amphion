// Rules tests (P0-04, P2-04, RC-01, RC-02). They run against the local emulators, never a real Firebase project: the
// project ID starts with "demo-", which the emulators treat as offline. Run with `npm run test:emulators`.
//
// "alice" owns the data in these tests; "bob" is the second user who must never reach it.
import { readFileSync } from 'node:fs';
import { afterAll, beforeAll, beforeEach, describe, it } from 'vitest';
import { assertFails, assertSucceeds, initializeTestEnvironment } from '@firebase/rules-unit-testing';
import {
  collection, collectionGroup, deleteDoc, doc, getDoc, getDocs, query, serverTimestamp, setDoc, Timestamp, updateDoc, where,
  writeBatch,
} from 'firebase/firestore';
import { deleteObject, getBytes, getMetadata, listAll, ref, uploadBytes } from 'firebase/storage';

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

const alice = () => env.authenticatedContext('alice');
const bob = () => env.authenticatedContext('bob');
const stranger = () => env.unauthenticatedContext();

const SONG = 'users/alice/songs/s1';
const CHUNK = 'users/alice/songs/s1/tabs/guitar_0';
const FOLDER = 'users/alice/folders/f1';
const HASH = 'a'.repeat(64);

const newSong = (changes = {}) => ({
  title: 'My song',
  artist: null,
  folderId: null,
  duration: 200,
  audioSha256: HASH,
  createdAt: serverTimestamp(),
  status: 'processing',
  ...changes,
});

/** Writes as the processing service does, past the rules. */
const asService = (work) => env.withSecurityRulesDisabled(async (context) => work(context.firestore(), context.storage()));

const seed = (status = 'ready') => asService(async (db) => {
  await setDoc(doc(db, 'users/alice'), { displayName: 'Alice' });
  await setDoc(doc(db, SONG), { ...newSong({ status }), createdAt: Timestamp.now(), key: 'E minor' });
  await setDoc(doc(db, CHUNK), { instrument: 'guitar', beats: [0.5], notes: [], chords: [] });
  await setDoc(doc(db, FOLDER), { name: 'Practice', createdAt: Timestamp.now() });
});

describe('another user and a signed-out visitor reach nothing', () => {
  for (const [who, context] of [['a second user', bob], ['a signed-out visitor', stranger]]) {
    it(`${who} cannot read the owner's data`, async () => {
      await seed();
      const db = context().firestore();
      for (const path of ['users/alice', SONG, CHUNK, FOLDER]) {
        await assertFails(getDoc(doc(db, path)));
      }
      for (const path of ['users/alice/songs', 'users/alice/songs/s1/tabs', 'users/alice/folders']) {
        await assertFails(getDocs(collection(db, path)));
      }
    });

    it(`${who} cannot write or delete the owner's data`, async () => {
      await seed();
      const db = context().firestore();
      await assertFails(setDoc(doc(db, 'users/alice'), { displayName: 'Mallory' }));
      await assertFails(setDoc(doc(db, 'users/alice/songs/s2'), newSong()));
      await assertFails(updateDoc(doc(db, SONG), { title: 'Taken' }));
      await assertFails(updateDoc(doc(db, CHUNK), { notes: [] }));
      await assertFails(updateDoc(doc(db, FOLDER), { name: 'Taken' }));
      for (const path of ['users/alice', SONG, CHUNK, FOLDER]) {
        await assertFails(deleteDoc(doc(db, path)));
      }
    });

    it(`${who} cannot touch the owner's files`, async () => {
      await asService(async (_, storage) => {
        await uploadBytes(ref(storage, 'uploads/alice/s1'), new Uint8Array([1]), { contentType: 'audio/mp4' });
        await uploadBytes(ref(storage, 'artwork/alice/s1'), new Uint8Array([1]), { contentType: 'image/jpeg' });
      });
      const storage = context().storage();
      await assertFails(getBytes(ref(storage, 'uploads/alice/s1')));
      await assertFails(getBytes(ref(storage, 'artwork/alice/s1')));
      await assertFails(uploadBytes(ref(storage, 'uploads/alice/s1'), new Uint8Array([2]), { contentType: 'audio/mp4' }));
      await assertFails(uploadBytes(ref(storage, 'artwork/alice/s1'), new Uint8Array([2]), { contentType: 'image/jpeg' }));
      await assertFails(deleteObject(ref(storage, 'uploads/alice/s1')));
      await assertFails(deleteObject(ref(storage, 'artwork/alice/s1')));
    });
  }
});

describe('another user cannot create, list or query across users (P8-03)', () => {
  it('a second user cannot create anything new under the owner\'s path', async () => {
    const db = bob().firestore();
    // Nothing exists yet, so each of these is a create, not an update.
    await assertFails(setDoc(doc(db, 'users/alice'), { displayName: 'Mallory' }));
    await assertFails(setDoc(doc(db, SONG), newSong()));
    await assertFails(setDoc(doc(db, FOLDER), { name: 'Taken', createdAt: serverTimestamp() }));
    await seed();
    await assertFails(setDoc(doc(db, 'users/alice/songs/s1/tabs/bass_0'), { notes: [] }));
    await assertFails(setDoc(doc(db, 'users/alice/folders/f2'), { name: 'Taken', createdAt: serverTimestamp() }));
  });

  it('a second user cannot retry the owner\'s Failed song', async () => {
    await seed('failed');
    await assertFails(updateDoc(doc(bob().firestore(), SONG), { status: 'processing' }));
  });

  it('nobody can query songs or tabs across users, not even a signed-in owner', async () => {
    await seed();
    for (const context of [bob, alice, stranger]) {
      const db = context().firestore();
      await assertFails(getDocs(collectionGroup(db, 'songs')));
      await assertFails(getDocs(query(collectionGroup(db, 'songs'), where('status', '==', 'processing'))));
      await assertFails(getDocs(collectionGroup(db, 'tabs')));
      await assertFails(getDocs(collectionGroup(db, 'folders')));
    }
    await assertFails(getDocs(collection(bob().firestore(), 'users')));
  });

  it('a second user cannot upload new files under the owner\'s folders', async () => {
    const storage = bob().storage();
    await assertFails(uploadBytes(ref(storage, 'uploads/alice/s2'), new Uint8Array([1]), { contentType: 'audio/mp4' }));
    await assertFails(uploadBytes(ref(storage, 'artwork/alice/s2'), new Uint8Array([1]), { contentType: 'image/jpeg' }));
  });

  it('only the owner lists her own artwork; nobody lists uploads or reads another user\'s file details', async () => {
    await asService(async (_, storage) => {
      await uploadBytes(ref(storage, 'uploads/alice/s1'), new Uint8Array([1]), { contentType: 'audio/mp4' });
      await uploadBytes(ref(storage, 'artwork/alice/s1'), new Uint8Array([1]), { contentType: 'image/jpeg' });
    });
    for (const context of [bob, stranger]) {
      const storage = context().storage();
      for (const folder of ['uploads', 'uploads/alice', 'artwork', 'artwork/alice']) {
        await assertFails(listAll(ref(storage, folder)));
      }
    }
    const own = alice().storage();
    for (const folder of ['uploads', 'uploads/alice', 'artwork']) {
      await assertFails(listAll(ref(own, folder)));
    }
    // The owner's own artwork folder is readable to her, and that includes listing it.
    await assertSucceeds(listAll(ref(own, 'artwork/alice')));
    for (const context of [bob, stranger]) {
      await assertFails(getMetadata(ref(context().storage(), 'uploads/alice/s1')));
      await assertFails(getMetadata(ref(context().storage(), 'artwork/alice/s1')));
    }
  });
});

describe('the owner and songs', () => {
  it('creates a song as Processing and reads it back', async () => {
    const db = alice().firestore();
    await assertSucceeds(setDoc(doc(db, SONG), newSong()));
    await assertSucceeds(getDoc(doc(db, SONG)));
    await assertSucceeds(getDocs(collection(db, 'users/alice/songs')));
  });

  it('cannot create a song as Ready or Failed', async () => {
    const db = alice().firestore();
    await assertFails(setDoc(doc(db, SONG), newSong({ status: 'ready' })));
    await assertFails(setDoc(doc(db, SONG), newSong({ status: 'failed' })));
  });

  it('cannot create a song with results, a bad fingerprint, too long, or backdated', async () => {
    const db = alice().firestore();
    await assertFails(setDoc(doc(db, SONG), newSong({ key: 'E minor' })));
    await assertFails(setDoc(doc(db, SONG), newSong({ audioSha256: 'nope' })));
    await assertFails(setDoc(doc(db, SONG), newSong({ duration: 246 })));
    await assertFails(setDoc(doc(db, SONG), newSong({ duration: 0 })));
    await assertFails(setDoc(doc(db, SONG), newSong({ title: '' })));
    await assertFails(setDoc(doc(db, SONG), newSong({ createdAt: Timestamp.fromMillis(0) })));
  });

  it('cannot set a song Ready', async () => {
    await seed('processing');
    await assertFails(updateDoc(doc(alice().firestore(), SONG), { status: 'ready' }));
  });

  it('can retry a Failed song and make no other status change', async () => {
    await seed('failed');
    const db = alice().firestore();
    await assertFails(updateDoc(doc(db, SONG), { status: 'ready' }));
    await assertSucceeds(updateDoc(doc(db, SONG), { status: 'processing' }));
    await assertFails(updateDoc(doc(db, SONG), { status: 'failed' }));
    await seed('ready');
    await assertFails(updateDoc(doc(db, SONG), { status: 'processing' }));
  });

  it('renames, moves and deletes a song', async () => {
    await seed();
    const db = alice().firestore();
    await assertSucceeds(updateDoc(doc(db, SONG), { title: 'New name', artist: 'Me', folderId: 'f1' }));
    await assertSucceeds(updateDoc(doc(db, SONG), { folderId: null, flaggedCount: 3, artworkUpdatedAt: serverTimestamp() }));
    await assertSucceeds(deleteDoc(doc(db, SONG)));
  });

  it('sets a song\'s artwork date from the phone, resets it, and keeps it a date (US-18)', async () => {
    await seed();
    const db = alice().firestore();
    await assertSucceeds(updateDoc(doc(db, SONG), { artworkUpdatedAt: Timestamp.fromMillis(1765000000123) }));
    await assertSucceeds(updateDoc(doc(db, SONG), { artworkUpdatedAt: null }));
    await assertFails(updateDoc(doc(db, SONG), { artworkUpdatedAt: 'yesterday' }));
    await assertFails(updateDoc(doc(bob().firestore(), SONG), { artworkUpdatedAt: Timestamp.now() }));
  });

  it('cannot change what the audio or the analysis said', async () => {
    await seed();
    const db = alice().firestore();
    for (const change of [{ key: 'C major' }, { duration: 10 }, { audioSha256: 'b'.repeat(64) }, { schemaVersion: 2 }]) {
      await assertFails(updateDoc(doc(db, SONG), change));
    }
  });
});

describe('the owner and results', () => {
  it('reads, corrects and deletes a tab', async () => {
    await seed();
    const db = alice().firestore();
    await assertSucceeds(getDocs(collection(db, 'users/alice/songs/s1/tabs')));
    await assertSucceeds(updateDoc(doc(db, CHUNK), { notes: [{ id: 'n1', fret: 3 }], chords: [] }));
    await assertSucceeds(deleteDoc(doc(db, CHUNK)));
  });

  it('cannot write a tab of its own or change the beat grid', async () => {
    await seed();
    const db = alice().firestore();
    await assertFails(setDoc(doc(db, 'users/alice/songs/s1/tabs/guitar_1'), { notes: [] }));
    await assertFails(updateDoc(doc(db, CHUNK), { beats: [] }));
    await assertFails(updateDoc(doc(db, CHUNK), { notes: 'not a list' }));
  });
});

describe('the owner, profile and folders', () => {
  it('keeps a display name and settings, and nothing else', async () => {
    const db = alice().firestore();
    await assertSucceeds(setDoc(doc(db, 'users/alice'), { displayName: 'Alice', settings: {} }));
    await assertSucceeds(getDoc(doc(db, 'users/alice')));
    await assertFails(updateDoc(doc(db, 'users/alice'), { admin: true }));
    await assertSucceeds(deleteDoc(doc(db, 'users/alice')));
  });

  it('creates, renames and deletes folders', async () => {
    const db = alice().firestore();
    await assertSucceeds(setDoc(doc(db, FOLDER), { name: 'Practice', createdAt: serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(db, FOLDER), { name: 'Gigs' }));
    await assertFails(updateDoc(doc(db, FOLDER), { name: '' }));
    await assertSucceeds(deleteDoc(doc(db, FOLDER)));
  });

  it('deletes a folder and moves its songs to All Songs in one write (US-16)', async () => {
    await seed();
    await asService((db) => updateDoc(doc(db, SONG), { folderId: 'f1' }));
    const db = alice().firestore();
    const batch = writeBatch(db);
    batch.update(doc(db, SONG), { folderId: null });
    batch.delete(doc(db, FOLDER));
    await assertSucceeds(batch.commit());
    await assertSucceeds(getDoc(doc(db, SONG)));
  });

  it('has nothing outside its own user path', async () => {
    const db = alice().firestore();
    await assertFails(setDoc(doc(db, 'songs/s1'), newSong()));
    await assertFails(setDoc(doc(db, 'users/alice/other/x'), { a: 1 }));
  });
});

describe('the owner and files', () => {
  const upload = (path, contentType, bytes = 3) =>
    uploadBytes(ref(alice().storage(), path), new Uint8Array(bytes), { contentType });

  it('uploads audio of the accepted types, and cannot read it back', async () => {
    for (const type of ['audio/mpeg', 'audio/mp4', 'audio/x-m4a', 'audio/wav', 'audio/x-wav']) {
      await assertSucceeds(upload('uploads/alice/s1', type));
    }
    await assertFails(getBytes(ref(alice().storage(), 'uploads/alice/s1')));
    await assertSucceeds(deleteObject(ref(alice().storage(), 'uploads/alice/s1')));
  });

  it('cannot upload other types or empty files', async () => {
    await assertFails(upload('uploads/alice/s1', 'video/mp4'));
    await assertFails(upload('uploads/alice/s1', 'application/octet-stream'));
    await assertFails(upload('uploads/alice/s1', 'audio/mp4', 0));
  });

  it('keeps artwork of at most 1 MB', async () => {
    await assertSucceeds(upload('artwork/alice/s1', 'image/jpeg', 1024 * 1024));
    await assertSucceeds(getBytes(ref(alice().storage(), 'artwork/alice/s1')));
    await assertFails(upload('artwork/alice/s1', 'image/jpeg', 1024 * 1024 + 1));
    await assertFails(upload('artwork/alice/s1', 'image/gif'));
    await assertSucceeds(deleteObject(ref(alice().storage(), 'artwork/alice/s1')));
  });

  it('has nothing outside the two folders', async () => {
    await assertFails(upload('audio/alice/s1', 'audio/mp4'));
  });
});
