const { onDocumentCreated, onDocumentUpdated } = require("firebase-functions/v2/firestore");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const admin = require("firebase-admin");
const { getFirestore, FieldValue, Timestamp } = require("firebase-admin/firestore");
const { getMessaging } = require("firebase-admin/messaging");
const { getAuth } = require("firebase-admin/auth");
const { getStorage } = require("firebase-admin/storage");
const { defineSecret } = require("firebase-functions/params");
const { judgePost, decide, MODEL: MODERATION_MODEL } = require("./moderation");

/** LGU Portal's App Check debug token for Firebase AI in lgu-one-ai (see moderation.js). */
const AI_APPCHECK_DEBUG_TOKEN = defineSecret("AI_APPCHECK_DEBUG_TOKEN");

if (!admin.apps || !admin.apps.length) {
    admin.initializeApp();
}

const db = getFirestore();
const messaging = getMessaging();

/**
 * Helper to save notification to global collection
 */
async function saveNotification(title, body, type, relatedId) {
    try {
        await db.collection('notifications').add({
            title: title,
            body: body,
            type: type,
            relatedId: relatedId,
            timestamp: FieldValue.serverTimestamp(),
        });
        
        // Keep only latest 20 notifications to save space
        const snapshot = await db.collection('notifications')
            .orderBy('timestamp', 'desc')
            .offset(20)
            .get();
        
        const batch = db.batch();
        snapshot.docs.forEach(doc => batch.delete(doc.ref));
        await batch.commit();
    } catch (error) {
        console.error('Error saving notification to Firestore:', error);
    }
}

/**
 * Device tokens of the student app. Phones running LGU Portal register with
 * app: 'portal' and get admin alerts only, not student broadcasts.
 */
function studentTokens(snapshot) {
    return snapshot.docs
        .filter(doc => doc.data().app !== 'portal')
        .map(doc => doc.data().token)
        .filter(token => typeof token === 'string' && token.length > 0);
}

function chunk(items, size) {
    const chunks = [];
    for (let index = 0; index < items.length; index += size) {
        chunks.push(items.slice(index, index + size));
    }
    return chunks;
}

const DEAD_TOKEN_CODES = new Set([
    'messaging/registration-token-not-registered',
    'messaging/invalid-registration-token',
]);

/**
 * Sends [message] (everything but `tokens`) to [tokens] in batches of 500.
 * Tokens FCM reports as uninstalled or invalid are deleted from
 * device_tokens (the token is the document id), so later sends skip them.
 * Returns how many devices accepted it and how many failed.
 */
async function sendMulticast(tokens, message) {
    const unique = [...new Set(tokens)];
    const dead = [];
    let sent = 0;
    let failed = 0;
    for (const batchTokens of chunk(unique, 500)) {
        const response = await messaging.sendEachForMulticast({ ...message, tokens: batchTokens });
        sent += response.successCount;
        failed += response.failureCount;
        response.responses.forEach((result, index) => {
            if (!result.success && result.error && DEAD_TOKEN_CODES.has(result.error.code)) {
                dead.push(batchTokens[index]);
            }
        });
    }
    for (const group of chunk(dead, 500)) {
        const batch = db.batch();
        group.forEach(token => batch.delete(db.collection('device_tokens').doc(token)));
        await batch.commit();
    }
    if (dead.length > 0) console.log(`Removed ${dead.length} dead device token(s).`);
    return { sent, failed };
}

async function sendLostFoundBroadcast(itemId, data) {
    const title = data.title || 'New Item';
    const type = data.type || 'lost';
    
    const notificationTitle = type === 'lost' ? 'New Lost Item Approved' : 'New Found Item Approved';
    const notificationBody = `"${title}" is listed in Lost & Found.`;

    await saveNotification(notificationTitle, notificationBody, 'lost_found', itemId);

    const payloadData = {
        type: 'lost_found',
        id: String(itemId),
        click_action: 'FLUTTER_NOTIFICATION_CLICK',
    };

    try {
        const tokensSnapshot = await db.collection('device_tokens').get();
        const allTokens = studentTokens(tokensSnapshot);

        if (allTokens.length > 0) {
            await sendMulticast(allTokens, {
                notification: {
                    title: notificationTitle,
                    body: notificationBody,
                },
                data: payloadData,
                android: {
                    notification: { channelId: 'high_importance_channel' },
                },
            });
        }
    } catch (error) {
        console.error('Error fetching tokens for broadcast:', error);
    }
}

async function sendCollaborationBroadcast(collabId, collabInfo) {
    const title = collabInfo.title || 'New Collaboration';
    const category = collabInfo.category || 'Project';
    
    const notificationTitle = 'New Collaboration Approved';
    const notificationBody = `"${title}" (${category}) has been approved and is open for collaboration!`;

    await saveNotification(notificationTitle, notificationBody, 'collaboration', collabId);

    const payloadData = {
        type: 'collaboration',
        id: String(collabId),
        click_action: 'FLUTTER_NOTIFICATION_CLICK',
    };

    try {
        const tokensSnapshot = await db.collection('device_tokens').get();
        const allTokens = studentTokens(tokensSnapshot);

        if (allTokens.length > 0) {
            await sendMulticast(allTokens, {
                notification: {
                    title: notificationTitle,
                    body: notificationBody,
                },
                data: payloadData,
                android: {
                    notification: { channelId: 'high_importance_channel' },
                },
            });
        }
    } catch (error) {
        console.error('Error broadcasting collaboration:', error);
    }
}

/**
 * Triggered when a Lost & Found listing is updated (e.g. approved by admin).
 */
exports.onLostFoundListingUpdated = onDocumentUpdated(
    { document: 'lost_found_items/{itemId}', secrets: [AI_APPCHECK_DEBUG_TOKEN] },
    async (event) => {
        const beforeData = event.data.before ? event.data.before.data() : null;
        const afterData = event.data.after ? event.data.after.data() : null;
        if (!afterData) return null;

        const beforeStatus = beforeData ? (beforeData.status || '').toLowerCase() : '';
        const afterStatus = (afterData.status || '').toLowerCase();

        // Remember when the status last changed: the nightly cleanup removes
        // posts that have been resolved or rejected for a while. Writing it
        // re-runs this trigger, but with the status unchanged it does nothing.
        if (beforeStatus !== afterStatus) {
            await event.data.after.ref.update({ statusChangedAt: FieldValue.serverTimestamp() });
        }

        // Approved by an admin: tell everyone. A post the owner puts back up
        // after marking it returned ('resolved') isn't news.
        const approved = (beforeStatus === 'pending' || beforeStatus === 'rejected')
            && afterStatus === 'active';
        // A post hidden after an edit and then approved was announced before.
        if (approved && !(await takeHeldAfterEdit('lost_found', event.params.itemId))) {
            await sendLostFoundBroadcast(event.params.itemId, afterData);
        }

        // The owner edited their post: check it again.
        if (beforeData && beforeStatus === afterStatus
            && lostFoundContentChanged(beforeData, afterData)) {
            await recheckEditedLostFound(event.data.after.ref, event.params.itemId, afterData);
        }

        // Tell the poster when their post is approved or rejected.
        const owner = afterData.ownerUid;
        if (owner && beforeStatus !== afterStatus) {
            const title = String(afterData.title || 'your item').slice(0, 80);
            if (approved) {
                await sendToUsers(
                    [owner],
                    'Your Lost & Found post is live',
                    `"${title}" was approved and is now on the board.`,
                    'lost_found_mine',
                );
            } else if (afterStatus === 'rejected') {
                await sendToUsers(
                    [owner],
                    'Your Lost & Found post was not approved',
                    `"${title}" was not approved for the board. You can edit it to send it again, or delete it, in My posts.`,
                    'lost_found_mine',
                );
            }
        }
        return null;
    }
);

/**
 * Sends an administrator-authored broadcast. The client creates only a
 * request document; FCM delivery and public notification history stay server-side.
 */
exports.onAdminNotificationCreated = onDocumentCreated(
    'admin_notifications/{notificationId}',
    async (event) => {
        const data = event.data ? event.data.data() : null;
        if (!data) return null;

        const title = String(data.title || '').trim().slice(0, 100);
        const body = String(data.body || '').trim().slice(0, 1000);
        if (!title || !body) {
            console.error(
                `Admin notification ${event.params.notificationId} is missing a title or body.`,
            );
            return null;
        }

        await saveNotification(title, body, 'announcement', event.params.notificationId);

        const tokensSnapshot = await db.collection('device_tokens').get();
        const tokens = [...new Set(studentTokens(tokensSnapshot))];

        if (tokens.length === 0) {
            console.log(
                `Admin notification ${event.params.notificationId} had no registered devices.`,
            );
            return null;
        }

        const { sent, failed } = await sendMulticast(tokens, {
            notification: { title, body },
                data: {
                    type: 'announcement',
                    id: String(event.params.notificationId),
                    click_action: 'FLUTTER_NOTIFICATION_CLICK',
                },
                android: {
                    notification: { channelId: 'high_importance_channel' },
                },
        });
        if (failed > 0) {
            console.warn(`Admin notification failed for ${failed} device(s).`);
        }
        console.log(`Admin notification sent to ${sent} device(s).`);
        return null;
    },
);

/**
 * Triggered when a Collaboration is updated (e.g. approved by admin).
 */
exports.onCollaborationUpdated = onDocumentUpdated(
    { document: 'collaborations/{collabId}', secrets: [AI_APPCHECK_DEBUG_TOKEN] },
    async (event) => {
        const beforeData = event.data.before ? event.data.before.data() : null;
        const afterData = event.data.after ? event.data.after.data() : null;
        if (!afterData || !afterData.info) return null;

        const beforeStatus = beforeData && beforeData.info ? (beforeData.info.status || '').toLowerCase() : '';
        const afterStatus = (afterData.info.status || '').toLowerCase();

        // An admin took the post off the board, or put it back: tell the owner.
        const wasOff = !!(beforeData && beforeData.info && beforeData.info.adminDeactivated === true);
        const isOff = afterData.info.adminDeactivated === true;
        if (wasOff !== isOff && afterData.info.ownerUid) {
            const title = `"${afterData.info.title || 'Your post'}"`;
            await sendToUsers(
                [afterData.info.ownerUid],
                isOff ? 'Your post was deactivated' : 'Your post is live again',
                isOff
                    ? `An admin took ${title} off the student board. Other students can no longer see it.`
                    : `${title} is back on the student board.`,
                'esociety_idea',
            );
        }

        // The owner asked to put a closed post back on the board.
        if (beforeStatus === 'closed' && afterStatus === 'pending') {
            await moderatePendingVenture(
                event.data.after.ref, event.params.collabId, afterData.info,
                'Ventures post wants back on the board',
            );
        }

        // If status changed to open (approved). Not while deactivated, and
        // not again for a post that was hidden after an edit.
        if (beforeStatus !== 'open' && afterStatus === 'open' && !isOff
            && !(await takeHeldAfterEdit('ventures', event.params.collabId))) {
            await sendCollaborationBroadcast(event.params.collabId, afterData.info);
        }

        // Tell the owner when their post is rejected.
        if (beforeStatus !== 'rejected' && afterStatus === 'rejected' && afterData.info.ownerUid) {
            await sendToUsers(
                [afterData.info.ownerUid],
                'Your Ventures post was not approved',
                `"${String(afterData.info.title || 'Your post').slice(0, 80)}" was not approved for the board.`,
                'esociety_idea',
            );
        }

        // The owner edited their post: check it again.
        if (beforeData && beforeData.info && beforeStatus === afterStatus
            && ventureContentChanged(beforeData.info, afterData.info)) {
            await recheckEditedVenture(event.data.after.ref, event.params.collabId, afterData.info);
        }
        return null;
    }
);

/**
 * "Tue, 25 Nov, 3:00 pm" in Pakistan time.
 */
function meetingTime(timestamp) {
    if (!timestamp || typeof timestamp.toDate !== 'function') return '';
    return timestamp.toDate().toLocaleString('en-GB', {
        timeZone: 'Asia/Karachi',
        weekday: 'short',
        day: 'numeric',
        month: 'short',
        hour: 'numeric',
        minute: '2-digit',
        hour12: true,
    });
}

function sameTime(a, b) {
    const ms = (t) => (t && typeof t.toMillis === 'function' ? t.toMillis() : null);
    return ms(a) === ms(b);
}

/**
 * Sends a personal push to every device signed in as one of [uids]. Not
 * saved to the public notifications collection. Dead tokens are removed.
 */
async function sendToUsers(uids, title, body, type, id) {
    const ids = [...new Set(uids.filter(Boolean))];
    if (ids.length === 0) return;

    const tokens = [];
    for (const group of chunk(ids, 30)) {
        const snap = await db.collection('device_tokens').where('userId', 'in', group).get();
        snap.docs.forEach(doc => {
            const token = doc.data().token;
            if (typeof token === 'string' && token.length > 0) tokens.push(token);
        });
    }
    const unique = [...new Set(tokens)];
    if (unique.length === 0) return;

    const stale = [];
    for (const batchTokens of chunk(unique, 500)) {
        const response = await messaging.sendEachForMulticast({
            tokens: batchTokens,
            notification: { title, body: body.length > 200 ? `${body.slice(0, 199)}…` : body },
            data: {
                type,
                ...(id ? { id: String(id) } : {}),
                click_action: 'FLUTTER_NOTIFICATION_CLICK',
            },
            android: { notification: { channelId: 'high_importance_channel' } },
        });
        response.responses.forEach((result, index) => {
            const code = result.error && result.error.code;
            if (code === 'messaging/registration-token-not-registered'
                || code === 'messaging/invalid-registration-token') {
                stale.push(batchTokens[index]);
            }
        });
    }
    if (stale.length > 0) {
        const batch = db.batch();
        stale.forEach(token => batch.delete(db.collection('device_tokens').doc(token)));
        await batch.commit();
    }
}

async function adminUids() {
    const snap = await db.collection('admins').get();
    return snap.docs
        .filter(doc => {
            const d = doc.data();
            return d.isAdmin === true
                || String(d.isAdmin).toLowerCase() === 'true'
                || String(d.role || '').toLowerCase() === 'admin';
        })
        .map(doc => doc.id);
}

/** Sends an alert to every admin's devices (the LGU Portal app). */
async function notifyAdmins(title, body, type, id) {
    await sendToUsers(await adminUids(), title, body, type, id);
}

async function societyMemberUids() {
    const snap = await db.collection('esociety_members').get();
    return snap.docs.filter(doc => doc.data().active !== false).map(doc => doc.id);
}

/**
 * A student sent an idea to the Entrepreneurship Society: tell the society.
 */
exports.onEsocietyIdeaCreated = onDocumentCreated(
    'esociety_ideas/{ideaId}',
    async (event) => {
        const idea = event.data ? event.data.data() : null;
        if (!idea) return null;
        await sendToUsers(
            await societyMemberUids(),
            'New idea for Venture Hub',
            `"${idea.title || 'An idea'}" from ${idea.studentName || 'a student'}`,
            'esociety_portal',
        );
        return null;
    },
);

/**
 * The society sent or moved a meeting time: tell the student. The student
 * asked for another time: tell the society.
 */
exports.onEsocietyIdeaUpdated = onDocumentUpdated(
    'esociety_ideas/{ideaId}',
    async (event) => {
        const before = event.data.before.data() || {};
        const after = event.data.after.data() || {};
        const title = `"${after.title || 'your idea'}"`;

        if (after.meetingAt && !sameTime(before.meetingAt, after.meetingAt)) {
            const place = String(after.meetingPlace || '').trim();
            const when = `${meetingTime(after.meetingAt)}${place ? ` · ${place}` : ''}`;
            // The society approved the time the student asked for.
            const approved = before.requestedAt && !after.requestedAt
                && sameTime(before.requestedAt, after.meetingAt);
            const moved = !!before.meetingAt;
            await sendToUsers(
                [after.studentUid],
                approved
                    ? 'Your meeting time was approved'
                    : moved
                        ? 'Venture Hub changed your meeting time'
                        : 'Meeting time from Venture Hub',
                approved
                    ? `${when} for ${title}. See you there.`
                    : `${when} for ${title}`,
                'esociety_idea',
            );
        }

        if ((before.deactivated === true) !== (after.deactivated === true)) {
            await sendToUsers(
                [after.studentUid],
                after.deactivated === true
                    ? 'Venture Hub deactivated your idea'
                    : 'Venture Hub reactivated your idea',
                after.deactivated === true
                    ? `${title} is no longer in the society's live list.`
                    : `${title} is back in the society's live list.`,
                'esociety_idea',
            );
        }

        if (after.requestedAt && !sameTime(before.requestedAt, after.requestedAt)) {
            await sendToUsers(
                await societyMemberUids(),
                'Student asked for another time',
                `${after.studentName || 'A student'} asked for ${meetingTime(after.requestedAt)} for ${title}`,
                'esociety_portal',
            );
        }
        return null;
    },
);

// Event creation does not send a notification. Event reminders are sent by
// sendDailyEventReminders below.
// exports.onEventCreated = onDocumentCreated(
//     'events/{eventId}',
//     async (event) => {
//         const snapshot = event.data;
//         if (!snapshot) return null;

//         const data = snapshot.data();
//         if (!data) return null;

//         const eventId = event.params.eventId;
//         const title = data.title || 'New Event';
//         const location = data.location || 'Campus';

//         const notificationTitle = 'New Event Added!';
//         const notificationBody = `${title} is happening at ${location}. Don't miss out!`;

//         await saveNotification(notificationTitle, notificationBody, 'event', eventId);

//         const payloadData = {
//             type: 'event',
//             id: String(eventId),
//             click_action: 'FLUTTER_NOTIFICATION_CLICK',
//         };

//         try {
//             const tokensSnapshot = await db.collection('device_tokens').get();
//             const allTokens = tokensSnapshot.docs
//                 .map(doc => doc.data().token)
//                 .filter(token => token);

//             if (allTokens.length > 0) {
//                 const broadcastMessage = {
//                     tokens: allTokens,
//                     notification: {
//                         title: notificationTitle,
//                         body: notificationBody,
//                     },
//                     data: payloadData,
//                 };
//                 await messaging.sendEachForMulticast(broadcastMessage);
//             }
//         } catch (error) {
//             console.error('Error broadcasting new event:', error);
//         }

//         return null;
//     }
// );

/**
 * Scheduled function to check for events happening tomorrow.
 */
exports.sendDailyEventReminders = onSchedule(
    {
        schedule: '0 9 * * *',
        timeZone: 'Asia/Karachi',
    },
    async (event) => {
        const now = new Date();
        const tomorrow = new Date(now);
        tomorrow.setDate(now.getDate() + 1);
        
        const startOfTomorrow = new Date(tomorrow.setHours(0, 0, 0, 0));
        const endOfTomorrow = new Date(tomorrow.setHours(23, 59, 59, 999));

        try {
            const eventsSnapshot = await db.collection('events')
                .where('eventDate', '>=', Timestamp.fromDate(startOfTomorrow))
                .where('eventDate', '<=', Timestamp.fromDate(endOfTomorrow))
                .get();

            if (eventsSnapshot.empty) return null;

            const tokensSnapshot = await db.collection('device_tokens').get();
            const allTokens = studentTokens(tokensSnapshot);

            if (allTokens.length === 0) return null;

            // One event at a time, so two sends don't both try to delete
            // the same dead tokens.
            for (const doc of eventsSnapshot.docs) {
                const eventData = doc.data();
                const notificationTitle = 'Event Reminder: Only 1 Day Left!';
                const notificationBody = `"${eventData.title}" is happening tomorrow at ${eventData.location}.`;

                await saveNotification(notificationTitle, notificationBody, 'event', doc.id);

                await sendMulticast(allTokens, {
                    notification: {
                        title: notificationTitle,
                        body: notificationBody,
                    },
                    data: {
                        type: 'event',
                        id: String(doc.id),
                        click_action: 'FLUTTER_NOTIFICATION_CLICK',
                    },
                    android: { notification: { channelId: 'high_importance_channel' } },
                });
            }
        } catch (error) {
            console.error('Error sending daily event reminders:', error);
        }

        return null;
    }
);

/**
 * A student reported a Lost & Found post: tell the admins so they can
 * review it. The admin screen counts reports from the reports collection.
 */
exports.onLostFoundReportCreated = onDocumentCreated(
    'lost_found_reports/{reportId}',
    async (event) => {
        const report = event.data ? event.data.data() : null;
        if (!report || !report.itemId) return null;

        const item = await db.collection('lost_found_items').doc(String(report.itemId)).get();
        if (!item.exists) return null;

        const title = String(item.data().title || 'A post').slice(0, 80);
        const reason = String(report.reason || 'No reason').slice(0, 80);
        await notifyAdmins(
            'Lost & Found post reported',
            `"${title}" was reported: ${reason}. Review it under Reported.`,
            'admin_lost_found_report',
            report.itemId,
        );
        return null;
    }
);

/**
 * Deletes everything that belongs to a student account. The app creates
 * account_deletion_requests/{uid} (only the signed-in student can, for
 * their own uid) and signs out; this removes their profile and photo,
 * their Lost & Found posts (with photos and the reports on them), their
 * reports, Ventures posts and Venture Hub ideas, unlinks their devices from
 * personal notifications, and finally deletes the sign-in account.
 * Admin accounts are never deleted this way. On failure the request is
 * kept with the error so it can be retried or finished by hand.
 */
exports.onAccountDeletionRequested = onDocumentCreated(
    'account_deletion_requests/{uid}',
    async (event) => {
        const uid = event.params.uid;
        const requestRef = event.data.ref;
        const bucket = getStorage().bucket();

        const deleteWhere = async (collection, field, value) => {
            const snap = await db.collection(collection).where(field, '==', value).get();
            await Promise.all(snap.docs.map(doc => doc.ref.delete()));
            return snap.docs;
        };

        try {
            const adminDoc = await db.collection('admins').doc(uid).get();
            if (adminDoc.exists) {
                await requestRef.set({ error: 'Admin accounts are not deleted here.' }, { merge: true });
                return null;
            }

            // Lost & Found posts, their photos, and reports about them.
            const posts = await db.collection('lost_found_items').where('ownerUid', '==', uid).get();
            for (const post of posts.docs) {
                await bucket.deleteFiles({ prefix: `lost_found/${post.id}/` });
                await deleteWhere('lost_found_reports', 'itemId', post.id);
                await post.ref.delete();
            }
            await deleteWhere('lost_found_reports', 'reporterUid', uid);

            // Ventures posts (with any society reviews) and Venture Hub ideas.
            const collabs = await db.collection('collaborations').where('info.ownerUid', '==', uid).get();
            for (const collab of collabs.docs) {
                await db.recursiveDelete(collab.ref);
            }
            await deleteWhere('esociety_ideas', 'studentUid', uid);
            await deleteWhere('timetable_reminders', 'userId', uid);

            // Keep the devices for general announcements, but not personal ones.
            const tokens = await db.collection('device_tokens').where('userId', '==', uid).get();
            await Promise.all(tokens.docs.map(doc => doc.ref.update({ userId: FieldValue.delete() })));

            // Profile and photo.
            await bucket.file(`profile_photos/${uid}.jpg`).delete({ ignoreNotFound: true });
            await db.collection('users').doc(uid).delete();

            // The sign-in account itself.
            try {
                await getAuth().deleteUser(uid);
            } catch (error) {
                if (error.code !== 'auth/user-not-found') throw error;
            }

            await requestRef.delete();
            console.log(`Deleted student account ${uid}.`);
        } catch (error) {
            console.error(`Account deletion for ${uid} failed:`, error);
            await requestRef.set({ error: String(error.message || error) }, { merge: true });
            await notifyAdmins(
                'Account deletion failed',
                `A student's account deletion did not finish (${String(error.message || error).slice(0, 80)}). It needs a look in Firebase.`,
                'admin_account_deletion_failed',
                uid,
            ).catch(e => console.error('Could not alert admins:', e));
        }
        return null;
    }
);

// --- AI moderation of the approval queue ------------------------------------
//
// New Lost & Found and Ventures posts are read by Gemini (moderation.js).
// Clear, genuine posts go live straight away; clear violations are
// rejected (the student is told, admins get an alert so they can undo it);
// everything else waits for an admin as before, with the AI's note. Live
// posts are checked again when their owner edits them. The verdicts are in
// moderation/{board}_{id}, readable by admins only.
//
// Settings (optional) in moderation_settings/config, all true by default:
//   enabled      false turns AI moderation off: every post waits for admins
//   autoApprove  false: never approve on its own, only flag
//   autoReject   false: never reject on its own, only flag

const MODERATION_DEFAULTS = { enabled: true, autoApprove: true, autoReject: true };

async function moderationSettings() {
    const settings = { ...MODERATION_DEFAULTS };
    try {
        const doc = await db.collection('moderation_settings').doc('config').get();
        const data = doc.exists ? doc.data() : {};
        for (const key of Object.keys(MODERATION_DEFAULTS)) {
            if (typeof data[key] === 'boolean') settings[key] = data[key];
        }
    } catch (error) {
        console.error('Could not read moderation settings:', error);
    }
    return settings;
}

function moderationRef(board, id) {
    return db.collection('moderation').doc(`${board}_${id}`);
}

const MAX_MODERATION_IMAGES = 3;
const MAX_MODERATION_IMAGE_BYTES = 4 * 1024 * 1024;

/** Downloads up to three of a post's photos from this project's bucket. */
async function postImages(urls) {
    const bucket = getStorage().bucket();
    const images = [];
    for (const url of (Array.isArray(urls) ? urls : []).slice(0, MAX_MODERATION_IMAGES)) {
        const file = storageFileFromUrl(bucket, url);
        if (!file) continue;
        try {
            const [metadata] = await file.getMetadata();
            if (Number(metadata.size) > MAX_MODERATION_IMAGE_BYTES) continue;
            const [data] = await file.download();
            const mimeType = String(metadata.contentType || '').startsWith('image/')
                ? metadata.contentType
                : 'image/jpeg';
            images.push({ mimeType, data });
        } catch (error) {
            console.warn(`Could not load ${file.name} for moderation:`, error.message || error);
        }
    }
    return images;
}

/**
 * Runs AI moderation on one post and records the verdict. Returns
 * { outcome, reason } where outcome is 'approve', 'reject', 'review' (an
 * admin decides), 'off' (moderation turned off) or 'error' (the AI could
 * not be reached: an admin decides).
 */
async function moderate(board, id, fields, images, extra = {}) {
    const settings = await moderationSettings();
    if (!settings.enabled) return { outcome: 'off', reason: '' };

    let verdict = null;
    let outcome;
    let error = null;
    try {
        verdict = await judgePost(AI_APPCHECK_DEBUG_TOKEN.value(), board, fields, images);
        outcome = decide(verdict, settings);
    } catch (e) {
        error = String(e.message || e).slice(0, 300);
        outcome = 'error';
        console.error(`AI moderation of ${board}/${id} failed:`, e);
    }

    await moderationRef(board, id).set({
        board,
        itemId: id,
        outcome,
        decision: verdict ? verdict.decision : null,
        confidence: verdict ? verdict.confidence : null,
        reason: verdict ? verdict.reason : '',
        error,
        model: MODERATION_MODEL,
        checkedAt: FieldValue.serverTimestamp(),
        ...extra,
    }, { merge: true });

    return { outcome, reason: verdict ? verdict.reason : '' };
}

/** The AI's note for an admin alert, when there is one. */
function aiNote(result) {
    if (result.outcome === 'review' && result.reason) return ` AI: ${result.reason}`;
    if (result.outcome === 'error') return ' (AI check failed.)';
    return '';
}

/**
 * Changes a post's status only while it is still [from], so an admin who
 * acted first wins. [field] is 'status' or 'info.status'.
 */
async function moveStatus(ref, field, from, to) {
    return db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) return false;
        const current = String(snap.get(field) || '').toLowerCase();
        if (current !== from) return false;
        tx.update(ref, { [field]: to });
        return true;
    });
}

/**
 * True once if the post was hidden for review after an edit: its approval
 * then isn't announced to everyone again. Clears the mark.
 */
async function takeHeldAfterEdit(board, id) {
    const ref = moderationRef(board, id);
    const snap = await ref.get();
    if (!snap.exists || snap.get('heldAfterEdit') !== true) return false;
    await ref.update({ heldAfterEdit: false });
    return true;
}

function lostFoundFields(item) {
    return {
        Type: item.type,
        Category: item.category,
        Title: item.title,
        Description: item.description,
        Location: item.location,
        Date: item.date,
    };
}

function lostFoundContentChanged(before, after) {
    return ['type', 'category', 'title', 'description', 'location', 'date']
        .some(key => String(before[key] || '') !== String(after[key] || ''))
        || JSON.stringify(before.imageUrls || []) !== JSON.stringify(after.imageUrls || []);
}

function ventureFields(info) {
    return {
        Category: info.category,
        Title: info.title,
        Description: info.description,
        'Roles wanted': info.requiredPosts,
    };
}

function ventureContentChanged(before, after) {
    return ['category', 'title', 'description']
        .some(key => String(before[key] || '') !== String(after[key] || ''))
        || JSON.stringify(before.requiredPosts || []) !== JSON.stringify(after.requiredPosts || []);
}

/**
 * An owner edited their Lost & Found post. A rejected post is sent through
 * moderation again (as the rejection message promises). A live post that
 * now clearly breaks the rules is hidden until an admin approves it; one
 * the AI is unsure about stays up and the admins get an alert.
 */
async function recheckEditedLostFound(ref, itemId, item) {
    const status = String(item.status || '').toLowerCase();
    const title = String(item.title || 'An item').slice(0, 80);

    if (status === 'rejected') {
        if (await moveStatus(ref, 'status', 'rejected', 'pending')) {
            await moderatePendingLostFound(ref, itemId, item, 'Edited Lost & Found post to review');
        }
        return;
    }
    if (status !== 'active') return;

    const result = await moderate(
        'lost_found', itemId, lostFoundFields(item), await postImages(item.imageUrls),
        { afterEdit: true },
    );
    if (result.outcome === 'reject'
        && await moveStatus(ref, 'status', 'active', 'pending')) {
        await moderationRef('lost_found', itemId).set({ heldAfterEdit: true }, { merge: true });
        await notifyAdmins(
            'Edited Lost & Found post hidden',
            `"${title}" was edited and taken off the board for review. AI: ${result.reason}`,
            'admin_lost_found_pending',
            itemId,
        );
    } else if (result.outcome === 'review') {
        await notifyAdmins(
            'Edited Lost & Found post to check',
            `"${title}" was edited and is still live.${aiNote(result)}`,
            'admin_lost_found_pending',
            itemId,
        );
    }
}

/** Same as recheckEditedLostFound, for a live Ventures post. */
async function recheckEditedVenture(ref, collabId, info) {
    if (String(info.status || '').toLowerCase() !== 'open' || info.adminDeactivated === true) return;
    const title = String(info.title || 'A post').slice(0, 80);

    const result = await moderate('ventures', collabId, ventureFields(info), [], { afterEdit: true });
    if (result.outcome === 'reject'
        && await moveStatus(ref, 'info.status', 'open', 'pending')) {
        await moderationRef('ventures', collabId).set({ heldAfterEdit: true }, { merge: true });
        await notifyAdmins(
            'Edited Ventures post hidden',
            `"${title}" was edited and taken off the board for review. AI: ${result.reason}`,
            'admin_collaboration_pending',
            collabId,
        );
    } else if (result.outcome === 'review') {
        await notifyAdmins(
            'Edited Ventures post to check',
            `"${title}" was edited and is still live.${aiNote(result)}`,
            'admin_collaboration_pending',
            collabId,
        );
    }
}

/**
 * Runs AI moderation on a Lost & Found post waiting for approval, then
 * approves, rejects or alerts the admins with [alertTitle]. Going live or
 * being rejected notifies the student (and, for approval, everyone) through
 * onLostFoundListingUpdated.
 */
async function moderatePendingLostFound(ref, itemId, item, alertTitle) {
    const title = String(item.title || 'An item').slice(0, 80);
    const result = await moderate(
        'lost_found', itemId, lostFoundFields(item), await postImages(item.imageUrls),
        { afterEdit: false },
    );

    if (result.outcome === 'approve'
        && await moveStatus(ref, 'status', 'pending', 'active')) {
        return;
    }
    if (result.outcome === 'reject'
        && await moveStatus(ref, 'status', 'pending', 'rejected')) {
        await notifyAdmins(
            'AI rejected a Lost & Found post',
            `"${title}": ${result.reason} Approve it under Rejected if this was a mistake.`,
            'admin_lost_found_pending',
            itemId,
        );
        return;
    }

    await notifyAdmins(
        alertTitle,
        `"${title}" by ${item.ownerName || 'a student'} is waiting for approval.${aiNote(result)}`,
        'admin_lost_found_pending',
        itemId,
    );
}

/** A student posted to Lost & Found: AI moderation, then admins if needed. */
exports.onLostFoundItemCreated = onDocumentCreated(
    { document: 'lost_found_items/{itemId}', secrets: [AI_APPCHECK_DEBUG_TOKEN] },
    async (event) => {
        const item = event.data ? event.data.data() : null;
        if (!item || String(item.status || '').toLowerCase() !== 'pending') return null;
        const kind = String(item.type || '').toLowerCase() === 'found' ? 'Found' : 'Lost';
        await moderatePendingLostFound(
            event.data.ref, event.params.itemId, item, `New ${kind} item to review`,
        );
        return null;
    },
);

/**
 * Runs AI moderation on a Ventures post waiting for approval (new, or put
 * back on the board after being closed), then approves, rejects or alerts
 * the admins with [alertTitle].
 */
async function moderatePendingVenture(ref, collabId, info, alertTitle) {
    const title = String(info.title || 'A post').slice(0, 80);
    const result = await moderate('ventures', collabId, ventureFields(info), [], { afterEdit: false });

    if (result.outcome === 'approve'
        && await moveStatus(ref, 'info.status', 'pending', 'open')) {
        return; // onCollaborationUpdated announces it.
    }
    if (result.outcome === 'reject'
        && await moveStatus(ref, 'info.status', 'pending', 'rejected')) {
        await notifyAdmins(
            'AI rejected a Ventures post',
            `"${title}": ${result.reason} Change its status if this was a mistake.`,
            'admin_collaboration_pending',
            collabId,
        );
        return; // onCollaborationUpdated tells the student.
    }

    await notifyAdmins(
        alertTitle,
        `"${title}" by ${info.ownerName || 'a student'} is waiting for approval.${aiNote(result)}`,
        'admin_collaboration_pending',
        collabId,
    );
}

/** A student posted to Ventures: AI moderation, then admins if needed. */
exports.onCollaborationCreated = onDocumentCreated(
    { document: 'collaborations/{collabId}', secrets: [AI_APPCHECK_DEBUG_TOKEN] },
    async (event) => {
        const data = event.data ? event.data.data() : null;
        const info = data && data.info;
        if (!info || String(info.status || '').toLowerCase() !== 'pending') return null;
        await moderatePendingVenture(
            event.data.ref, event.params.collabId, info, 'New Ventures post to review',
        );
        return null;
    },
);

/** Someone suggested an event from the app: it waits for an admin's approval. */
exports.onEventSuggested = onDocumentCreated(
    'events/{eventId}',
    async (event) => {
        const data = event.data ? event.data.data() : null;
        if (!data || String(data.status || '').toLowerCase() !== 'pending') return null;
        await notifyAdmins(
            'New event suggestion',
            `"${String(data.title || 'An event').slice(0, 80)}" was suggested and is waiting for approval.`,
            'admin_event_pending',
            event.params.eventId,
        );
        return null;
    },
);

// --- Nightly cleanup --------------------------------------------------------

const DAY_MS = 24 * 60 * 60 * 1000;

/** How long things are kept before the nightly cleanup removes them. */
const CLEANUP = {
    // Events, jobs and news, counted from their expiry date. The grace
    // period lets admins still see them marked EXPIRED for a few days.
    expiredGraceDays: 7,
    // Lost & Found posts marked returned/found by the owner, or rejected.
    resolvedLostFoundDays: 30,
    rejectedLostFoundDays: 30,
    // Devices that haven't opened the app in this long (FCM treats tokens
    // as stale after 270 days without use).
    idleDeviceDays: 270,
};

/**
 * Turns a Firebase Storage download URL (or gs:// link) into a file in this
 * project's bucket. Returns null for links to anything else.
 */
function storageFileFromUrl(bucket, url) {
    const value = typeof url === 'string' ? url.trim() : '';
    if (!value) return null;
    let bucketName = null;
    let path = null;
    try {
        if (value.startsWith('gs://')) {
            const rest = value.slice('gs://'.length);
            const slash = rest.indexOf('/');
            if (slash < 0) return null;
            bucketName = rest.slice(0, slash);
            path = rest.slice(slash + 1);
        } else {
            const parsed = new URL(value);
            // https://firebasestorage.googleapis.com/v0/b/<bucket>/o/<path>
            let match = parsed.pathname.match(/^\/v0\/b\/([^/]+)\/o\/(.+)$/);
            if (match) {
                bucketName = match[1];
                path = decodeURIComponent(match[2]);
            } else if (parsed.hostname === 'storage.googleapis.com') {
                // https://storage.googleapis.com/<bucket>/<path>
                match = parsed.pathname.match(/^\/([^/]+)\/(.+)$/);
                if (!match) return null;
                bucketName = match[1];
                path = decodeURIComponent(match[2]);
            } else {
                return null;
            }
        }
    } catch (_) {
        return null;
    }
    if (bucketName !== bucket.name || !path) return null;
    return bucket.file(path);
}

async function deleteStorageUrl(bucket, url) {
    const file = storageFileFromUrl(bucket, url);
    if (!file) return;
    try {
        await file.delete({ ignoreNotFound: true });
    } catch (error) {
        console.warn(`Could not delete ${file.name}:`, error.message || error);
    }
}

function millis(value) {
    return value && typeof value.toMillis === 'function' ? value.toMillis() : null;
}

/**
 * Deletes events, jobs or news whose expiry date passed more than the grace
 * period ago, with their image. Items without an expiry date are kept.
 * Events with no expiry date fall back to their event date.
 */
async function cleanUpExpired(bucket, collection, imageField, cutoff) {
    const byId = new Map();
    const expired = await db.collection(collection).where('expiryDate', '<', cutoff).get();
    expired.docs.forEach(doc => byId.set(doc.id, doc));
    if (collection === 'events') {
        const past = await db.collection(collection).where('eventDate', '<', cutoff).get();
        past.docs
            .filter(doc => millis(doc.data().expiryDate) === null)
            .forEach(doc => byId.set(doc.id, doc));
    }
    for (const doc of byId.values()) {
        await doc.ref.delete();
        await deleteStorageUrl(bucket, doc.data()[imageField]);
    }
    return byId.size;
}

/**
 * Deletes Lost & Found posts that have been resolved or rejected for a
 * while, with their photos and any reports about them. Posts from before
 * statusChangedAt existed get it stamped now, so they go a cycle later.
 */
async function cleanUpLostFound(bucket, nowMs) {
    const limits = {
        resolved: CLEANUP.resolvedLostFoundDays,
        rejected: CLEANUP.rejectedLostFoundDays,
    };
    let removed = 0;
    for (const [status, days] of Object.entries(limits)) {
        const cutoffMs = nowMs - days * DAY_MS;
        const snap = await db.collection('lost_found_items').where('status', '==', status).get();
        for (const doc of snap.docs) {
            const changedAt = millis(doc.data().statusChangedAt);
            if (changedAt === null) {
                await doc.ref.update({ statusChangedAt: FieldValue.serverTimestamp() });
                continue;
            }
            if (changedAt > cutoffMs) continue;

            await bucket.deleteFiles({ prefix: `lost_found/${doc.id}/` });
            for (const url of doc.data().imageUrls || []) {
                await deleteStorageUrl(bucket, url);
            }
            const reports = await db.collection('lost_found_reports').where('itemId', '==', doc.id).get();
            await Promise.all(reports.docs.map(report => report.ref.delete()));
            await doc.ref.delete();
            removed++;
        }
    }
    return removed;
}

/**
 * Deletes device tokens from devices that haven't opened the app in a long
 * time. The app rewrites createdAt on every launch, so it is a last-seen
 * time. Dead tokens are also removed whenever a send reports them.
 */
async function cleanUpIdleDevices(cutoff) {
    const snap = await db.collection('device_tokens').where('createdAt', '<', cutoff).get();
    for (const group of chunk(snap.docs, 500)) {
        const batch = db.batch();
        group.forEach(doc => batch.delete(doc.ref));
        await batch.commit();
    }
    return snap.size;
}

/**
 * Every night at 3 AM (Pakistan time): removes expired events, jobs and
 * news with their images, old resolved or rejected Lost & Found posts with
 * their photos and reports, and device tokens unused for months. Each step
 * runs on its own, so one failing doesn't stop the rest.
 */
exports.nightlyCleanup = onSchedule(
    {
        schedule: '0 3 * * *',
        timeZone: 'Asia/Karachi',
        timeoutSeconds: 540,
    },
    async () => {
        const nowMs = Date.now();
        const bucket = getStorage().bucket();
        const expiredCutoff = Timestamp.fromMillis(nowMs - CLEANUP.expiredGraceDays * DAY_MS);

        const steps = {
            events: () => cleanUpExpired(bucket, 'events', 'imageUrl', expiredCutoff),
            jobs: () => cleanUpExpired(bucket, 'jobs', 'image', expiredCutoff),
            news: () => cleanUpExpired(bucket, 'news', 'image', expiredCutoff),
            lostFound: () => cleanUpLostFound(bucket, nowMs),
            idleDevices: () => cleanUpIdleDevices(
                Timestamp.fromMillis(nowMs - CLEANUP.idleDeviceDays * DAY_MS),
            ),
        };

        const summary = {};
        const failures = [];
        for (const [name, run] of Object.entries(steps)) {
            try {
                summary[name] = await run();
            } catch (error) {
                summary[name] = 'failed';
                failures.push(`${name}: ${String(error.message || error).slice(0, 60)}`);
                console.error(`Nightly cleanup step ${name} failed:`, error);
            }
        }
        console.log('Nightly cleanup removed:', JSON.stringify(summary));

        if (failures.length > 0) {
            await notifyAdmins(
                'Nightly cleanup had a problem',
                `Some cleanup steps failed (${failures.join('; ')}). Check the function logs.`,
                'admin_cleanup_failed',
                null,
            ).catch(error => console.error('Could not alert admins:', error));
        }
        return null;
    },
);
