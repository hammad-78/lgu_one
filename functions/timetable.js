/**
 * Timetable reminders: works out which classes (timetable_reminders) are due
 * and sends them. No Firebase imports, so it can be tested on its own.
 */

const DAY = 1440;
const WEEK = 7 * DAY;
/** Pakistan is UTC+5 all year. */
const PAKISTAN_OFFSET = 5 * 60;
/** Missed minutes to make up for after a late or skipped run. */
const MAX_CATCH_UP = 5;
const BATCH_SIZE = 25;

/** Minutes since 1970 (UTC) for a time in milliseconds. */
function epochMinute(ms) {
    return Math.floor(ms / 60000);
}

/** Minute of the week in Pakistan (0 is Monday 00:00) at an epoch minute. */
function weekMinute(minute) {
    // 1 January 1970 was a Thursday, three days after Monday.
    return (minute + PAKISTAN_OFFSET + 3 * DAY) % WEEK;
}

/** The same sum as computeRemindAt in lib/timetable/timetable_class.dart. */
function reminderWeekMinute(weekday, startMinutes, offset) {
    return ((weekday - 1) * DAY + startMinutes - offset + WEEK) % WEEK;
}

/**
 * Epoch minutes to handle now, oldest first: every minute after [last], but
 * at most MAX_CATCH_UP missed ones. Empty when [now] was already handled.
 */
function minutesToProcess(last, now) {
    const first = Number.isInteger(last) ? Math.max(last + 1, now - MAX_CATCH_UP) : now;
    const minutes = [];
    for (let minute = first; minute <= now; minute++) minutes.push(minute);
    return minutes;
}

function isInt(value, min, max) {
    return Number.isInteger(value) && value >= min && value <= max;
}

/**
 * Minutes from [now] until the class starts, for the reminder of [data] that
 * falls in [minutes]; null when none does. Worked out from the class itself,
 * so a remindAt that doesn't match its other fields sends nothing.
 *
 * When a late run covers two reminders of one class, only the last counts:
 * both would say the same thing at the same moment.
 */
function dueIn(data, minutes, now) {
    if (data.enabled !== true
        || !isInt(data.weekday, 1, 7)
        || !isInt(data.startMinutes, 0, DAY - 1)
        || !Array.isArray(data.offsets)
        || !Array.isArray(data.remindAt)) {
        return null;
    }
    let due = null;
    for (const offset of data.offsets.slice(0, 5)) {
        if (!isInt(offset, 0, DAY)) continue;
        const at = reminderWeekMinute(data.weekday, data.startMinutes, offset);
        if (!data.remindAt.includes(at)) continue;
        const minute = minutes.find(m => weekMinute(m) === at);
        if (minute === undefined) continue;
        const left = Math.max(0, offset - (now - minute));
        if (due === null || left < due) due = left;
    }
    return due;
}

/** "8:30 am" for 510. */
function formatTime(minutes) {
    const hour = Math.floor(minutes / 60);
    return `${hour % 12 || 12}:${String(minutes % 60).padStart(2, '0')} ${hour < 12 ? 'am' : 'pm'}`;
}

/** "5 min", "1 hour", "1 hr 30 min". */
function formatWait(minutes) {
    const hours = Math.floor(minutes / 60);
    const rest = minutes % 60;
    if (hours === 0) return `${rest} min`;
    if (rest === 0) return hours === 1 ? '1 hour' : `${hours} hours`;
    return `${hours} hr ${rest} min`;
}

function reminderMessage(data, minutesLeft) {
    const subject = String(data.subject || '').trim().slice(0, 80) || 'Your class';
    const room = String(data.room || '').trim().slice(0, 40);
    return {
        title: minutesLeft === 0
            ? `${subject} is starting now`
            : `${subject} in ${formatWait(minutesLeft)}`,
        body: [formatTime(data.startMinutes), room].filter(Boolean).join(', '),
    };
}

/**
 * Android delivery: at once, and dropped if the phone can't be reached before
 * the class starts (or within 5 minutes, when that is sooner).
 */
function androidOptions(minutesLeft) {
    return { priority: 'high', ttl: Math.max(minutesLeft, 5) * 60 * 1000 };
}

/**
 * Handles one run.
 * - claimMinutes(now): marks the minutes up to now as handled and returns the
 *   ones this run should do. Marked before sending, so a crash or a second
 *   run can't send a reminder twice.
 * - findClasses(weekMinutes): [{ id, data }] with a remindAt among them.
 * - send(userId, title, body, android)
 */
async function runTimetableReminders({ nowMs, claimMinutes, findClasses, send }) {
    const now = epochMinute(nowMs);
    const minutes = await claimMinutes(now);
    if (minutes.length === 0) return { sent: 0, failed: 0 };

    const due = [];
    for (const { id, data } of await findClasses(minutes.map(weekMinute))) {
        const left = dueIn(data, minutes, now);
        if (left !== null && typeof data.userId === 'string' && data.userId) {
            due.push({ id, data, left });
        }
    }

    let failed = 0;
    for (let index = 0; index < due.length; index += BATCH_SIZE) {
        const results = await Promise.allSettled(
            due.slice(index, index + BATCH_SIZE).map(async ({ data, left }) => {
                const { title, body } = reminderMessage(data, left);
                await send(data.userId, title, body, androidOptions(left));
            }),
        );
        results.forEach((result, i) => {
            if (result.status === 'fulfilled') return;
            failed++;
            console.error(`Class reminder ${due[index + i].id} failed:`, result.reason);
        });
    }
    return { sent: due.length - failed, failed };
}

module.exports = {
    androidOptions,
    dueIn,
    epochMinute,
    minutesToProcess,
    reminderMessage,
    reminderWeekMinute,
    runTimetableReminders,
    weekMinute,
};
