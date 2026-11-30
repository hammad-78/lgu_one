const { onDocumentCreated, onDocumentUpdated } = require("firebase-functions/v2/firestore");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const admin = require("firebase-admin");
const { getFirestore, FieldValue, Timestamp } = require("firebase-admin/firestore");
const { getMessaging } = require("firebase-admin/messaging");
const { getAuth } = require("firebase-admin/auth");
const { getStorage } = require("firebase-admin/storage");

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
            await Promise.all(
                chunk(allTokens, 500).map((tokenBatch) =>
                    messaging.sendEachForMulticast({
                        tokens: tokenBatch,
                        notification: {
                            title: notificationTitle,
                            body: notificationBody,
                        },
                        data: payloadData,
                        android: {
                            notification: { channelId: 'high_importance_channel' },
                        },
                    }),
                ),
            );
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
            await Promise.all(
                chunk(allTokens, 500).map((tokenBatch) =>
                    messaging.sendEachForMulticast({
                        tokens: tokenBatch,
                        notification: {
                            title: notificationTitle,
                            body: notificationBody,
                        },
                        data: payloadData,
                        android: {
                            notification: { channelId: 'high_importance_channel' },
                        },
                    }),
                ),
            );
        }
    } catch (error) {
        console.error('Error broadcasting collaboration:', error);
    }
}

/**
 * Triggered when a Lost & Found listing is updated (e.g. approved by admin).
 */
exports.onLostFoundListingUpdated = onDocumentUpdated(
    'lost_found_items/{itemId}',
    async (event) => {
        const beforeData = event.data.before ? event.data.before.data() : null;
        const afterData = event.data.after ? event.data.after.data() : null;
        if (!afterData) return null;

        const beforeStatus = beforeData ? (beforeData.status || '').toLowerCase() : '';
        const afterStatus = (afterData.status || '').toLowerCase();

        // Approved by an admin: tell everyone. A post the owner puts back up
        // after marking it returned ('resolved') isn't news.
        const approved = (beforeStatus === 'pending' || beforeStatus === 'rejected')
            && afterStatus === 'active';
        if (approved) {
            await sendLostFoundBroadcast(event.params.itemId, afterData);
        }

        // Tell the poster when an admin approves or rejects their post.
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
                    `"${title}" was not approved by an admin. You can edit or delete it in My posts.`,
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

        const responses = await Promise.all(
            chunk(tokens, 500).map(tokenBatch => messaging.sendEachForMulticast({
                tokens: tokenBatch,
                notification: { title, body },
                data: {
                    type: 'announcement',
                    id: String(event.params.notificationId),
                    click_action: 'FLUTTER_NOTIFICATION_CLICK',
                },
                android: {
                    notification: { channelId: 'high_importance_channel' },
                },
            })),
        );
        const failedTokens = [];
        let tokenOffset = 0;
        responses.forEach(response => {
            response.responses.forEach((result, index) => {
                if (!result.success) failedTokens.push(tokens[tokenOffset + index]);
            });
            tokenOffset += response.responses.length;
        });
        if (failedTokens.length > 0) {
            console.warn(
                `Admin notification failed for ${failedTokens.length} device(s).`,
            );
        }
        console.log(`Admin notification sent to ${tokens.length - failedTokens.length} device(s).`);
        return null;
    },
);

/**
 * Triggered when a Collaboration is updated (e.g. approved by admin).
 */
exports.onCollaborationUpdated = onDocumentUpdated(
    'collaborations/{collabId}',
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
            await notifyAdmins(
                'Ventures post wants back on the board',
                `"${String(afterData.info.title || 'A post').slice(0, 80)}" by ${afterData.info.ownerName || 'a student'} is waiting for approval again.`,
                'admin_collaboration_pending',
                event.params.collabId,
            );
        }

        // If status changed to open (approved). Not while deactivated.
        if (beforeStatus !== 'open' && afterStatus === 'open' && !isOff) {
            await sendCollaborationBroadcast(event.params.collabId, afterData.info);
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

            const notificationPromises = eventsSnapshot.docs.map(async (doc) => {
                const eventData = doc.data();
                const notificationTitle = 'Event Reminder: Only 1 Day Left!';
                const notificationBody = `"${eventData.title}" is happening tomorrow at ${eventData.location}.`;
                
                await saveNotification(notificationTitle, notificationBody, 'event', doc.id);

                const broadcastMessage = {
                    tokens: allTokens,
                    notification: {
                        title: notificationTitle,
                        body: notificationBody,
                    },
                    data: {
                        type: 'event',
                        id: String(doc.id),
                        click_action: 'FLUTTER_NOTIFICATION_CLICK',
                    },
                };
                return messaging.sendEachForMulticast(broadcastMessage);
            });

            await Promise.all(notificationPromises);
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

// --- Admin alerts: new items waiting for approval ---------------------------

/** A student posted to Lost & Found: it waits for an admin's approval. */
exports.onLostFoundItemCreated = onDocumentCreated(
    'lost_found_items/{itemId}',
    async (event) => {
        const item = event.data ? event.data.data() : null;
        if (!item || String(item.status || '').toLowerCase() !== 'pending') return null;
        const kind = String(item.type || '').toLowerCase() === 'found' ? 'Found' : 'Lost';
        await notifyAdmins(
            `New ${kind} item to review`,
            `"${String(item.title || 'An item').slice(0, 80)}" by ${item.ownerName || 'a student'} is waiting for approval.`,
            'admin_lost_found_pending',
            event.params.itemId,
        );
        return null;
    },
);

/** A student posted to Ventures: it waits for an admin's approval. */
exports.onCollaborationCreated = onDocumentCreated(
    'collaborations/{collabId}',
    async (event) => {
        const data = event.data ? event.data.data() : null;
        const info = data && data.info;
        if (!info || String(info.status || '').toLowerCase() !== 'pending') return null;
        await notifyAdmins(
            'New Ventures post to review',
            `"${String(info.title || 'A post').slice(0, 80)}" by ${info.ownerName || 'a student'} is waiting for approval.`,
            'admin_collaboration_pending',
            event.params.collabId,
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
