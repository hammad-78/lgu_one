# Privacy Policy for LGU Connect

**Last updated:** December 25, 2026

This Privacy Policy explains how LGU-Connect team collects, uses, shares, and protects information when you use the LGU Connect mobile application (the "App").


1. Information we collect

We collect only the information needed to provide the App's campus services, publish community submissions, deliver notifications, and operate administrator functions.

Information you provide

- **Student account:** Lost and found, Ventures (collaboration), E-Society, and Timetable Reminders features require you to sign in with your LGU Google account (an email address ending in `.lgu.edu.pk`). Through Google Sign-In and Firebase Authentication we receive your name, LGU email address, Google profile photo, and a Firebase user identifier. Accounts with any other email address are signed out immediately and no profile is kept for them.
- **Student profile:** When you sign in, we create a profile containing your name, LGU email address, profile photo, and the time of your last sign-in. You may also add, change, or remove a degree program, semester, short bio, your own profile photo (which replaces your Google photo), and a WhatsApp number. All of these extra details are optional. Your profile is stored in Cloud Firestore and your own photo in Firebase Storage. Other students cannot open your profile; the App and the administrators use it as described in this policy.
- **WhatsApp number in your profile:** If you add one, the App fills it in for you when you create a lost-and-found post. You can change or remove it on each post before submitting, and the number on a post is the one other users see. Removing it from your profile does not change posts you have already made.
- **Lost and found submissions:** title, description, category, lost/found type, typed location, relevant date, WhatsApp number, and photographs you select or take. Each post is linked to your student account, together with your name and profile photo at the time of posting, so that only you (and administrators) can edit or delete it. Other students do not see who posted an item; administrators do. Posts made before student sign-in were protected by a private edit/delete code, of which only a one-way hash was stored; such a post is linked to your account the first time you unlock it with its code, and the hash is then removed.
- **Reports:** If you report a lost-and-found post, we store the post it concerns, the reason you choose, any details you add, the time, and your user identifier, so each student can report a post only once. Reports are visible only to administrators, who are notified so they can review the post.
- **Collaboration submissions:** title, description, category, required and existing member counts, required roles, WhatsApp number, and your name and user identifier as the poster. Older posts made before student sign-in may instead carry a submission management key and the device notification token associated with the submission.
- **E-Society ideas:** If you send an idea to the Entrepreneurship Society, it includes your name, LGU email address, profile photo, degree program, semester, WhatsApp number, and the idea's details. Only you and the society's portal members (and administrators) can see it.
- **Timetable:** If you use Timetable Reminders, we store the classes you add: day and start time, an optional subject, end time, room and teacher, when you want to be reminded, and whether by notification or alarm. Alarms are also stored on your phone so they can ring without internet; they are removed when you sign out. The classes are linked to your user identifier. Other students and the App's administrator screens cannot see them.
- **Recommendations:** category, title, free-text details, and submission time.
- **Administrator information:** administrator email and password are processed by Firebase Authentication. Authorized administrator records may also contain a name, role, or administrator identifier.
- **Content managed by administrators:** events, jobs, news, societies, locations, dates, links, photographs, and contact details such as a society president's WhatsApp number.

Do not include sensitive personal information, passwords, government identifiers, financial information, or information about another person in a public submission. Use a phone number only when you understand that it may be visible to other App users.

Information collected automatically

- **Push-notification device token:** When notifications are enabled, Firebase Cloud Messaging provides a device token. We store the token, platform, and, while you are signed in, your Firebase user identifier, so we can send App announcements and personal notifications (for example, that your lost-and-found post was approved or not approved, an E-Society reply, or a reminder for one of your classes). Signing out unlinks the token from your account.
- **Notification state:** The App stores notification read-state identifiers locally on your device.
- **Subject suggestions:** If you use Timetable Reminders, the App keeps the subject names you enter on your device to suggest them next time. They are removed from that device when you delete your account there, or when you clear the App's local data.
- **Technical and service information:** Firebase, the operating system, and hosting providers may process technical information needed to deliver, secure, and maintain their services, such as request metadata, timestamps, device/platform information, and service logs. We do not use a separate analytics or crash-reporting SDK in the current App.

The App does **not** intentionally collect precise device location, contacts, microphone recordings, call logs, browsing history, advertising identifiers for targeted advertising, or biometric information.

Information from other services

The App includes a student portal in a web view that loads `student.lgu.edu.pk`. Any login credentials, account information, cookies, or activity entered or collected in that portal are handled by that portal's operator under its own privacy policy and terms. We do not control or independently audit that third-party service.

2. How we use information

We use information to:

- create and maintain your student account and profile, and confirm that you are an LGU student;
- fill in your WhatsApp number when you create a lost-and-found post;
- provide, display, moderate, and manage lost-and-found and collaboration listings, and let you manage your own posts;
- review reported posts and keep the community safe;
- send you personal notifications about your own posts and ideas;
- show your timetable and send you the class reminders you set;
- allow users to contact a submitter through WhatsApp when the submitter has provided a WhatsApp number;
- publish campus events, jobs, news, society information, and recommendations;
- send general announcements, listing updates, and event reminders when notifications are enabled;
- authenticate and authorize administrators;
- store submitted photographs and other content;
- respond to support, safety, abuse, or deletion requests;
- maintain, troubleshoot, secure, and improve the App and its backend; and
- comply with legal obligations and enforce our terms or community rules.

3. Public content and sharing

Some App content is designed to be shared with other users. Once a lost-and-found listing is approved, its title, description, category, typed location, date, photographs, and the WhatsApp number on the post are visible to other signed-in LGU students. Approved collaboration listings, including their contact number and poster name, may be visible to other App users. Your student profile is not shown to other students. Administrators may review and moderate submissions, see who posted them, and read reports about them. For moderation and support, administrators can also see a list of student accounts with each student's name, LGU email address, profile photo, when they joined and last signed in, how many posts they have made, and how many reports their posts have received. Administrators can block a student from posting and reporting (the student can still sign in and browse), and can delete a student's account when the student asks them to by email.

We share information:

- **With Google Firebase:** We use Firebase Authentication (including Google Sign-In), Cloud Firestore, Firebase Storage, Firebase Cloud Messaging, and server-side Firebase Cloud Functions to sign in students and administrators, store profiles, content and images, deliver notifications, and operate the App.
- **With Google Gemini (AI):** We use Google's Gemini API, through Firebase AI Logic, for three things. (1) **Automated moderation:** when you submit or edit a lost-and-found post, its text (type, category, title, description, location and date) and up to three of its photographs are sent to Gemini, which checks them against the App's posting rules; collaboration (Ventures) posts are checked the same way using their category, title, description and required roles. Your name, email address, WhatsApp number and account identifier are not sent. Based on the result, a clearly acceptable post may be published automatically, a clearly rule-breaking post may be rejected automatically (you are notified and can edit it to submit it again), and anything uncertain is left for an administrator to decide. Administrators can see the automated result and its short reason, and can reverse any automated decision. (2) **News summaries:** the text of news published by administrators is summarised by Gemini for notifications. (3) **Administrator import:** administrators can import a shared post (its text and images) to fill in news or job details automatically. Firebase App Check is used to confirm requests come from the genuine App or its servers. Google processes this content under its own terms and privacy policy.
- **With notification providers:** Device tokens and notification content are processed by Firebase Cloud Messaging so messages can be delivered to registered devices. General announcements are broadcast to all registered devices. Personal notifications, including class reminders (which contain the subject, start time, and room), are sent only to devices signed in to your account.
- **With WhatsApp:** If you tap a WhatsApp contact action, the selected phone number and message are passed to WhatsApp or its `wa.me` service. WhatsApp processes that information under its own privacy policy.
- **With service providers and authorities:** We may use hosting, storage, security, support, or legal service providers, and may disclose information when required by law, to protect users, or to investigate fraud, abuse, or security incidents.
- **During organizational changes:** Information may be transferred as part of a merger, acquisition, restructuring, or transfer of the App, subject to applicable law.

We do not sell personal information. We do not use personal information for third-party behavioral advertising in the current App.

4. Permissions

The App may request the following permissions, depending on your device and the feature you use:

- **Camera and photos/media:** to take or select photographs for lost-and-found or administrator-managed content. The App uploads selected photographs to Firebase Storage when you submit them.
- **Notifications:** to deliver App announcements, listing updates, and reminders. You can deny or later change this permission in your device settings.
- **Internet:** to connect to Firebase, the student portal, WhatsApp, and other App services.
- **Alarms and background restart on Android:** to support scheduled local reminders and notification delivery. These permissions do not give the App access to your contacts or precise location.

You can use many App features without granting optional camera, photo, or notification permissions, although the related feature may not work.

5. Retention

We retain information for as long as needed to provide the service, moderate and maintain community records, resolve disputes, comply with legal obligations, and protect the App. Retention depends on the type of information and the operational needs of the service.

The current notification history is limited by the backend to the most recent 20 notification records. Notification read-state stored on your device can be removed through the App's available clear/reset action or by clearing the App's local data in device settings.

Your student profile is kept while your account exists. Optional profile details are removed as soon as you clear them and save, and your own profile photo is deleted from storage when you remove it. Reports are deleted when an administrator dismisses them. Your timetable is kept until you delete a class or your account; turning a class's reminders off keeps the class and its reminder times.

Some content is removed automatically: lost-and-found posts that have been marked returned or were not approved are deleted, with their photographs and any reports about them, about 30 days after that status change; events, jobs and news are deleted about 7 days after their expiry date; and device notification tokens are deleted when they stop working or have not been used for about 270 days. The automated moderation result for a post (its decision and short reason) is kept while the post exists and deleted within about a day after the post is deleted.

Public submissions may remain available until they are removed by the submitter where the feature allows it, by an administrator, or after a deletion request is reviewed. Backups, logs, and copies maintained by Firebase or other providers may persist for a limited period after deletion under their retention and backup processes.

6. Your choices and deletion requests

You can:

- decline or revoke camera, photo, notification, and other device permissions in system settings;
- view and edit your profile, and add, change, or remove its optional details (including your WhatsApp number and profile photo), from the Account screen;
- avoid submitting a phone number or photograph if you do not want it shared, and change the prefilled WhatsApp number on any post;
- edit, delete, or mark as returned your own lost-and-found posts while signed in (older posts can be claimed once with their management code);
- add, change, or delete the classes in your timetable, and turn their reminders on or off;
- sign out at any time, or permanently delete your account, from the Account screen; and
- request access, correction, or deletion of personal information by contacting hammadalikhan9078@gmail.com.

To help us locate a submission, include the listing title or identifier, the email address used to contact us, and enough information to verify your request. We may need to verify your identity and may retain information where required by law or needed for security, fraud prevention, dispute resolution, or legal claims.

**Deleting your account:** You can delete your student account at any time in the App under Account → Delete account. This permanently deletes your sign-in account, your profile and profile photo, your WhatsApp number, your lost-and-found posts (with their photos and any reports about them), the reports you made, your collaboration posts, your E-Society ideas, and your timetable, and stops personal notifications to your devices. Deletion normally finishes within a few minutes. If you can't use the App, email the contact above from your LGU email address and we will delete your account for you. Copies in backups or provider logs may persist for a limited period as described in Retention. The App does not currently provide a data-export feature; you can request a copy of your information through the contact above. Administrator accounts are managed through the responsible institution and Firebase Authentication; administrators should contact the publisher to request account or associated-data deletion.

7. Security

We use Firebase Authentication, access rules that limit each student to their own profile, posts, and timetable, server-side functions, hashing for older lost-and-found management codes, and encrypted connections provided by the platform and service providers. Lost-and-found listings can be read only by signed-in LGU students and administrators. No method of transmission or storage is completely secure. You are responsible for keeping your Google account and any older submission management key private, and for not posting information that you do not want other users to see.

8. Children

The App is intended for university or college community members and is not directed to children under 13. We do not knowingly collect personal information from children under 13. If you believe a child has provided personal information, contact us at hammadalikhan9078@gmail.com so we can review and delete it where required.

If the App is made available to users under the applicable digital-consent age in a particular country, the publisher must update this section and the App's practices to satisfy that country's requirements before distribution there.

9. International processing

Firebase and other service providers may process information on servers located outside your country. Where required, we use appropriate safeguards for cross-border processing and require service providers to protect information according to their contractual and legal obligations.

10. Changes to this policy

We may update this Privacy Policy when the App, its data practices, or legal requirements change. We will update the "Last updated" date and, where appropriate, provide notice in the App or through another reasonable channel. Continued use after an update means the updated policy applies to future use of the App.

11. Contact us

For privacy questions, requests, complaints, or deletion requests, contact:

**Email:** hammadalikhan9078@gmail.com  
