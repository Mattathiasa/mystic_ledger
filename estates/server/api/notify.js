// POST /api/notify — "somebody else did something that needs you".
//
// Spark has no Cloud Functions, so there is no Firestore trigger to hang a
// push off. The app asks for the send after its own write succeeds. That is
// the honest bargain and it is written down in HANDOFF.md: if this call
// fails, the ledger entry still stands and the push simply does not arrive.
// The in-app list is the source of truth; a notification is only a nudge.
//
// Body: { buildingId, kind, docId }
// Header: Authorization: Bearer <Firebase ID token>
//
// The caller never supplies the words — see lib/compose.js for why.

import { getAuth } from 'firebase-admin/auth';
import { FieldValue } from 'firebase-admin/firestore';
import { adminApp, db, fcm } from '../lib/admin.js';
import { compose, kinds, NotifyError } from '../lib/compose.js';

/// How long before the same document may be pushed about again. A member who
/// can raise an expense can ask for this send; without a floor they could ask
/// a thousand times. The record lives in `buildings/{b}/pushlog/{id}`, which
/// no client can touch: `firestore.rules` matches no such path, and an
/// unmatched path is denied, while the Admin SDK bypasses the rules entirely.
const THROTTLE_MS = 60 * 1000;

const allowedOrigins = (process.env.ALLOWED_ORIGINS ?? '')
  .split(',')
  .map((s) => s.trim())
  .filter((s) => s.length > 0);

function cors(req, res) {
  const origin = req.headers.origin;
  if (origin && allowedOrigins.includes(origin)) {
    res.setHeader('Access-Control-Allow-Origin', origin);
    res.setHeader('Vary', 'Origin');
  }
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Authorization, Content-Type');
  res.setHeader('Access-Control-Max-Age', '86400');
}

function bearer(req) {
  const header = req.headers.authorization ?? '';
  const match = /^Bearer (.+)$/.exec(header.trim());
  if (!match) throw new NotifyError(401, 'Sign in first.');
  return match[1];
}

function body(req) {
  const raw = req.body;
  const parsed = typeof raw === 'string' ? JSON.parse(raw || '{}') : (raw ?? {});
  const buildingId = String(parsed.buildingId ?? '').trim();
  const kind = String(parsed.kind ?? '').trim();
  const docId = String(parsed.docId ?? '').trim();
  // Firestore ids may not contain a slash, and these go straight into a path.
  const sane = (s) => s.length > 0 && s.length <= 200 && !s.includes('/') && s !== '.' && s !== '..';
  if (!sane(buildingId) || !sane(docId)) throw new NotifyError(400, 'buildingId and docId are required.');
  if (!(kind in kinds)) throw new NotifyError(400, `Unknown kind: ${kind}`);
  return { buildingId, kind, docId };
}

/// Every device the recipients have registered, flattened, with a note of
/// whose it is so a dead one can be deleted from the right place.
async function devicesOf(store, uids) {
  const found = [];
  await Promise.all(
    uids.map(async (uid) => {
      const snap = await store.collection(`userBuildings/${uid}/devices`).get();
      for (const d of snap.docs) found.push({ uid, token: d.id });
    }),
  );
  return found;
}

export default async function handler(req, res) {
  cors(req, res);
  if (req.method === 'OPTIONS') return res.status(204).end();
  if (req.method !== 'POST') return res.status(405).json({ error: 'POST only.' });

  try {
    const { buildingId, kind, docId } = body(req);
    const token = bearer(req);

    adminApp();
    const auth = getAuth();
    let actorUid;
    try {
      actorUid = (await auth.verifyIdToken(token)).uid;
    } catch {
      throw new NotifyError(401, 'That sign-in is not valid.');
    }

    const store = db();
    const buildingRef = store.doc(`buildings/${buildingId}`);

    // Membership is the tenant boundary, exactly as it is in the rules. The
    // Admin SDK bypasses them, so this check has to be made here by hand.
    const me = await buildingRef.collection('members').doc(actorUid).get();
    if (!me.exists) throw new NotifyError(403, 'You are not a member of that building.');

    const spec = kinds[kind];
    const [buildingSnap, docSnap] = await Promise.all([
      buildingRef.get(),
      buildingRef.collection(spec.collection).doc(docId).get(),
    ]);
    if (!docSnap.exists) throw new NotifyError(404, 'No such entry.');

    const message = compose({
      kind,
      doc: { id: docSnap.id, ...docSnap.data() },
      buildingName: buildingSnap.exists ? buildingSnap.data().name : null,
      actorUid,
    });

    const throttleRef = buildingRef.collection('pushlog').doc(`${kind}_${docId}`);
    const last = await throttleRef.get();
    const lastAt = last.exists ? last.data().sentAt?.toMillis?.() ?? 0 : 0;
    if (Date.now() - lastAt < THROTTLE_MS) {
      return res.status(429).json({ error: 'That one has just been sent.' });
    }

    // Who hears it.
    let recipients;
    if (spec.audience === 'otherOwners') {
      const owners = await buildingRef.collection('members').where('role', '==', 'owner').get();
      recipients = owners.docs.map((d) => d.id).filter((uid) => uid !== actorUid);
    } else {
      recipients = [docSnap.data().createdBy].filter((uid) => uid && uid !== actorUid);
    }
    if (recipients.length === 0) {
      return res.status(200).json({ sent: 0, note: 'Nobody to tell.' });
    }

    const devices = await devicesOf(store, recipients);
    if (devices.length === 0) {
      // Not an error: plenty of members will never have opened the app on a
      // phone. The entry is in the ledger either way.
      await throttleRef.set({ sentAt: FieldValue.serverTimestamp(), sent: 0 });
      return res.status(200).json({ sent: 0, note: 'No registered devices.' });
    }

    const result = await fcm().sendEachForMulticast({
      tokens: devices.map((d) => d.token),
      notification: { title: message.title, body: message.body },
      data: message.data,
      android: { priority: 'high', notification: { channelId: 'tewekay_approvals' } },
      apns: { payload: { aps: { sound: 'default' } } },
      webpush: { fcmOptions: { link: `${process.env.APP_URL ?? ''}/app/` } },
    });

    // A token dies when the app is uninstalled or the browser clears its
    // storage. FCM says so once and then keeps saying so; delete it.
    const dead = ['messaging/registration-token-not-registered', 'messaging/invalid-registration-token', 'messaging/invalid-argument'];
    await Promise.all(
      result.responses.map(async (r, i) => {
        if (r.success || !dead.includes(r.error?.code)) return;
        const { uid, token } = devices[i];
        await store.doc(`userBuildings/${uid}/devices/${token}`).delete().catch(() => {});
      }),
    );

    await throttleRef.set({ sentAt: FieldValue.serverTimestamp(), sent: result.successCount });
    return res.status(200).json({ sent: result.successCount, failed: result.failureCount });
  } catch (e) {
    if (e instanceof NotifyError) return res.status(e.status).json({ error: e.message });
    console.error('notify failed', e);
    return res.status(500).json({ error: 'Could not send that.' });
  }
}
