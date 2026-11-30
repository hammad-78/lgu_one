// Firestore rules tests for the portal split. Run from this folder:
//   npm install && npm test
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  addDoc,
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  serverTimestamp,
  setDoc,
  updateDoc,
} from 'firebase/firestore';

let env;

const ADMIN = 'admin1';
const FLAGLESS_ADMIN = 'admin2'; // admins doc without an admin flag
const SOCIETY = 'society1';
const INACTIVE_SOCIETY = 'society2';
const STUDENT = 'student1';
const OTHER_STUDENT = 'student2';

const lguToken = (email) => ({ email, email_verified: true });

const as = {
  admin: () => env.authenticatedContext(ADMIN, { email: 'admin@example.com' }).firestore(),
  flaglessAdmin: () => env.authenticatedContext(FLAGLESS_ADMIN, { email: 'x@example.com' }).firestore(),
  society: () => env.authenticatedContext(SOCIETY, { email: 'ibtada@example.com' }).firestore(),
  inactiveSociety: () => env.authenticatedContext(INACTIVE_SOCIETY, { email: 'old@example.com' }).firestore(),
  student: () => env.authenticatedContext(STUDENT, lguToken('s1@lgu.edu.pk')).firestore(),
  otherStudent: () => env.authenticatedContext(OTHER_STUDENT, lguToken('s2@lgu.edu.pk')).firestore(),
  anon: () => env.unauthenticatedContext().firestore(),
};

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-lgu-rules',
    firestore: { rules: readFileSync(process.env.RULES_FILE ?? '../firestore.rules', 'utf8') },
  });
});

after(async () => {
  await env?.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'admins', ADMIN), { isAdmin: true, name: 'Admin' });
    await setDoc(doc(db, 'admins', FLAGLESS_ADMIN), { name: 'Not really' });
    await setDoc(doc(db, 'esociety_members', SOCIETY), { name: 'Ibtada' });
    await setDoc(doc(db, 'esociety_members', INACTIVE_SOCIETY), { name: 'Old', active: false });
    await setDoc(doc(db, 'esociety_ideas', 'idea1'), {
      studentUid: STUDENT,
      title: 'Idea',
      meetingAt: null,
      requestedAt: null,
      requestNote: '',
      deactivated: false,
    });
    await setDoc(doc(db, 'news', 'n1'), { title: 'News' });
    await setDoc(doc(db, 'events', 'e1'), { title: 'Event', status: 'approved' });
    await setDoc(doc(db, 'users', STUDENT), { name: 'Student' });
  });
});

describe('admin collections', () => {
  for (const col of ['news', 'jobs', 'events', 'societies']) {
    test(`admin can write ${col}`, async () => {
      await assertSucceeds(setDoc(doc(as.admin(), col, 'x'), { title: 'ok' }));
    });
    test(`society cannot write ${col}`, async () => {
      await assertFails(setDoc(doc(as.society(), col, 'x'), { title: 'no' }));
    });
    test(`student cannot write ${col}`, async () => {
      await assertFails(setDoc(doc(as.student(), col, 'x'), { title: 'no' }));
    });
    test(`admins doc without a flag cannot write ${col}`, async () => {
      await assertFails(setDoc(doc(as.flaglessAdmin(), col, 'x'), { title: 'no' }));
    });
  }

  test('society cannot edit or delete news', async () => {
    await assertFails(updateDoc(doc(as.society(), 'news', 'n1'), { title: 'hacked' }));
    await assertFails(deleteDoc(doc(as.society(), 'news', 'n1')));
  });

  test('society cannot send admin notifications or read users', async () => {
    await assertFails(addDoc(collection(as.society(), 'admin_notifications'), { title: 'x' }));
    await assertFails(getDoc(doc(as.society(), 'users', STUDENT)));
    await assertFails(getDoc(doc(as.society(), 'admins', ADMIN)));
  });

  test('admin can send admin notifications and read users', async () => {
    await assertSucceeds(addDoc(collection(as.admin(), 'admin_notifications'), { title: 'x' }));
    await assertSucceeds(getDoc(doc(as.admin(), 'users', STUDENT)));
  });
});

describe('student event suggestions', () => {
  const suggestion = (by, createdBy = by) => ({
    title: 'Hackathon',
    description: 'Come along',
    category: 'Tech',
    location: 'Hall',
    imageUrl: null,
    phoneNumber: '+923001234567',
    status: 'pending',
    submittedBy: by,
    createdBy,
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  });

  test('signed-in student can suggest a pending event', async () => {
    await assertSucceeds(addDoc(collection(as.student(), 'events'), suggestion(STUDENT)));
  });
  test('signed-out visitor can suggest a pending event', async () => {
    await assertSucceeds(addDoc(collection(as.anon(), 'events'), suggestion('anonymous', 'unknown')));
  });
  test('nobody but an admin can publish an approved event', async () => {
    await assertFails(addDoc(collection(as.student(), 'events'), { ...suggestion(STUDENT), status: 'approved' }));
  });
  test('cannot suggest in someone else\'s name', async () => {
    await assertFails(addDoc(collection(as.student(), 'events'), suggestion(OTHER_STUDENT)));
  });
  test('student cannot approve or delete an event', async () => {
    await assertFails(updateDoc(doc(as.student(), 'events', 'e1'), { status: 'approved' }));
    await assertFails(deleteDoc(doc(as.student(), 'events', 'e1')));
  });
});

describe('Venture Hub ideas', () => {
  test('society can read ideas and set a meeting', async () => {
    const db = as.society();
    await assertSucceeds(getDocs(collection(db, 'esociety_ideas')));
    await assertSucceeds(
      updateDoc(doc(db, 'esociety_ideas', 'idea1'), {
        meetingAt: new Date(),
        meetingPlace: 'Room 1',
        requestedAt: null,
        requestNote: '',
        deactivated: false,
      }),
    );
  });
  test('society cannot rewrite the student\'s idea', async () => {
    await assertFails(updateDoc(doc(as.society(), 'esociety_ideas', 'idea1'), { title: 'Mine now' }));
    await assertFails(updateDoc(doc(as.society(), 'esociety_ideas', 'idea1'), { studentUid: SOCIETY }));
  });
  test('society cannot delete an idea; admin can', async () => {
    await assertFails(deleteDoc(doc(as.society(), 'esociety_ideas', 'idea1')));
    await assertSucceeds(deleteDoc(doc(as.admin(), 'esociety_ideas', 'idea1')));
  });
  test('inactive society account has no access', async () => {
    await assertFails(getDoc(doc(as.inactiveSociety(), 'esociety_ideas', 'idea1')));
    await assertFails(updateDoc(doc(as.inactiveSociety(), 'esociety_ideas', 'idea1'), { deactivated: true }));
  });
  test('student reads own idea, not someone else\'s', async () => {
    await assertSucceeds(getDoc(doc(as.student(), 'esociety_ideas', 'idea1')));
    await assertFails(getDoc(doc(as.otherStudent(), 'esociety_ideas', 'idea1')));
  });
  test('student creates own idea, not for someone else', async () => {
    const idea = (uid) => ({
      studentUid: uid,
      title: 'New idea',
      meetingAt: null,
      requestedAt: null,
      deactivated: false,
    });
    await assertSucceeds(addDoc(collection(as.student(), 'esociety_ideas'), idea(STUDENT)));
    await assertFails(addDoc(collection(as.student(), 'esociety_ideas'), idea(OTHER_STUDENT)));
  });
  test('student can only ask for another time', async () => {
    const db = as.student();
    await assertSucceeds(
      updateDoc(doc(db, 'esociety_ideas', 'idea1'), { requestedAt: new Date(), requestNote: 'Friday?' }),
    );
    await assertFails(updateDoc(doc(db, 'esociety_ideas', 'idea1'), { meetingAt: new Date() }));
  });
});

describe('role docs', () => {
  test('nobody can make themselves an admin or society account', async () => {
    await assertFails(setDoc(doc(as.student(), 'admins', STUDENT), { isAdmin: true }));
    await assertFails(setDoc(doc(as.society(), 'admins', SOCIETY), { isAdmin: true }));
    await assertFails(setDoc(doc(as.student(), 'esociety_members', STUDENT), { name: 'me' }));
  });
});
