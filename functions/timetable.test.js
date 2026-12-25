// Run from this folder: npm test
const assert = require('node:assert/strict');
const { describe, test } = require('node:test');
const {
    androidOptions,
    dueIn,
    epochMinute,
    minutesToProcess,
    reminderMessage,
    reminderWeekMinute,
    runTimetableReminders,
    weekMinute,
} = require('./timetable');

/** Epoch minute of a Pakistan time such as '2026-12-28T08:25'. */
const at = (local) => epochMinute(Date.parse(`${local}:00+05:00`));

const lesson = (extra = {}) => {
    const data = {
        userId: 'student1',
        subject: 'Data Structures',
        room: 'Room 204',
        weekday: 1,
        startMinutes: 510,
        offsets: [5],
        enabled: true,
        ...extra,
    };
    return {
        remindAt: data.enabled
            ? data.offsets.map(o => reminderWeekMinute(data.weekday, data.startMinutes, o))
            : [],
        ...data,
    };
};

describe('week minutes', () => {
    test('follow Pakistan time, Monday first', () => {
        assert.equal(weekMinute(at('2026-12-28T00:00')), 0); // a Monday
        assert.equal(weekMinute(at('2026-12-27T23:59')), 10079);
        assert.equal(weekMinute(at('2026-12-28T08:25')), 505);
        assert.equal(weekMinute(at('2027-01-01T03:00')), 4 * 1440 + 180); // Thursday in UTC
    });
    test('wrap from Monday into Sunday', () => {
        assert.equal(reminderWeekMinute(1, 3, 5), 10078);
        assert.equal(reminderWeekMinute(1, 0, 1440), 6 * 1440);
        assert.equal(reminderWeekMinute(7, 1439, 0), 10079);
    });
});

describe('minutesToProcess', () => {
    test('first run handles only the current minute', () => {
        assert.deepEqual(minutesToProcess(undefined, 100), [100]);
    });
    test('never repeats a minute, even if the clock steps back', () => {
        assert.deepEqual(minutesToProcess(100, 100), []);
        assert.deepEqual(minutesToProcess(101, 100), []);
    });
    test('catches up at most 5 missed minutes', () => {
        assert.deepEqual(minutesToProcess(99, 100), [100]);
        assert.deepEqual(minutesToProcess(97, 100), [98, 99, 100]);
        assert.deepEqual(minutesToProcess(10, 100), [95, 96, 97, 98, 99, 100]);
    });
});

describe('dueIn', () => {
    const now = at('2026-12-28T08:25');

    test('matches the reminder of this minute only', () => {
        assert.equal(dueIn(lesson(), [now], now), 5);
        assert.equal(dueIn(lesson(), [now + 1], now + 1), null);
        assert.equal(dueIn(lesson({ weekday: 2 }), [now], now), null);
    });
    test('Monday 00:03 fires on Sunday 23:58', () => {
        const sunday = at('2026-12-27T23:58');
        assert.equal(dueIn(lesson({ startMinutes: 3 }), [sunday], sunday), 5);
    });
    test('says the real time left when it is late', () => {
        assert.equal(dueIn(lesson(), [now, now + 1, now + 2], now + 2), 3);
        assert.equal(dueIn(lesson({ offsets: [0] }), [now + 5, now + 6], now + 6), 0);
    });
    test('two reminders of one class in a late run count once', () => {
        const data = lesson({ offsets: [5, 7] });
        assert.equal(dueIn(data, [now - 2, now - 1, now], now), 5);
    });
    test('skips classes that are off or inconsistent', () => {
        assert.equal(dueIn(lesson({ enabled: false }), [now], now), null);
        assert.equal(dueIn({ ...lesson(), enabled: false }, [now], now), null);
        assert.equal(dueIn({ ...lesson(), startMinutes: 600 }, [now], now), null);
        assert.equal(dueIn({ ...lesson(), offsets: [10] }, [now], now), null);
        assert.equal(dueIn({ ...lesson(), remindAt: [1] }, [now], now), null);
        assert.equal(dueIn({ ...lesson(), offsets: 'x' }, [now], now), null);
        assert.equal(dueIn({ remindAt: [505] }, [now], now), null);
    });
});

test('messages', () => {
    assert.deepEqual(reminderMessage(lesson(), 5), {
        title: 'Data Structures in 5 min',
        body: '8:30 am, Room 204',
    });
    assert.deepEqual(reminderMessage(lesson({ room: '', startMinutes: 720 }), 0), {
        title: 'Data Structures is starting now',
        body: '12:00 pm',
    });
    assert.equal(reminderMessage(lesson({ subject: '' }), 5).title, 'Your class in 5 min');
    assert.equal(reminderMessage(lesson(), 60).title, 'Data Structures in 1 hour');
    assert.equal(reminderMessage(lesson(), 90).title, 'Data Structures in 1 hr 30 min');
    assert.equal(reminderMessage(lesson({ startMinutes: 5 }), 5).body, '12:05 am, Room 204');
});

test('pushes are urgent and expire when class starts', () => {
    assert.deepEqual(androidOptions(30), { priority: 'high', ttl: 30 * 60000 });
    assert.deepEqual(androidOptions(0), { priority: 'high', ttl: 5 * 60000 });
});

describe('runTimetableReminders', () => {
    /** The cursor and the array-contains-any query, in memory. */
    const setup = (classes, failFor = []) => {
        let last;
        const sent = [];
        const run = (now) => runTimetableReminders({
            nowMs: now * 60000 + 1500,
            claimMinutes: async (minute) => {
                const minutes = minutesToProcess(last, minute);
                if (minutes.length > 0) last = minute;
                return minutes;
            },
            findClasses: async (weekMinutes) => classes
                .filter(({ data }) => data.remindAt.some(m => weekMinutes.includes(m))),
            send: async (userId, title) => {
                if (failFor.includes(userId)) throw new Error('FCM is down');
                sent.push(`${userId}: ${title}`);
            },
        });
        return { run, sent };
    };
    const monday = at('2026-12-28T08:00');

    test('each reminder goes out once, with repeated and skipped runs', async () => {
        const { run, sent } = setup([{ id: 'a', data: lesson({ offsets: [0, 5, 15] }) }]);
        for (let minute = 0; minute <= 40; minute++) {
            if (minute === 25 || minute === 26) continue; // two missed runs
            await run(monday + minute);
            await run(monday + minute);
        }
        assert.deepEqual(sent, [
            'student1: Data Structures in 15 min',
            'student1: Data Structures in 3 min',
            'student1: Data Structures is starting now',
        ]);
    });
    test('one failure does not stop the rest', async (t) => {
        t.mock.method(console, 'error', () => {});
        const classes = Array.from({ length: 60 }, (_, i) => ({
            id: `c${i}`,
            data: lesson({ userId: `u${i}` }),
        }));
        const { run, sent } = setup(classes, ['u0', 'u30']);
        assert.deepEqual(await run(monday + 25), { sent: 58, failed: 2 });
        assert.equal(sent.length, 58);
    });
});
