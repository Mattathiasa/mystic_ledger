// One Firebase Admin app per warm instance.
//
// Fluid Compute reuses an instance across requests, so initialising at module
// scope is the cheap thing to do — but it must not throw at import time, or a
// missing env var turns into an opaque 500 with no log. Hence the lazy getter.

import { cert, getApps, initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { getMessaging } from 'firebase-admin/messaging';

let app;

/// The service-account key lives in Vercel's environment, never in the repo.
/// Two shapes are accepted because both are easy to paste wrongly: the whole
/// JSON in `FIREBASE_SERVICE_ACCOUNT`, or the three fields separately.
function credentials() {
  const blob = process.env.FIREBASE_SERVICE_ACCOUNT;
  if (blob && blob.trim().length > 0) {
    const parsed = JSON.parse(blob);
    return {
      projectId: parsed.project_id,
      clientEmail: parsed.client_email,
      privateKey: parsed.private_key,
    };
  }
  const projectId = process.env.FIREBASE_PROJECT_ID;
  const clientEmail = process.env.FIREBASE_CLIENT_EMAIL;
  // Vercel's UI keeps the literal two characters \n, which the key cannot use.
  const privateKey = (process.env.FIREBASE_PRIVATE_KEY ?? '').replace(/\\n/g, '\n');
  if (!projectId || !clientEmail || !privateKey) {
    throw new Error(
      'No service account. Set FIREBASE_SERVICE_ACCOUNT, or all three of ' +
        'FIREBASE_PROJECT_ID, FIREBASE_CLIENT_EMAIL and FIREBASE_PRIVATE_KEY.',
    );
  }
  return { projectId, clientEmail, privateKey };
}

export function adminApp() {
  if (app) return app;
  const existing = getApps();
  app = existing.length > 0 ? existing[0] : initializeApp({ credential: cert(credentials()) });
  return app;
}

export const db = () => getFirestore(adminApp());
export const fcm = () => getMessaging(adminApp());
