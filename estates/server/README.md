# Clarion push

One endpoint. It sends the only kind of notification a phone cannot work out
for itself: **somebody else did something that needs you.**

Everything a device *can* know alone — rent day, a filing date, a lease about
to end — is already scheduled on the device by `lib/services/local_alerts.dart`,
free and offline. Don't move any of that here.

## Why this is not a Cloud Function

Firebase stays on the **Spark** plan. Spark gives FCM away; what it withholds
is Cloud Functions, so there is no Firestore trigger to hang a send off.
Sending is just an authenticated HTTPS call, so any server can make it — and
`firestore.rules` already reserved the idea of one, in the comment above the
`billing` block.

The consequence, which is written down rather than hidden: **the app asks for
the send, after its own write has succeeded.** If this call fails the ledger
entry still stands and the push does not arrive. The in-app list stays the
source of truth; a notification is only a nudge. That is the same bargain
`_IssueBanner` already makes.

## The shape of it

```
POST /api/notify
Authorization: Bearer <Firebase ID token>
{ "buildingId": "...", "kind": "expenseApproval", "docId": "..." }
```

Three kinds, and that is the whole list:

| kind | read from | who hears it |
|---|---|---|
| `expenseApproval` | `expenses/{id}`, must be pending | every other owner |
| `transferApproval` | `transfers/{id}`, must be pending | every other owner |
| `expenseDecision` | `expenses/{id}`, must be decided | whoever raised it |

**The caller never supplies the words.** It names a kind and a document; the
server reads the document and writes the sentence. If text came from the
client, any member could push anything they liked to the owners' phones.

Three more guards, for the same reason:

- **Membership is checked here by hand.** The Admin SDK bypasses
  `firestore.rules`, so the tenant boundary the rules draw — a
  `members/{uid}` document — has to be redrawn in code.
- **A document must be in a state worth telling someone about.** Without
  that, a member could re-notify a year-old expense.
- **One send per document per minute.** The record goes in
  `buildings/{b}/pushlog/{kind}_{docId}`, which no client can touch: the rules
  match no such path and an unmatched path is denied.

Dead tokens (uninstalled app, cleared browser) are deleted from
`userBuildings/{uid}/devices/{token}` when FCM reports them, so the list does
not silently rot.

## Deploying it

Its own Vercel project, deliberately. It cannot live on the landing-page
project: the root `vercel.json` uses a legacy `builds` array with a catch-all
route and no filesystem handler, so `/api/*` there rewrites into
`/landing_page/api/*` and 404s.

```
cd estates/server
npm install
vercel link --yes --project clarion-push
vercel deploy --prod --yes
```

Then set three or four environment variables on the project — never in the
repo:

| name | what |
|---|---|
| `FIREBASE_SERVICE_ACCOUNT` | the whole service-account JSON, one value |
| `ALLOWED_ORIGINS` | `https://estates-app-seven.vercel.app` (comma-separated) |
| `APP_URL` | `https://estates-app-seven.vercel.app` — where a web push opens |

The key comes from Firebase console → Project settings → Service accounts →
**Generate new private key**, on the `mystic-ledger-estates` project. It is a
full admin credential: it reads and writes every building's ledger and is not
bound by the rules. It belongs in Vercel's environment and nowhere else.

If pasting the three fields separately is easier, `FIREBASE_PROJECT_ID`,
`FIREBASE_CLIENT_EMAIL` and `FIREBASE_PRIVATE_KEY` work instead — the private
key may keep its literal `\n` sequences, which `lib/admin.js` unescapes.

## Granting the platform super admin

One account can read every building and repair member roles and the
permissions matrix anywhere. That account is a Firebase Auth custom claim,
`superAdmin: true`, set by a local script — never a member document:

```
npm --prefix server install
node server/scripts/grant-superadmin.mjs matty@example.com
node server/scripts/grant-superadmin.mjs matty@example.com --revoke
```

It uses the same `FIREBASE_SERVICE_ACCOUNT` (or the three separate fields)
the API does, and prints the uid. The flag takes effect on the next cold
start: the app asks for a fresh token once per launch. The claim is not a
way into the money — the rules still refuse payments, invoices, the seal,
closed months, payroll and billing for it.

## Tests

```
npm --prefix server test
```

Nine tests over `lib/compose.js`, which imports nothing — they run without
`npm install`. The handler itself is not unit-tested: it is almost entirely
Firestore and FCM calls, and a fake of both would test the fake.
