import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import assert from 'node:assert/strict';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import { doc, getDoc, setDoc } from 'firebase/firestore';

const projectId = 'demo-tilapia-manager';
const rulesPath = path.resolve(process.cwd(), '..', 'firestore.rules');
const firestoreRules = fs.readFileSync(rulesPath, 'utf8');

const testEnv = await initializeTestEnvironment({
  projectId,
  firestore: {
    rules: firestoreRules,
  },
});

function userDb(uid) {
  return testEnv.authenticatedContext(uid).firestore();
}

test.afterEach(async () => {
  await testEnv.clearFirestore();
});

test.after(async () => {
  await testEnv.cleanup();
});

test('unauthenticated user cannot read user profile', async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'users/alice'), {
      farmName: 'Alice Farm',
    });
  });

  const unauthDb = testEnv.unauthenticatedContext().firestore();
  await assertFails(getDoc(doc(unauthDb, 'users/alice')));
});

test('owner can create and read own user profile', async () => {
  const aliceDb = userDb('alice');

  await assertSucceeds(
    setDoc(doc(aliceDb, 'users/alice'), {
      farmName: 'Alice Farm',
      location: 'Laguna',
    }),
  );

  const snap = await assertSucceeds(getDoc(doc(aliceDb, 'users/alice')));
  assert.equal(snap.exists(), true);
  assert.equal(snap.data().farmName, 'Alice Farm');
});

test('user cannot read another user profile', async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'users/alice'), {
      farmName: 'Alice Farm',
    });
  });

  const bobDb = userDb('bob');
  await assertFails(getDoc(doc(bobDb, 'users/alice')));
});

test('owner can write nested pond, scan, and harvest docs', async () => {
  const aliceDb = userDb('alice');

  await assertSucceeds(
    setDoc(doc(aliceDb, 'users/alice/ponds/p1'), {
      name: 'Pond 1',
      fishCount: 100,
    }),
  );

  await assertSucceeds(
    setDoc(doc(aliceDb, 'users/alice/ponds/p1/scans/s1'), {
      stage: 'Starter',
      confidence: 78.1,
    }),
  );

  await assertSucceeds(
    setDoc(doc(aliceDb, 'users/alice/ponds/p1/harvests/h1'), {
      fishHarvested: 12,
      averageWeight: 0.4,
    }),
  );
});

test('cross-user access to nested docs is denied', async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await setDoc(doc(adminDb, 'users/alice/ponds/p1'), {
      name: 'Pond 1',
      fishCount: 100,
    });
    await setDoc(doc(adminDb, 'users/alice/ponds/p1/scans/s1'), {
      stage: 'Grower',
      confidence: 88.2,
    });
    await setDoc(doc(adminDb, 'users/alice/ponds/p1/harvests/h1'), {
      fishHarvested: 20,
      averageWeight: 0.5,
    });
  });

  const bobDb = userDb('bob');

  await assertFails(getDoc(doc(bobDb, 'users/alice/ponds/p1')));
  await assertFails(getDoc(doc(bobDb, 'users/alice/ponds/p1/scans/s1')));
  await assertFails(getDoc(doc(bobDb, 'users/alice/ponds/p1/harvests/h1')));
});

test('signed-in user cannot read config/groq', async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'config/groq'), {
      api_key: 'gsk_demo',
    });
  });

  const aliceDb = userDb('alice');
  await assertFails(getDoc(doc(aliceDb, 'config/groq')));
});
