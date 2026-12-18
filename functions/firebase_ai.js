/**
 * Gemini for Cloud Functions, through Firebase AI Logic in the billing-free
 * lgu-one-ai project: the same way LGU Portal's AI import works, so it stays
 * on the Gemini Developer API free tier. Firebase requires App Check there:
 * LGU Portal's App Check debug token (the AI_APPCHECK_DEBUG_TOKEN secret,
 * the same value as PORTAL_APPCHECK_DEBUG_TOKEN in portal_secrets.json) is
 * exchanged for an App Check token.
 */

/** LGU Portal (com.lgu.portal) in lgu-one-ai: public Firebase config. */
const AI_PROJECT = 'lgu-one-ai';
const AI_APP_ID = '1:293340814827:android:eac956cad76d7dcfef4dae';
const AI_API_KEY = 'AIzaSyB2kYHSP848ZCVeNSlSNF1e0RMjSA7LDzk';

/** Change here if Google retires this model (the app's AI import uses it too). */
const MODEL = 'gemini-3.5-flash-lite';

let appCheck = { token: null, expiresAt: 0 };

/** An App Check token for lgu-one-ai, reused until five minutes before it expires. */
async function appCheckToken(debugToken) {
    if (appCheck.token && Date.now() < appCheck.expiresAt) return appCheck.token;
    const response = await fetch(
        `https://firebaseappcheck.googleapis.com/v1/projects/${AI_PROJECT}/apps/${AI_APP_ID}:exchangeDebugToken?key=${AI_API_KEY}`,
        {
            method: 'POST',
            headers: { 'content-type': 'application/json' },
            body: JSON.stringify({ debugToken }),
        },
    );
    const data = await response.json().catch(() => ({}));
    if (!response.ok || !data.token) {
        throw new Error(`App Check refused the debug token (${response.status}): ${JSON.stringify(data).slice(0, 200)}`);
    }
    const ttlSeconds = parseInt(String(data.ttl || '3600'), 10) || 3600;
    appCheck = { token: data.token, expiresAt: Date.now() + (ttlSeconds - 300) * 1000 };
    return data.token;
}

/**
 * Calls Gemini through Firebase AI Logic with a JSON [responseSchema] and
 * returns the reply text (JSON). [parts] are Gemini content parts.
 */
async function generateJson(debugToken, parts, responseSchema, temperature = 0) {
    const response = await fetch(
        `https://firebasevertexai.googleapis.com/v1beta/projects/${AI_PROJECT}/models/${MODEL}:generateContent`,
        {
            method: 'POST',
            headers: {
                'content-type': 'application/json',
                'x-goog-api-key': AI_API_KEY,
                'X-Firebase-AppCheck': await appCheckToken(debugToken),
            },
            body: JSON.stringify({
                contents: [{ role: 'user', parts }],
                generationConfig: {
                    temperature,
                    responseMimeType: 'application/json',
                    responseSchema,
                },
            }),
        },
    );
    const data = await response.json().catch(() => ({}));
    if (!response.ok) {
        if (response.status === 401 || response.status === 403) appCheck = { token: null, expiresAt: 0 };
        throw new Error(`Firebase AI error ${response.status}: ${JSON.stringify(data.error || data).slice(0, 250)}`);
    }
    const candidate = (data.candidates || [])[0];
    return ((candidate && candidate.content && candidate.content.parts) || [])
        .map(part => part.text || '')
        .join('');
}

module.exports = { generateJson, MODEL };
