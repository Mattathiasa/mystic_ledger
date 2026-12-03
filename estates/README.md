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

The sample building matches the design canvas. On the **Members & Audit**
page, tap a member to see the app as an owner, finance member or
stakeholder. Nothing is saved in sample mode.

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

## Tax: what the app assumes, and what it doesn't

* Rental income tax, Proc. 1395/2025: company **flat 30%**. Individuals use
  progressive annual brackets, **0% up to 24,000 rising to 35% over 168,000**,
  each co-owner taxed on their own share.
* VAT, Proc. 1341/2024: **15%** on commercial units when the owner is
  VAT-registered. Residential rent is treated as exempt.
* VAT is counted **by invoice month**. Input VAT comes from expenses marked
  "VAT invoice received".
* Fiscal year assumed to start **8 July** (Hamle 1).

**Not decided by the app:** which expenses are deductible, filing deadlines,
withholding, penalties. The building's accountant must confirm all of the
above before anyone relies on the estimates.

## Connect Firebase

1. Create a **new** Firebase project for Estates. Don't reuse the personal
   Mystic Ledger project: one project has one rules file, and each deploy
   replaces it.
2. In the Firebase console, enable **Authentication → Email/Password**.
3. `flutterfire configure --project=<estates-project>` (replaces
   `lib/firebase_options.dart`)
4. `firebase use <estates-project> && firebase deploy --only firestore:rules`, run from **this folder**
5. `flutter run`. Create an account, then set up the building in the
   wizard, or join one with an invite code from its owner.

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

1. Run the setup wizard (floors and units).
2. On **Floors & Units → Import tenants**, paste the tenant table from
   Excel or Google Sheets, with columns `unit, tenant, rent` plus optional
   `phone, due_day, start, deposit, opening_balance`.
   `opening_balance` is what the tenant already owed on the day you start.
   It is owed in the app but is not counted as this month's rent or as
   taxable income.
3. On **Rent & Invoices**, issue the current month's invoices.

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
