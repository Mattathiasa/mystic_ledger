# Tewekay Profile — where the work stands

Hand this to a new session along with `CLAUDE.md`. `CLAUDE.md` is the
permanent architecture and house rules; this file is the moving picture:
what was asked, what is done, what is left, and what is blocked on Matty.

Last updated after commit `60b4316` (8 Dec 2026).

---

## 1 · The state of the tree

```
60b4316  feat(estates): the reminder about a lease ending is yours to set   ← HEAD
204103a  feat(estates): every date in both calendars, and dates entered in either
097e68b  feat(estates): rent quoted before and after VAT, from one rule
1838608  feat(estates): all five own TAMSS, and the books are kept by two
e0afee6  fix(estates): Tewekay back on its own URL, and the rebrand finished
e338a2b  feat(landing): …Amharic i18n            ← Matty's own landing-page work
6d4a18f  feat(estates): rebrand to Tewekay Profile and build the landing page
```

**`204103a` and `60b4316` are not pushed yet.** Push them.

Also dirty in the **repo root** (not `estates/`): four regenerated plugin
registrants and `pubspec.lock`, left by `flutter pub get` after the SDK
upgrade. They are incidental churn, not part of any feature — commit them on
their own or leave them.

### Gates

```
cd estates
flutter analyze   # 0 errors; 28 infos, all the same material_ui deprecation
flutter test      # 341 passing
PATH="/opt/homebrew/opt/openjdk@21/bin:$PATH" npm --prefix rules_test test   # 102
```

`firestore.rules` has not changed this session, so the rules suite has not
needed re-running since it last passed at 102.

**About those 28 infos.** Flutter 3.50 deprecates `package:flutter/material.dart`
in favour of a separate `material_ui` package (1.13.0, published 7 Dec 2026).
Nothing is broken; the library still exports everything. The decision was to
**defer** the migration — 27 files of churn onto a package days old, for no
user-visible gain. The consequence is that `flutter analyze` is no longer
silent, which weakens the "fix infos too" rule. Read the gate as **0 errors
and no new infos beyond that one deprecation**. The root app has 69 of the
same.

---

## 2 · Matty's nine requests, and where each stands

| # | Asked for | State |
|---|---|---|
| 1 | The URL should open the app, with an APK download and the web app | **Half done.** URL fixed (`e0afee6`). Download section not built — see §3. |
| 2 | Fiscal year in Ethiopian: Hamle 1 2018 – Sene 30 | **Done** (`204103a`) |
| 3 | A resignation date for staff | **Done** (`1838608`) |
| 4 | Lease start/end from Finance, configurable and editable | **Already existed** — see note below |
| 5 | Almaz an owner, not a stakeholder | **Done** (`1838608`) |
| 6 | Netsanet on finance now, an outsourced one later | **Done** (`1838608`) |
| 7 | Dates in both calendars, editable per month in Admin | **Done** (`204103a`) |
| 8 | Rent shown before and after VAT | **Done** (`097e68b`) |
| 9 | Alert N days before a lease ends, N set in Admin | **Done** (`60b4316`) |

**On #4 — nothing was built, and that is the right answer.** The lease form
already exposes both dates (`lib/screens/lease_form.dart:167,180`),
`EstatesState.saveLease` already requires only `role.canWrite`, and Admin's
lease rows are already gated on `state.role.canWrite`
(`_LeasesSection`, `admin_screen.dart`). Finance can edit lease dates from
Admin *and* from Floors & Units today. The plan assumed owner-only and was
wrong. Don't "fix" it again.

**On #5 and #6 — one thing the cast change cost.** With five owners and two
finance members, the sample building contains **no stakeholder**, so the
three roles can no longer all be tried by tapping a member on Members &
Audit. Two tests that needed a read-only member now create one with
`changeRole` instead. If Matty wants the read-only role demonstrable again,
that needs a stakeholder added back — his call, not an oversight.

**On #9 — why a second number rather than reusing `leaseAlertDays`.** Ninety
days is right for a list an owner scans and wrong for a phone: nobody acts on
a lease three months out. `TaxRules` now carries `leaseNotifyDays` (30) and
`alertHour` (8) beside it, both in Admin, both validated — a reminder cannot
arrive before the alert it reminds about.

---

## 3 · What is left

### A · The download section (request #1)

The landing page's CTA block (`landing_page/index.html` ~line 686) has
"Log In to Web App" and "Open on Android" but no APK download. Add a section,
strings in **both languages** — `landing_page/i18n.js` holds them, keyed, with
an `en` and an `am` block.

Decided with Matty: **the APK goes to a GitHub Release**, not the repo — it is
~40MB and the repo is public. `gh release create`, then the landing page links
to the asset.

**The section is live.** Built in `43267ce`, deployed, and verified on
https://estates-app-seven.vercel.app — both languages, with `/app/` still
booting and its `main.dart.js` hashing equal to the local build. Its download
button points at the repo's **releases page** for now, which has Mystic
Ledger's v1.0.0 and v1.1.0 but nothing for Tewekay yet. When an APK exists:

```
gh release create tewekay-v0.1.0 <path-to.apk> --title "Tewekay Profile v0.1.0"
```

and point the button at the asset rather than the page.

**An APK now builds** — `build/app/outputs/flutter-apk/app-release.apk`, 58MB,
after the desugaring fix in `a33199c`. It was **not** published, on purpose:
`apksigner` reports its signer as `CN=Android Debug`, because there is no
`android/key.properties`, and a debug-signed APK is fine for passing round but
wrong on a public download page and rejected by Play outright. So the keystore
really does come first, and the `keytool` line is at `README.md:38-57`. That
decision — publish a debug-signed build now, or create the upload keystore
first — is Matty's; the APK is sitting there either way.

### A2 · The demo, and the link to send (done)

Matty asked for *"a demo page to show the stakeholders and the link available
from the landing page"*. **The link is https://estates-app-seven.vercel.app/demo.**

| path | what |
|---|---|
| `/demo` | the page: open it, who you are, five screens, and that it is all invented |
| `/demo/app/` | the sample building itself, `--dart-define=ESTATES_DEMO=true` |

Four things worth knowing about it:

- **`demo.html` now carries the full Three.js/GSAP treatment** — reversing
  the earlier "stays light" decision, on Matty's explicit ask for the same
  award-winning feel as the landing page. `scene.js` is new: the reusable
  third of `app.js` (the Three.js tower, the custom cursor and magnetic
  buttons, and the generic section-reveal pattern), which `app.js` now
  imports instead of defining inline — `index.html`'s own behaviour is
  unchanged, just reorganised. `demo.html` imports the same three pieces,
  plus its own `demo.js` choreography: a gentler scroll/camera story, and a
  new `setGlow(role)` on the scene controller that washes every floor gold,
  emerald or dimmed as the three role cards come into view (hover above
  `.roles-grid`'s 960px breakpoint, scroll below it — the grid is a fixed
  3-column row above that width, so scroll position alone can't tell the
  cards apart there).
- **`lang.js`** now holds the language choice in `localStorage`. It used to be
  a local variable in `app.js`, so switching to Amharic and clicking through
  to another page lost it.
- **"Book Demo" never opened a demo** — it opens a walkthrough-request form.
  Those buttons say "Book a Walkthrough" now. Don't let the word drift back.
- **The demo build has no Firebase config compiled into it**, because
  `ESTATES_DEMO` is a compile-time const and the whole initialisation branch is
  tree-shaken. It cannot reach the real database even by accident — and it is
  the quickest way to tell the two `main.dart.js` files apart.

The sample building gained one `[Stakeholder]` member so the read-only role can
be *looked at* rather than only described: tap the row in Members & Audit and
every button that writes anything disappears. What the demo still leaves blank
on purpose is the building's own TIN and start date, so Admin's eight-step
strip still has something real to ask for — `test/setup_progress_test.dart`
says so, so don't fix either one. `ownership` is no longer one of the blanks:
it's `OwnershipType.company` now, settling the open question `CLAUDE.md`
carried since the start (the owners confirmed TAMSS is a business).

Redeploying it is in `README.md` → "Put it on the web": build both web apps
into their two directories, then deploy `landing_page/` once. Whichever you do
not rebuild is whatever was last copied there.

**Verified in a browser, not just by curl**: the page renders in the site's own
design, the language chosen on `/` carries through to `/demo` (that is
`lang.js`), the app boots into TAMSS as Tizita behind the gold banner, and
tapping `[Stakeholder]` in Members & Audit strips every ⋮ menu, "+ INVITE
MEMBER" and "+ RECORD PAYMENT" while leaving every figure and "EXPORT REPORT"
in place — which is exactly what the page claims happens.

**A cold load fetches about 4MB** over the wire (a megabyte of
`main.dart.js`, nearly three of `canvaskit.wasm`), and Flutter paints nothing
until both have landed — twenty seconds of white page on a slow connection.
There is now a **loading splash** in `web/index.html`, which both builds copy,
so the real ledger and the demo get the same wait. It uses the app's own
parchment and gold and no webfont, so its removal is not a change of scene; it
sweeps rather than showing a percentage, because nothing there knows how far
along the download is.

It goes when Flutter mounts `flutter-view` (or `flt-glass-pane` — which one
appears has changed between versions, so both are watched; Flutter announces
no first frame). **The 30-second timeout is the important part**: if a future
Flutter mounts neither, the splash overstays rather than hiding a working app.
If you ever see it linger, that is the name having changed, not the app.

### B · Push notifications (the earlier plan's Step 6)

**Three of the four pieces are now built.** What is left is the Dart side.

| piece | state |
|---|---|
| device-token rules + tests | **done**, `388d5fa` — 7 tests, 109 passing |
| the sending server | **done**, `81cdef3` — `estates/server/`, 9 tests |
| the web service worker | **done**, `5f567b4` — `web/firebase-messaging-sw.js` |
| the app: register a token, ask for a send | **done**, `470cd3c` — 7 tests, 348 passing |

`estates/server/README.md` is the full account of the server: three kinds of
notification and no more, the caller never supplies the words, and the three
env vars Matty must set on its Vercel project (including a service-account
key, which is a full admin credential and belongs nowhere near the repo).

The worker is hand-written and sits at `web/firebase-messaging-sw.js`. The
Firebase JS SDK looks for it at the **origin root**, and on the live site the
app is at `/app/` — so `landing_page/vercel.json` rewrites the root path to
the copy inside `app/`. A rewrite, not a second committed copy, so there is
one file to keep in step with `firebase_options.dart` (whose web block is
repeated inside it, because a worker cannot read the Dart app's memory).

**No code is left.** What remains is three things only Matty can do, and
until all three are done the app simply never pushes — which is why nothing
is broken in the meantime:

1. **Deploy `estates/server`** as its own Vercel project and set its
   environment variables. The service-account key comes from Firebase console
   → Project settings → **Service accounts** → Generate new private key. It is
   a full admin credential that bypasses `firestore.rules` entirely, so it
   belongs in Vercel's environment and nowhere else. `server/README.md` has
   the commands and the variable names.
2. **Generate a VAPID key** — Firebase console → Cloud Messaging → **Web Push
   certificates**. On the web `getToken` returns null without it and says
   nothing, which is why `push.dart` checks for it and logs instead.
3. **Rebuild the web app with the two defines** and redeploy:
   `--dart-define=ESTATES_PUSH_URL=…` and `--dart-define=ESTATES_VAPID_KEY=…`.
   The recipe in `README.md` carries them. Leave both off the demo build.

How the app side works, for whoever reads it next:

- `lib/services/push.dart` registers the device, follows token refreshes,
  shows a foreground message through the plugin `LocalAlerts` has already
  initialised (Android will not display a notification to an app that is
  open), and routes a tap to the screen the server named.
- `EstatesState` takes a `Nudge` and calls it after a write somebody else has
  to act on — **and only then**. A spend under the approval limit needs no
  decision, and one owner's approval out of two decides nothing yet, so
  neither wakes anybody. There are tests for both.
- `PushKind` lives in `lib/domain/push_kind.dart`, not beside the service, so
  the state can name a kind without the whole widget tree pulling in
  `firebase_messaging`.
- The nudge **never throws**, and is null on the demo and in any build with no
  `ESTATES_PUSH_URL`.
- The channel is `tewekay_approvals`, separate from `estates_alerts`, so a
  phone can silence rent reminders without silencing an approval somebody is
  waiting on.

The design decisions below are settled:

- **FCM is free on Spark.** What Blaze gates is Cloud Functions, so the usual
  "Firestore trigger → send push" is out. Sending is an authenticated HTTPS
  call any server can make, and `firestore.rules:270` already reserves a
  server-written path with the comment *"a Vercel Function holding a service
  account key"*. Push reuses that.
- **Device tokens go under `userBuildings/{uid}/devices/{id}`** — built in
  `388d5fa`, with its own rules block and tests. **Not** on `members/{uid}`:
  `firestore.rules` has `allow update: if isOwner() && uid != request.auth.uid`,
  so a member cannot write their own member document, deliberately.
- **The server is its own Vercel project** (`estates/server`), Node +
  `firebase-admin`, service-account key in Vercel env only. It cannot go on
  the landing-page project: the root `vercel.json` uses a legacy `builds`
  array and a catch-all route with no filesystem handler, so `/api/*` there
  rewrites into `/landing_page/api/*` and 404s.
- `firebase_messaging` must be version-matched to the **2.x/4.x** Firebase
  generation in `pubspec.yaml` — so `^14.9.x`, not the 15.x line.
- Web push needs a hand-written `web/firebase-messaging-sw.js` and a VAPID
  key; Flutter's own service worker is a self-unregistering stub.
- **iOS push is deferred** behind a documented switch. iPhone users get the
  installable web app (PWA push works from iOS 16.4) at no cost. APNs needs a
  paid Apple membership.
- **The honest limitation, which belongs in the docs:** with no database
  trigger, the *app* asks the server to send. If that call fails the write
  still succeeds and the push does not — so the in-app list stays the source
  of truth and the push is only a nudge. Same bargain `_IssueBanner` already
  makes.

On-device scheduled alerts (rent days, filing dates, leases ending) are
**already built** — `lib/domain/alerts.dart` + `lib/services/local_alerts.dart`,
free, offline, no server. Push is only for what a device cannot know by
itself: *somebody else did something that needs you.*

### C · Android and iOS as real apps (the earlier plan's Step 4)

- Android: `google-services.json` is in place and the Gradle plugin applied
  (`27c5c7e`). Still needed: the **upload keystore**. Without
  `android/key.properties`, `build.gradle.kts` silently falls back to the
  **debug key**, so a "release" AAB builds happily and Play will reject it.
  `README.md:38-57` has the `keytool` line.
- iOS: `GoogleService-Info.plist` is in place. Still needed: uncomment
  `platform :ios, '15.0'` in the Podfile (commented out while the project
  targets 15.0 — the usual first `pod install` failure), then `pod install`.
  Never built here.

---

## 4 · Blocked on Matty

1. **Android builds fail machine-wide.** `~/.config/flutter/settings` pins
   Flutter's JDK to Homebrew's **openjdk 27**; Gradle 9.3.1 cannot parse it
   ("Unsupported class file major version 71"). Affects both apps in this
   repo. One command:
   ```
   flutter config --jdk-dir /opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
   ```
   That was only half of it. The AGP version was the other half — Flutter
   3.50 refuses to apply its Gradle plugin below **9.1.1** and the project
   pinned 9.1.0; fixed in `66b2c0e`. With both right, the build gets as far as
   resolving dependencies.

   **The third thing is the network.** Gradle's dependency downloads from
   Maven Central time out on this connection — the Kotlin plugin jar alone
   did not finish in 25 seconds. Raising the timeouts gets further:
   ```
   -Dorg.gradle.internal.http.socketTimeout=180000    -Dorg.gradle.internal.http.connectionTimeout=180000
   ```
   In practice **prefixing the PATH is enough** and no `flutter config`
   change was needed:
   ```
   PATH="/opt/homebrew/opt/openjdk@21/bin:$PATH" flutter build apk --release
   ```
   There was a fourth cause underneath all three: **core library desugaring**,
   which `flutter_local_notifications` requires and the app had not enabled.
   Fixed in `a33199c`. Expect the build to take **over half an hour** and log
   nothing for long stretches; that is not a hang.

2. **Firebase sign-up is disabled** — re-probed 10 Dec 2026, still
   `ADMIN_ONLY_OPERATION`. Email/Password *is* enabled, but a probe
   of the sign-up endpoint returns `ADMIN_ONLY_OPERATION` — Google now
   defaults API-created projects to admin-only user creation. The app reaches
   the sign-in screen and **nobody can create an account**, including the
   first owner and anyone joining by invite.
   **Authentication → Settings → User actions → tick "Enable create (sign-up)"**
   Verify with (creates nothing):
   ```
   curl -s -X POST "https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=<web key>" \
     -H "Content-Type: application/json" -d '{}'
   ```
   `MISSING_EMAIL` means it is on. `ADMIN_ONLY_OPERATION` means it is not.

3. **No test account has been created**, deliberately. On the real project the
   first account becomes the first owner, and that is Matty's to claim.

---

## 5 · The live map

**Firebase:** project `mystic-ledger-estates`, on the **shimelesbezawork**
account, Firestore in **eur3**. `.firebaserc` records it. Rules and indexes
deployed, including the `COLLECTION_GROUP` override on `members.uid` that the
building picker needs.

> The database first auto-created itself in **nam5 (US)** when the rules were
> deployed. It was empty and seconds old, so it was deleted and recreated in
> eur3. Firestore enforces a ~5-minute cooldown on reusing the `(default)` id.

**Vercel — three projects:**

| URL | Project | Serves | Built with |
|---|---|---|---|
| mysticledger-estates.vercel.app | `mystic_ledger-estates` | the demo | `--dart-define=ESTATES_DEMO=true`, from `build/web` |
| estates-app-seven.vercel.app | `estates-app` | landing at `/`, app at `/app/` | `--base-href=/app/`, from `landing_page/` |
| mysticledger.vercel.app | `mysticledger` / `mystic_ledger` | the *Mystic Ledger* marketing page | git |

Deploy recipes are in `README.md`. Two traps, both already sprung once:

- **`estates-app` is git-linked.** A push built the repo root — whose
  `vercel.json` publishes the Mystic Ledger landing page — and replaced
  Tewekay with it. Its Ignored Build Step is now `exit 0`. Don't remove it.
- **`flutter build web` wipes `build/`**, taking the `.vercel` link with it,
  so a deploy goes wherever was linked *last*. `build/web` once held the
  Firebase build while still linked to the demo project. **Re-link before
  every deploy**, and delete the `.env.local` that `vercel link` writes (it
  holds a live `VERCEL_OIDC_TOKEN`).

---

## 6 · Things learned the hard way

- **`flutterfire configure` rewrites `firebase.json`** to a single line with
  its own block appended. Nothing is lost, but reformat it. It also needs the
  `xcodeproj` Ruby gem, which the system Ruby lacks — without it, it registers
  the apps and *then* dies before writing `firebase_options.dart`, looking
  like a clean failure after it has already changed the project. Borrow
  CocoaPods' copy rather than installing anything:
  ```
  PATH="/opt/homebrew/opt/ruby/bin:$PATH" GEM_HOME=/opt/homebrew/Cellar/cocoapods/1.17.0/libexec flutterfire configure …
  ```
- **`flutter_local_notifications` needs core library desugaring.** It
  schedules with `java.time`, which arrived in API 26, and its AAR metadata
  refuses to build against an app that has not enabled desugaring — the
  release APK failed on `:app:checkReleaseAarMetadata` with nothing but that
  message, 33 minutes in. `isCoreLibraryDesugaringEnabled = true` plus the
  `coreLibraryDesugaring` dependency, in `android/app/build.gradle.kts`
  (`a33199c`). Pinned to **2.1.4** because that is the version already in the
  Gradle cache, and on this connection a Maven download is not a given.
- **An Android build on this machine takes over half an hour** and the Maven
  downloads time out as often as not. Treat it as a background job, log to a
  file, and do not assume a stalled log means a hung build.
- **The Vercel CLI's output does not survive a pipe** for some subcommands
  (`whoami`, `project ls`, `link`). Redirect to a file and read it.
- **`firebase use` writes no `.firebaserc`** — it stores the alias in the
  machine's own configstore. Write the file.
- **`Money.parse`/`shortDate`/`monthName` live in the widget layer**
  (`grimoire_widgets.dart`); the data layer must not reach into it. The demo
  repository carries its own three-letter month list for that reason.
- Dates on screen now go through **`lib/domain/dates.dart`** —
  `bothCalendars()`, `fiscalYearSpan()`. Don't call `shortDate` directly in
  new code, or the two calendars will drift apart on one screen and not
  another.
- Date *input* goes through **`lib/widgets/ethiopian_date_field.dart`** /
  `pickDate()`, which offers both calendars and stores a plain `DateTime`.
- **Rent and VAT have one rule**: `rentWithVat()` in
  `lib/domain/invoice_generator.dart`, used by the generator itself and every
  screen. A unit that charges no VAT shows **no VAT line**, not a zero.

---

## 7 · House rules (short form — `CLAUDE.md` has the rest)

- Commits authored **Mattathiasa <mattathiasabraham@gmail.com>**. **Never** a
  `Co-Authored-By: Claude` or any Claude trailer. Use
  `git -c user.name=… -c user.email=… commit`.
- One feature per commit, conventional prefixes, push to `main` when asked.
- **Stay on Firebase Spark.** No Cloud Functions, no Cloud Storage.
- **Never invent legal facts.** Tax deadlines come from the accountant; rates
  are data in `TaxRules`, editable in Admin.
- Every new interface string gets an Amharic key in `lib/l10n/am.dart`.
  Watch for duplicate keys — the analyzer catches them as errors.
- Commands written for Matty must contain **no `#` comments** (his zsh breaks).
