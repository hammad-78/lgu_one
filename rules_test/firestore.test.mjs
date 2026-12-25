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
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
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

describe('timetable reminders', () => {
  const lesson = (uid, extra = {}) => ({
    userId: uid,
    subject: 'Data Structures',
    room: 'Room 204',
    teacher: '',
    weekday: 1,
    startMinutes: 510,
    endMinutes: 590,
    offsets: [5, 15],
    enabled: true,
    remindAt: [505, 495],
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
    ...extra,
  });
  const mine = (db) => doc(db, 'timetable_reminders', 'mine');
  const change = (extra) => ({ updatedAt: serverTimestamp(), ...extra });

  beforeEach(async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(mine(ctx.firestore()), lesson(STUDENT));
    });
  });

  test('student adds, lists, changes and deletes their own class', async () => {
    const db = as.student();
    await assertSucceeds(addDoc(collection(db, 'timetable_reminders'), lesson(STUDENT)));
    await assertSucceeds(
      getDocs(query(collection(db, 'timetable_reminders'), where('userId', '==', STUDENT))),
    );
    await assertSucceeds(updateDoc(mine(db), change({ enabled: false, remindAt: [] })));
    await assertSucceeds(updateDoc(mine(db), change({ endMinutes: null, subject: 'DSA' })));
    await assertSucceeds(deleteDoc(mine(db)));
  });
  test('limits are allowed: no subject or end time, 5 reminders, 24 hours, end of the week', async () => {
    await assertSucceeds(
      addDoc(
        collection(as.student(), 'timetable_reminders'),
        lesson(STUDENT, {
          subject: '',
          weekday: 7,
          startMinutes: 1439,
          endMinutes: null,
          offsets: [0, 5, 10, 60, 1440],
          remindAt: [10079, 10074, 10069, 10019, 8639],
        }),
      ),
    );
  });
  test('a class can ring as an alarm, and those can be listed', async () => {
    const db = as.student();
    const classes = collection(db, 'timetable_reminders');
    await assertSucceeds(addDoc(classes, lesson(STUDENT, { alarm: true, remindAt: [] })));
    await assertSucceeds(addDoc(classes, lesson(STUDENT, { alarm: false })));
    await assertSucceeds(updateDoc(mine(db), change({ alarm: true, remindAt: [] })));
    await assertSucceeds(
      getDocs(query(classes, where('userId', '==', STUDENT), where('alarm', '==', true))),
    );
  });
  test('nobody else can read, change, take over or delete it', async () => {
    const db = as.otherStudent();
    await assertFails(getDoc(mine(db)));
    await assertFails(getDocs(collection(db, 'timetable_reminders')));
    await assertFails(updateDoc(mine(db), change({ subject: 'Hacked' })));
    await assertFails(updateDoc(mine(db), change({ userId: OTHER_STUDENT })));
    await assertFails(setDoc(mine(db), lesson(OTHER_STUDENT)));
    await assertFails(deleteDoc(mine(db)));
    await assertFails(getDoc(mine(as.anon())));
    await assertFails(getDoc(mine(as.admin())));
  });
  test('cannot create for, or hand over to, someone else', async () => {
    await assertFails(addDoc(collection(as.student(), 'timetable_reminders'), lesson(OTHER_STUDENT)));
    await assertFails(updateDoc(mine(as.student()), change({ userId: OTHER_STUDENT })));
  });
  test('only a verified LGU student can create or update', async () => {
    const outsider = env.authenticatedContext(STUDENT, { email: 'x@gmail.com', email_verified: true }).firestore();
    const unverified = env.authenticatedContext(STUDENT, { email: 's1@lgu.edu.pk', email_verified: false }).firestore();
    for (const db of [outsider, unverified, as.anon()]) {
      await assertFails(addDoc(collection(db, 'timetable_reminders'), lesson(STUDENT)));
      await assertFails(updateDoc(mine(db), change({ subject: 'No' })));
    }
  });

  const invalid = {
    'an extra field': { admin: true },
    'a long subject': { subject: 'x'.repeat(81) },
    'a long room': { room: 'x'.repeat(41) },
    'a long teacher': { teacher: 'x'.repeat(81) },
    'a room that is not text': { room: 204 },
    'weekday 0': { weekday: 0 },
    'weekday 8': { weekday: 8 },
    'a fractional weekday': { weekday: 1.5 },
    'a negative start': { startMinutes: -1 },
    'a start past midnight': { startMinutes: 1440, endMinutes: null },
    'an end before the start': { endMinutes: 500 },
    'enabled that is not a bool': { enabled: 'yes' },
    '6 reminders': { offsets: [0, 1, 2, 3, 4, 5], remindAt: [510, 509, 508, 507, 506, 505] },
    'an offset over 24 hours': { offsets: [1441], remindAt: [9149] },
    'a negative offset': { offsets: [-5], remindAt: [515] },
    'an offset that is not a number': { offsets: ['5'], remindAt: [505] },
    'remindAt past the week': { offsets: [5], remindAt: [10080] },
    'more remindAt values than offsets': { offsets: [5], remindAt: [505, 506] },
    'remindAt while off': { enabled: false },
    'alarm that is not a bool': { alarm: 'yes' },
    'remindAt for an alarm': { alarm: true },
    'a made-up updatedAt': { updatedAt: new Date(0) },
  };
  for (const [what, extra] of Object.entries(invalid)) {
    test(`rejects ${what}`, async () => {
      await assertFails(addDoc(collection(as.student(), 'timetable_reminders'), lesson(STUDENT, extra)));
      await assertFails(updateDoc(mine(as.student()), change(extra)));
    });
  }
  test('rejects a missing field and a changed createdAt', async () => {
    const { room, ...noRoom } = lesson(STUDENT);
    await assertFails(addDoc(collection(as.student(), 'timetable_reminders'), noRoom));
    await assertFails(updateDoc(mine(as.student()), change({ createdAt: serverTimestamp() })));
  });
  test('the sender\'s bookkeeping is server-only', async () => {
    for (const db of [as.student(), as.admin()]) {
      await assertFails(getDoc(doc(db, 'function_state', 'timetable_reminders')));
      await assertFails(setDoc(doc(db, 'function_state', 'timetable_reminders'), { lastMinute: 0 }));
    }
  });
});

describe('device tokens', () => {
  const merge = { merge: true };
  const token = (db, id = 'phone') => doc(db, 'device_tokens', id);
  // What NotificationService writes at launch and on a token refresh.
  const launch = (uid) => ({
    token: 'phone',
    platform: 'android',
    createdAt: serverTimestamp(),
    ...(uid ? { userId: uid } : {}),
  });
  const seed = (userId) =>
    env.withSecurityRulesDisabled((ctx) =>
      setDoc(token(ctx.firestore()), { token: 'phone', platform: 'android', userId }),
    );

  test('signed-out device registers, and refreshes before the session is back', async () => {
    await assertSucceeds(setDoc(token(as.anon(), 'new'), launch(), merge));
    await seed(STUDENT);
    await assertSucceeds(setDoc(token(as.anon()), launch(), merge));
  });
  test('device links to the signed-in account, also after someone else used it', async () => {
    await assertSucceeds(setDoc(token(as.student(), 'new'), launch(STUDENT), merge));
    await seed(OTHER_STUDENT);
    await assertSucceeds(setDoc(token(as.student()), launch(STUDENT), merge));
  });
  test('sign-out unlinks it', async () => {
    await seed(STUDENT);
    await assertSucceeds(
      setDoc(token(as.student()), { token: 'phone', platform: 'android', userId: null }, merge),
    );
  });
  test('portal links and unlinks admin and society phones', async () => {
    for (const [db, uid] of [[as.admin(), ADMIN], [as.society(), SOCIETY]]) {
      await assertSucceeds(setDoc(token(db, uid), { ...launch(uid), app: 'portal' }, merge));
      await assertSucceeds(setDoc(token(db, uid), { userId: null }, merge));
    }
  });
  test('cannot link a device to someone else', async () => {
    for (const db of [as.student(), as.anon()]) {
      await assertFails(setDoc(token(db, 'new'), launch(OTHER_STUDENT), merge));
    }
    await seed(STUDENT);
    await assertFails(setDoc(token(as.student()), launch(OTHER_STUDENT), merge));
    await assertFails(setDoc(token(as.anon()), launch(OTHER_STUDENT), merge));
  });
  test('cannot read or delete tokens', async () => {
    await seed(STUDENT);
    await assertFails(getDoc(token(as.student())));
    await assertFails(deleteDoc(token(as.student())));
  });
});
