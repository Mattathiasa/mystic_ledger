#!/usr/bin/env node
// Grants (or takes back) the platform super admin claim.
//
//   node server/scripts/grant-superadmin.mjs matty@example.com
//   node server/scripts/grant-superadmin.mjs matty@example.com --revoke
//
// This is the only way the flag is set. It is a Firebase Auth custom claim,
// not a MemberRole and not a member document, so it lives in no building and
// can be given to somebody who belongs to none. The Admin SDK needs the same
// service account the rest of server/ uses:
//
//   FIREBASE_SERVICE_ACCOUNT   (the whole JSON), or
//   FIREBASE_PROJECT_ID, FIREBASE_CLIENT_EMAIL, FIREBASE_PRIVATE_KEY
//
// Run `npm --prefix server install` once first. A revoked admin keeps the
// claim until their current token expires, and the app asks for a fresh
// token on every cold start, so signing out and in is enough.

import { getAuth } from 'firebase-admin/auth';
import { adminApp } from '../lib/admin.js';

const [email, ...flags] = process.argv.slice(2);

if (!email || flags.some((f) => f !== '--revoke')) {
  console.error('Usage: node server/scripts/grant-superadmin.mjs <email> [--revoke]');
  process.exit(2);
}

const revoke = flags.includes('--revoke');

try {
  const auth = getAuth(adminApp());
  const user = await auth.getUserByEmail(email);
  const claims = { ...(user.customClaims ?? {}) };

  if (revoke) {
    delete claims.superAdmin;
  } else {
    claims.superAdmin = true;
  }

  await auth.setCustomUserClaims(user.uid, claims);

  console.log(
    revoke
      ? `Super admin taken from ${email} (${user.uid}). Sign out and in.`
      : `${email} (${user.uid}) is now the platform super admin. Sign out and in.`,
  );
} catch (e) {
  // The most common failure by far is a typo in the address, so say which
  // one plainly rather than printing a stack nobody can act on.
  console.error(e?.code === 'auth/user-not-found' ? `No Firebase Auth user with the email ${email}.` : `${e}`);
  process.exit(1);
}
