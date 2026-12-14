# Mystic Ledger Estates

A shared ledger for one rental building: rent invoices, payments, expenses and
tax estimates. Owners, the finance team and stakeholders all see the same
numbers, under the same Archivist's Grimoire look as Mystic Ledger.

It is a **separate Flutter app** that lives in this folder of the
`mystic_ledger` repo. It has its own `pubspec.yaml`, its own Firebase project
and its own Firestore rules. It does not share code or data with the personal
app.

## Run it (sample building, no Firebase needed)

```bash
cd estates
flutter create . --project-name mystic_ledger_estates --platforms=android,ios,web,macos
flutter pub get
flutter test
flutter run -d chrome        # wide layout (stakeholders)
flutter run                  # phone layout (finance staff)
```

`flutter create .` only adds the missing platform folders. It does not
overwrite anything in `lib/` or `test/`.

The sample building is **TAMSS** — Tizita, Mekides, Samuel, Sintayehu and
Almaz own it, Netsanet and an outsourced accountant keep the books, and
Tizita also holds the Building Manager role, so `Owner + Building Manager`
shows what more than one hat looks like. On the **Members & Audit** page, tap
a member to see the app as any of them: five owners means you can watch a
large spend wait for a second signature. Nothing is saved in sample mode.

Roles are a set (`owner`, `manager`, `finance`), not one choice. What a
manager or finance may do is the building's own permissions matrix in Admin.
A platform super admin — a `superAdmin` custom claim, not a member — opens a
separate **Platform** screen; see `CLAUDE.md` and the grant command in
`server/README.md`.

## Release

App id everywhere: `com.mattathiasa.estates`. Display name: **Estates**.

### Android (Play Store)

1. Create the upload key **once** and keep it safe. Losing it means you can
   never update the app:
   ```
   keytool -genkey -v -keystore ~/estates-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
2. Create `estates/android/key.properties` (gitignored, never commit it):
   ```
   storePassword=<the password you chose>
   keyPassword=<the password you chose>
   keyAlias=upload
   storeFile=/Users/<you>/estates-upload.jks
   ```
3. Bump `version:` in `pubspec.yaml` (e.g. `0.2.0+2`), then
   `flutter build appbundle --release` and upload
   `build/app/outputs/bundle/release/app-release.aab` in the Play Console.
   Play charges a one-time USD 25 developer fee. Skip it by sharing the APK
   directly (`flutter build apk --release`), as Mystic Ledger does.

### Web

`flutter build web --release && firebase deploy --only hosting`
(see "Put it on the web").

### App Check (recommended before real data)

App Check stops scripts that aren't your app from calling your Firestore,
even with a valid sign-in. It's free on Spark. Turn it on when the app is
live:

1. Firebase console → **App Check** → register the web app with
   **reCAPTCHA Enterprise** (or v3) and the Android app with **Play
   Integrity** (needs the app in the Play Console).
2. `flutter pub add firebase_app_check`, choosing the version that matches
   `firebase_core` (`flutter pub outdated` shows it).
3. In `main.dart`, after `Firebase.initializeApp`, call
   `FirebaseAppCheck.instance.activate(...)` with the web site key, and use
   `AndroidProvider.debug` while developing.
4. Watch the App Check metrics for a few days, then click **Enforce** for
   Firestore.

The security rules already protect the data. App Check adds a second lock,
so do it before real tenants' data goes in, not before the first test.

## Test the security rules

All the security is in `firestore.rules`. The suite in `rules_test/` checks
it against the local Firestore emulator: roles, write-once payments, audit
entries, approvals, closed months and one-time invites. It needs Java and
Node, and never touches a real project.

```bash
cd estates/rules_test
npm install
npm test
```

Run it after every change to `firestore.rules`, before deploying.

## Rules the code keeps

| Rule | Where |
|---|---|
| Money is whole **santim in `int`**, never `double` | `lib/models/money.dart` |
| Payments/invoices/expenses are **never edited or deleted**. Corrections are reversal entries | `lib/models/payment.dart`, `firestore.rules` |
| Every money write is committed **with its audit entry**, enforced by `existsAfter()` in the rules | `lib/data/firestore_repository.dart`, `firestore.rules` |
| Issuing a month's invoices twice can't duplicate them (deterministic ids) | `lib/domain/invoice_generator.dart` |
| Expenses ≥ the approval threshold wait for an owner | `EstatesState.addExpense`, `firestore.rules` |
| Tax rules are data (`TaxRules.ethiopia2025`), not code scattered across screens | `lib/domain/tax_rules.dart` |
| No tax figure is shown while ownership is unset | `estimateRentalTax` |
| A pay run is sealed once per month — the id **is** the month — and only the three "paid over" records may be added afterwards | `lib/models/pay_run.dart`, `firestore.rules` |
| The app never chooses a filing date, and never claims a return was filed — only what it worked out and what was handed over with a receipt | `lib/domain/tax_center.dart` |
| Once two owners seal the opening position, the start date, every account's balance on it and every tenant's opening balance are frozen — corrections are visible entries | `lib/models/opening_seal.dart`, `firestore.rules` |

## Tax: what the app assumes, and what it doesn't

* Rental income tax, Proc. 1395/2025: company **flat 30%**. Individuals use
  progressive annual brackets, **0% up to 24,000 rising to 35% over 168,000**,
  each co-owner taxed on their own share.
* VAT, Proc. 1341/2024: **15%** on commercial units when the owner is
  VAT-registered. Residential rent is treated as exempt.
* VAT is counted **by invoice month**. Input VAT comes from expenses marked
  "VAT invoice received".
* Fiscal year assumed to start **8 July** (Hamle 1).

* Employment income tax uses monthly brackets, **0% up to 2,000 rising to 35%
  over 14,000**, with pension at **7% from the employee and 11% from the
  building**. Both are editable in Admin, and the bands above 7,000 need the
  accountant's confirmation before the first pay run.

**Not decided by the app:** which expenses are deductible, filing deadlines,
withholding, penalties. The building's accountant must confirm all of the
above before anyone relies on the estimates.

## Connect Firebase

Until this is done the app opens on the in-memory sample building and nothing
is saved: `lib/firebase_options.dart` throws on purpose and `main.dart`
catches it. Work through this once, in order. **Run every command from this
`estates/` folder.**

### 0 · Check who you are

```bash
firebase login:list
```

If that is not the Google account that should own the building's ledger:

```bash
firebase logout
firebase login
```

Worth getting right before anything else — the project you create belongs to
whoever is logged in, and moving a Firebase project between accounts later
means adding the other account as an IAM owner in Google Cloud.

Then install the tool that writes the Dart config:

```bash
dart pub global activate flutterfire_cli
```

If `flutterfire` is then "command not found", add pub's bin to your PATH:

```bash
echo 'export PATH="$PATH:$HOME/.pub-cache/bin"' >> ~/.zshrc && source ~/.zshrc
```

### 1 · Create the project

In the [Firebase console](https://console.firebase.google.com): **Add
project** → name it something like `mystic-ledger-estates`.

Create a **new** project. Do not reuse the personal Mystic Ledger one: a
project has exactly one Firestore rules file, and each deploy replaces it, so
sharing a project means one app's rules overwrite the other's.

Google Analytics is not needed; leave it off.

### 2 · Create the Firestore database

**Build → Firestore Database → Create database.**

- Start in **production mode**. The rules in this folder are what protect the
  data, and they are deployed in step 5. Test mode would leave it open to the
  world for 30 days.
- Pick the **location** carefully — *it cannot be changed afterwards.* For a
  building in Addis Ababa, `europe-west1` (Belgium) is the closest
  low-latency choice; `eur3` if you want a multi-region. This is the one
  decision in the whole list you cannot undo.

### 3 · Turn on sign-in

**Build → Authentication → Get started → Email/Password → Enable.**

Email/Password is the only provider this app uses — `sign_in_screen.dart`
calls `createUserWithEmailAndPassword`, `signInWithEmailAndPassword` and
`sendPasswordResetEmail`, and nothing else. Leave "Email link" off.

### 4 · Write the config into the app

```bash
flutterfire configure --project=<your-project-id>
```

Pick the platforms you will actually use — **web** at minimum, plus
**android** if you will hand the finance staff an APK. This registers an app
per platform and rewrites `lib/firebase_options.dart`.

The values it writes are not secrets: a Firebase web config is public by
design, and the Firestore rules are what keep data safe. (`android/app/google-services.json`
and `ios/Runner/GoogleService-Info.plist` are gitignored anyway, as
per-machine files.)

### 5 · Deploy the rules

```bash
firebase use <your-project-id>
firebase deploy --only firestore:rules
```

This is the step that makes the ledger safe to put real data in. Nothing
should go in before it. Confirm it in the console under **Firestore →
Rules**: the file shown there should match `firestore.rules`, ending with the
`userBuildings` block.

### 6 · Check it actually connected

```bash
flutter run -d chrome
```

You should land on the **sign-in screen**. If you see the sample building
instead, `Firebase.initializeApp` threw and `main.dart` fell back — check the
console output for the reason and that step 4 rewrote `firebase_options.dart`.

Then create your account. You become the building's first owner, and the
setup wizard opens.

### 7 · Put the building in

Follow **Moving an existing building in** below. The order matters: the app
refuses a bank account before the start date is set, and refuses shares that
do not total exactly 100%.

### 8 · Redeploy the web app

The live site is still serving the build that falls back to the demo, so it
needs rebuilding against the real config:

```bash
flutter build web --release
vercel link --yes --project mystic_ledger-estates --cwd build/web
vercel deploy --prod --yes --archive=tgz --cwd build/web
```

See "Or on Vercel" above for why `--archive=tgz` and the re-link are needed.

### Before you share the URL

The site is public and signup is open: anyone can create an account, and a
signed-in stranger with no building lands on the setup wizard and can create
one of their own. The rules keep them out of *your* building — reads require a
`members/{uid}` document — so your data is safe either way, but junk
buildings would sit in your project against the free quota.

Three ways to handle it, in increasing effort: accept it (the rules hold),
turn Vercel Deployment Protection back on until the owners are invited, or
set up **App Check** (see Release → App Check) before real tenant data goes
in.

### If something goes wrong

| symptom | cause |
|---|---|
| App shows the sample building after step 4 | `initializeApp` threw — read the console; usually `firebase_options.dart` was not rewritten |
| `PERMISSION_DENIED` on every read | rules not deployed (step 5), or your account has no `members/{uid}` document in that building |
| `firebase deploy` says no project active | `firebase use <project-id>` first, from this folder |
| `flutterfire: command not found` | pub's bin is not on PATH — see step 0 |
| Deploy succeeds but the live site still shows the demo | you rebuilt but did not redeploy, or deployed from the repo root instead of `build/web` |

## Put it on the web (free)

Stakeholders can open Estates in a browser. Firebase Hosting is included
in the free Spark plan.

```bash
cd estates
flutter build web --release
firebase deploy --only hosting      # → https://<estates-project>.web.app
```

`index.html` and the app's main script are served with `no-cache`, so
everyone gets a new release on their next visit. Images and fonts are
cached for a week.

### Or on Vercel

```bash
cd estates
flutter build web --release
npx vercel deploy --prod build/web
```

**Which build you are shipping matters**, because there are two of them and
they go to different paths:

| | URL | serves |
|---|---|---|
| the site | https://estates-app-seven.vercel.app | landing page `/`, demo page `/demo`, demo app `/demo/app/`, real app `/app/` |
| superseded | https://mysticledger-estates.vercel.app | the old standalone demo, still up, no longer deployed to |

Everything ships from **`landing_page/`** — one deployment, one Vercel project
(`estates-app`), three things inside it. The demo and the real app are separate
Flutter builds that differ only by a `--dart-define`, so they must be built
separately and copied to separate directories.

**The real app**, at `/app/`:

```bash
flutter build web --release --base-href=/app/ \
  --dart-define=ESTATES_PUSH_URL=https://clarion-push.vercel.app \
  --dart-define=ESTATES_VAPID_KEY=PASTE_THE_WEB_PUSH_KEY
rm -rf landing_page/app && cp -R build/web landing_page/app
```

**The demo**, at `/demo/app/` — a different base href, the flag, and
deliberately none of the push defines:

```bash
flutter build web --release --base-href=/demo/app/ --dart-define=ESTATES_DEMO=true
rm -rf landing_page/demo/app && mkdir -p landing_page/demo && cp -R build/web landing_page/demo/app
```

**Then deploy once**, with whichever of the two you rebuilt now sitting beside
the other:

```bash
vercel link --yes --project estates-app --cwd landing_page
rm -f landing_page/.env.local
vercel deploy --prod --yes --archive=tgz --cwd landing_page
```

Two Flutter builds side by side is 83MB, and a deploy that big has failed here
— the upload finishes and the finalise call dies with `fetch failed`. So
`landing_page/.vercelignore` drops `*.symbols`: Flutter writes a symbolication
map beside each canvaskit variant, 16MB across the two builds, that nothing
fetches at runtime. If a deploy still fails that way, retry — and don't drop
`--archive=tgz`, because the per-file path has returned "Not authorized" here.

Both `landing_page/app/` and `landing_page/demo/app/` are gitignored build
output, so **whichever you do not rebuild is whatever was last copied there**.
Check the base href in each `index.html` before deploying if in doubt — and
note the demo build has no Firebase config compiled into it at all
(`ESTATES_DEMO` is a compile-time const, so the whole initialisation branch is
tree-shaken), which is a quick way to tell the two `main.dart.js` apart.

The two push defines are optional and the build is fine without them — it
simply never registers a device or asks for a send. `ESTATES_PUSH_URL` is
where `server/` is deployed (see `server/README.md`); `ESTATES_VAPID_KEY`
comes from Firebase console → Cloud Messaging → **Web Push certificates**, and
on the web `getToken` returns null without it and says nothing. Leave both off
the demo build: the sample building has nobody to notify.

The re-link is not optional. `flutter build web` wipes `build/`, taking any
`.vercel` link inside it with it, so a deploy goes to whichever project was
linked last — which is how the real app once ended up on the demo's URL. The
`rm` is for the live `VERCEL_OIDC_TOKEN` that `vercel link` writes into
`landing_page/.env.local`; `landing_page/.vercelignore` already keeps it out
of the upload, and deleting it means not relying on that.

Run both from `estates/`, not the repo root. The root `vercel.json` and
`.vercelignore` belong to the **landing page**: they rewrite every request
into `landing_page/` and ignore `build/`, so deploying from the root would
serve the wrong site or nothing at all.

`web/vercel.json` is copied into `build/web` by every build, so the
deployed directory carries its own config: a catch-all rewrite to
`index.html` (Vercel serves real files first, so only unmatched paths hit
it) and `no-cache` on `index.html`, the bootstrap and the service worker
so a new release is picked up. Only `canvaskit/` is cached hard, because
Flutter versions that directory per engine release.

It is live at **https://mysticledger-estates.vercel.app** (project
`mystic_ledger-estates`).

Three project settings make this work. They are not obvious, so don't
"tidy" them away:

- **Root Directory is empty.** It used to be `estates`, which breaks a
  prebuilt upload: there is no `estates/` inside `build/web`.
- **Ignored Build Step is `exit 0`.** The project is linked to this GitHub
  repo and auto-deploys `main`, but Vercel has no Flutter toolchain, so a
  git build cannot produce the app — and with an empty Root Directory it
  would build the repo root and publish the **landing page** over Estates.
  `exit 0` cancels every git-triggered deployment. CLI deploys are
  unaffected; that is the only way this project ships.
- **Framework is None**, with no build or output command: the upload is
  already built.

`flutter build web` rewrites `build/`, so the `.vercel` link inside
`build/web` is lost on the next build. Re-link with
`vercel link --yes --project mystic_ledger-estates --cwd build/web`, or
link `estates/` itself if you want it to stick.

Deploy with `--archive=tgz`: without it the CLI uploads several thousand
files one by one and can stall for an hour on `canvaskit/` and `assets/`.

Until `flutterfire configure` has been run, `firebase_options.dart` throws
on purpose and `main.dart` catches it, so a deployed build opens on the
in-memory **sample building**. That is a working demo, not the real
ledger — nothing a visitor types is saved.

## Moving an existing building in

Do it in this order. It is not arbitrary — the app refuses some steps until
an earlier one is done, because the figures would otherwise be anchored to
nothing.

1. **Sign up.** The first account becomes the building's first owner.
2. **Setup wizard** — name, city, then the floor groups. For the building the
   design was drawn for, press **Use "Mixed-use B + G + 10"**: one basement
   of 7 parking bays, 3 ground-floor offices, an office on 1, 4 apartments
   each on 2–8, the penthouse on 9 and the roof terrace on 10. 34 units and
   7 bays, named `P1`…`P7`, `G-01`…`G-03`, `1-01`, `2-01`…`8-04`, `9-PH`,
   `10-T`.
3. **Admin → Building & Company** — name, TIN, VAT registration number, legal
   form, and the **start date**. Do this before anything else: an opening
   balance needs a day to be true on, and the app will refuse to add a bank
   account until it has one.
4. **Admin → Tax Rates** — have the accountant confirm every rate and
   threshold before a single figure is filed. They are the app's reading of
   the law, not advice.
5. **Admin → Bank Accounts** — each account and cash box, the **last 4 digits
   only**, and what each held on the start date.
6. **Members & Audit** — invite the other owners, the finance staff and the
   accountant. They sign up with the code you send them.
7. **Admin → Shareholders** — each owner's share. It will not save until they
   add up to exactly 100%, and only owners can hold one.
8. **Admin → Tenants & Leases**, or **+ Paste a tenant list** — the leases,
   with end dates, who withholds tax at source, and what each tenant owed on
   the start date. Every row is shown with its problems marked before
   anything is saved.
9. **Admin → Staff** — the guards, the cleaners and the manager with their
   monthly salary. Payroll then works out each person's income tax and both
   pension shares every month; nobody does it by hand.
10. **Admin → Seal** — two owners confirm the opening position. After that the
    start date, what each account held on it and what each tenant owed can
    only be corrected with a visible entry, never edited. The same card backs
    the whole ledger up to JSON; do that first and keep the file.
11. **Rent & Invoices** — issue the current month's invoices.

### The tenant list

`tenant_list_template.csv` in this folder has a row per unit in the building
above, so whoever fills it in supplies the values and not the structure.
Columns, any order, case-insensitive:

| column | required | notes |
|---|---|---|
| `unit` | yes | must match a unit id, e.g. `G-01`, `2-01`, `9-PH` |
| `tenant` | yes | person or company |
| `rent` | yes | monthly, **before** VAT |
| `phone` | no | for reminders and receipts |
| `due_day` | no | 1–31, defaults to 1 |
| `start` | no | `YYYY-MM-DD` |
| `end` | no | `YYYY-MM-DD`; drives the expiry alerts |
| `deposit` | no | held, not income |
| `opening_balance` | no | what they owed on the start date |
| `withholds` | no | `yes`/`no` — does this tenant withhold tax at source |

`opening_balance` is owed in the app but is not counted as this month's rent
or as taxable income, and it is dated on the building's start date rather
than the day you type it.

Delete the rows for units that are empty — an unleased unit simply has no
lease, and the floor map will show it as vacant.

## Roadmap

| Phase | Status |
|---|---|
| 1 · Screens, ledger logic, rules, sample building | done |
| 2 · Sign-in, building setup wizard, invites, roles | done |
| 3 · Units & leases, move-outs, opening balances, CSV import | done |
| 4 · Collections: month-start invoice prompt, pay several months at once, fill a payment from a bank SMS, reminders and receipts via SMS/WhatsApp | done |
| 5 · Reports & CSV exports, closing months, accountant's deadlines, Ethiopian calendar, Admin page with editable tax rates | done (rates & dates still need the accountant's sign-off) |
| 6a · Offline use, web hosting config, security-rules test suite | done |
| 6b · Amharic UI, app identity, release signing, App Check guide | done |
| 6c · Dark mode | dropped for now (every screen uses fixed colours; low value for a daytime ledger) |
| 7 · The twelve-step build-out against `design/`: building settings, floors & units, shareholder shares, bank accounts, leases & expiry alerts, withholding both ways, two-owner approval, staff & payroll, the Tax Center, the founding charter, the seal & backup, the Overview | done |
| 8 · Move the real building in | next — needs Firebase, the owners' decisions and the accountant's dates |

## Admin page (owners)

Everything a building can be configured with, in one place. Other roles
see it read-only, so stakeholders know which rules the numbers follow.

* **Building:** name, city, VAT registration, expense-approval limit
* **Tax rates:** company rate, VAT rate, individual brackets. Change them
  when the law changes, or reset to the built-in
  Proc. 1395/2025 / VAT Proc. 1341/2024
* **Ownership:** company or co-owners with shares
* **Books:** close a finished month (locks entries dated in it, enforced by
  the rules) or reopen the latest one
* **Deadlines:** the accountant's filing and payment dates. The app ships
  with none.
* **Staff:** who is on the payroll and what they earn. Nobody is deleted — a
  sealed pay run names them; give a last day instead
* **Seal:** two owners lock the opening position — the start date, what each
  account held on it and what each tenant owed. Back everything up to JSON
  from the same page first
* **Members:** shortcut to invites and roles

## Staying on the free plan

Estates is built for Firebase's free **Spark** plan: no Cloud Functions,
no Cloud Storage, no SMS gateway.

* Monthly invoices are issued from the app. The Overview asks the first
  owner or finance member who opens it in a new month.
* Reminders and receipts open the phone's own SMS or WhatsApp with the
  message written; a person presses send.
* Bank alerts are pasted into the payment sheet, not read automatically.
* Not yet supported (would need Storage or Blaze): receipt photos,
  fully automatic invoicing at midnight, automatic SMS.

## Layout

```
lib/
  models/      plain data + Firestore mapping
  domain/      pure logic: tax, invoice generation, balances (unit-tested)
  data/        repository interface, Firestore + in-memory demo implementations
  state/       EstatesState — one place that derives every number on screen
  screens/     Overview, Floors & Units, Rent & Invoices, Expenses, Tax, Members
  widgets/     Slip, GoldFigure, Stamp, Observation … (the grimoire kit)
  theme/       palette + type, same values as Mystic Ledger
```
