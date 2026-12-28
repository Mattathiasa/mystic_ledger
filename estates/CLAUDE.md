# Mystic Ledger Estates — notes for Claude Code

A shared ledger for ONE rental building (10 floors, 54 units in the design):
rent invoices, payments, expenses, approvals, rental-income tax and VAT
estimates. Owners, finance staff and stakeholders see the same numbers.
Separate Flutter app inside the `mystic_ledger` repo; it shares no code or
data with the personal Mystic Ledger app (except a copied SMS parser).

## Rules from Matty (always)

- Commits: author **Mattathiasa <mattathiasabraham@gmail.com>**. NEVER add
  "Co-Authored-By: Claude" or any Claude/session trailer. Use
  `git -c user.name="Mattathiasa" -c user.email="mattathiasabraham@gmail.com" commit ...`
- Many small commits, one feature each, conventional prefixes
  (`feat(estates):`, `fix(estates):`, `docs(estates):`, `test(estates):`).
  Push to `main` when asked.
- **Stay on Firebase's free Spark plan.** No Cloud Functions, no Cloud
  Storage, no paid SMS gateway. Month-start invoicing is a prompt in the app;
  reminders/receipts open the phone's SMS/WhatsApp via url_launcher.
- Never invent legal facts: tax deadlines are entered by the accountant
  (Admin → Deadlines). Tax rates are data (`TaxRules`), editable in Admin.
- Keep the Archivist's Grimoire look (same palette/fonts as Mystic Ledger).
  Tilts are for summary cards only — never tilt tables or rows of figures.
- Commands for Matty must have NO `#` comments (his zsh breaks on them).

## App icon

The mark is a gold C around the building (Matty, Dec 2026). The masters are the
SVGs in `design/icon/`; every PNG for web, Android, iOS and macOS is exported
from them. iOS, maskable and `apple-touch-icon` files must stay opaque.
`ic_notification` and `web/icons/badge-96.png` are white silhouettes because
status bars keep only the alpha channel. `landing_page/logo.svg` is the same
mark. The Android vectors and the logo are drawn by hand, so change them too.

## Before every commit

```
flutter analyze          # must be 0 errors; fix infos too
flutter test             # 301+ tests, all must pass
npm --prefix rules_test test  # after ANY change to firestore.rules
```

The emulator needs Java on PATH, which it often is not:

```
PATH="/opt/homebrew/opt/openjdk@21/bin:$PATH" npm --prefix rules_test test  # 102 tests
```

## Architecture (lib/)

- `models/` plain data + Firestore mapping. Money is **int santim**
  (`Santim`), rates are **basis points** — never `double` for money.
- `domain/` pure, unit-tested logic: `tax_rules` (Proc. 1395/2025 brackets,
  30% company, 15% VAT; Hamle 1 fiscal year), `invoice_generator`
  (deterministic ids `<leaseId>_<yyyymm>`, `<leaseId>_opening`),
  `ledger_math` (statuses, oldest-first allocation, month summary, VAT),
  `reports` (+ CSV), `ethiopian_calendar`, `tenant_import`, `sms_payment`,
  `messages` (Amharic/English reminders, receipts), `unit_plan`, `shares`
  (profit split, exact remainders), `accounts` (balances, running-balance
  movements, earmarks), `lease_alerts` (expiry windows, stakeholder digest),
  `payroll` (a month's lines from the salaries and the brackets),
  `tax_center` (the month's returns, the quarters, the yearly reckoning,
  withholding both ways), `setup_progress` (the eight steps and what each
  still needs), `backup` (the whole ledger as one JSON document).
- `data/` `EstatesRepository` interface; `FirestoreEstatesRepository`
  (every money write in ONE batch with its audit entry; `_commit` doesn't
  hang offline; `syncErrors` stream) and `DemoEstatesRepository` (sample
  building, nothing saved — it **expands `mixedUseBGPlus10()`** rather than
  describing the floors again, and its leases are arranged so the demo shows
  withholding, each expiry window and real vacancy; keep it that way, there
  are tests holding the seed to the preset. `9-PH` overrides only its
  *description* to "Tent house" — the id and the type stay, which is why that
  pin still holds). `building_setup.dart` = create building, join by
  invite.
- `state/estates_state.dart` — the single place every on-screen number is
  derived; all write actions check role + closed months here too.
  Re-exports `member.dart` (role permission extension).
- `screens/` Overview, Floors & Units, Rent & Invoices, Bank Accounts,
  Expenses, Payroll, Tax Center, Reports, Members & Audit, Admin; `auth/`
  sign-in, gate, onboarding.
- `l10n/` `tr('English')` / `T('English')`; `am.dart` holds Amharic.
  Add a key there for every new interface string. Data is never translated.
- `firestore.rules` holds ALL security: member-only reads, owner/finance
  writes, write-once payments (reversals instead), audit via
  `existsAfter`, approval threshold, closed months, one-time invites.

## Status (Dec 2026)

Phases 1–6 done: screens, roles, invites, setup wizard, leases, opening
balances, CSV import, multi-month payments, bank-SMS fill, reminders &
receipts, reports & exports, closing months, deadlines, Admin page,
Ethiopian calendar, offline, hosting config, rules tests, Amharic UI, app id
`com.mattathiasa.estates`, release signing. Dark mode deliberately dropped.

`design/` holds the visual spec: 13 `.dc.html` mockups plus `canvas.json`
(9 web screens, 4 mobile). Match their layout, copy, colours and component
shapes. **Every amount and bank in them is sample data** — never seed a figure
or a bank from a mockup.

Names are where the line moved (Matty, Dec 2026). The **demo repository** is
the TAMSS building: Tizita, Mekides, Samuel, Sintayehu **and Almaz** as
owners (five), Netsanet and an outsourced accountant on finance (two), and
Tizita also holds the Building Manager role — `{owner, manager}`, the
multi-role example the redesign wanted. There is no Stakeholder row. That is
deliberate and tested — don't put `[Building name]` back. A **real Firestore
building** still enters its own name, members and shares through Admin and
invites.

Three things the cast is carrying:

- **Five owners, because the demo has to show two-owner approval and the
  seal.** One owner alone can do neither.
- **Shares ARE seeded** — five holders at 20% each (`demo_repository.dart`),
  which is what makes the Overview read "The Five Shares" rather than ask for
  them. `sharesProblem()` requires every shareholder to be an owner.
- **Tizita's note says why she has two hats** — "Opened the ledger · building
  manager" — and her role stamp reads `Owner + Building Manager` from the
  shared `rolesLabel()`.

### "Lease" is called "Rent" on screen

Matty renamed it (Dec 2026): every visible string says **Rent** ("rental" where
English needs a countable noun), and the Amharic says ኪራይ. The code and the
stored names keep `lease` on purpose — the `leases` collection, `leaseId`, the
`'leases'` capability, the audit kind and the invoice ids are data in live
buildings, and renaming them would orphan it. New interface text says Rent.

### Rent by the day

`Lease.period` is `monthly` or `daily` (stored `rentPeriod`; absent = monthly),
and `Lease.rent` is the rent for ONE period — still stored as `monthlyRent`.

- A daily rental **needs a last day**; both ends are charged.
- Its invoices are `InvoiceKind.daily` with `from`/`to` and the id
  `<leaseId>_d<yyyymmdd>-<yyyymmdd>`. `invoicesForMonth` charges the days not
  yet on a non-voided invoice, through the end of the month being issued, so
  it must be given `issued`. Extending a stay invoices only the extra days.
- The rules stop the *same* days being invoiced twice; only the app stops
  *overlapping* ones, because rules cannot list a rental's other invoices.
- The period cannot change once a rental has invoices.
- A stay cut short after it was invoiced: void the invoice, change the last
  day, and the right days come up to be issued.

### Voiding an invoice

`voidInvoice` needs the `invoices` capability, a reason, an open month and
**nothing paid on it** (reverse the payment first). The rules want the audit
entry `void_<invoiceId>` in the same batch, but cannot see payments, so the
nothing-paid check is the app's alone. A void is final, and because invoice
ids are deterministic the same month (or the same run of days) can never be
invoiced again; the dialog says so. Known gap: a month issued at the wrong
rent cannot be voided and reissued at the right one.

### Property tax

A `Deadline` with `kind: propertyTax`, id `property-tax-<Ethiopian year>`.
The amount and date are typed in by a person — the app supplies neither.
Marking one paid needs the government's receipt number, and writes next
year's (same amount, same Ethiopian date) before closing this one. Like a pay
run it moves no money: the payment is an expense in `ExpenseCategory.
propertyTax`, which is never subject to supplier withholding.

### Roles are a set

A member (and an invite) holds a **non-empty set** of `MemberRole`:
`{owner, manager, finance}`, in that enum order. There is no read-only
Stakeholder role — it was deleted, and a stored `role: 'stakeholder'`, an
unknown name or a corrupt list reads as `{finance}`, never Owner
(`readRoles`). Several hats are ordinary: permissions are the union of what
each role grants, and an owner short-circuits to everything. Labels, stamps
and list order all come from the enum index, owner first. The app writes the
`roles` list in that order so an invite's list compares equal to the
membership's with a plain `==` in the rules (`rolesOk()`).

What a manager and what finance may do is the building's own matrix on
`policy/approvals` (seven closed capabilities, defaulting to finance's five
and the manager's day-to-day four). Approval, members, settings, the seal and
closing a month stay owner-only whatever the matrix says.

The matrix shows every page and every action (`kPageControls` and
`kActionControls` in `building_policy.dart`), drawn by the one
`PermissionsMatrix` widget that Admin and the platform desk share.

- **Storage is still the seven capabilities, plus what is taken away**:
  `financeBlocked` / `managerBlocked`. An action with a `parent` needs that
  capability and must not be blocked; a page, or an action without a parent,
  is open unless blocked. So a policy saved before these existed means what it
  always did. Never add a control whose absence would have to mean "allowed
  now, but was not before".
- **Ask `can('payments-record')`, not `can('payments')`.** A new action means a
  row in `kActionControls`, its id in `blockedListOk` in the rules (a test
  compares the two) and its Amharic label.
- **Only three collections are closed to READING**: `staff` and `payruns` with
  the Payroll page, `audit` with Members & Audit. `EstatesState` listens to
  them only while they are open. Every other collection feeds several pages,
  so closing one of those pages hides it in the app only. `messages`, `export`
  and `backup` are app-only too: they write nothing the rules could refuse.
- With payroll hidden, say so; never let a figure read as zero or "not sealed".

### The platform super admin

One person runs the service, not a building: a Firebase Auth **custom claim**
`superAdmin: true`, never a `MemberRole` and never a member document. It is
granted with
`node server/scripts/grant-superadmin.mjs <email> [--revoke]`, which uses the
same service account as the push API. The app reads it once per cold start
(`PlatformSession.read`, one forced `getIdTokenResult(true)` in the non-demo
auth-gate branch) and provides it above `EstatesState`; only that account
gets the **Platform** destination.

The claim opens exactly these doors: read any building (the building doc's
`get` is split from its `list`, both admitting the claim), read every members
list, change any member's roles, and edit the permissions matrix anywhere —
all with the same `rolesOk()`/capability-list validation as owners. It opens
no money door: payments, invoices, expenses, transfers, the seal, closed
months, staff, pay runs and billing (`allow write: if false` still means
false) all refuse it, and so does the building's own `update`. The rules test
`isSuperAdmin()` **first** in every OR where the alternative would be a
`get()` that fails for a non-member, because the claim is already in the
token and costs no read.

What the demo **deliberately leaves blank** is the building's own TIN and
start date — `tin`, `goLiveDate` — so Admin's eight-step strip still has
something real to ask for. `test/setup_progress_test.dart` says so in as many
words. Don't "fix" either of them.

`ownership` is **not** one of the blanks: it's `OwnershipType.company` (Dec
2026 — the owners confirmed TAMSS is a business, not individual co-owners).
Step 1 of the setup strip reads any one of name/TIN/ownership/go-live being
missing as "not done," so `tin` and `goLiveDate` alone keep it that way —
`ownership` being set doesn't complete it on its own.

All twelve steps of the build-out are done:

1. **Building settings** — `tin`, `vatNumber`, `goLiveDate` on `Building`,
   owner-only and validated in rules (10 digits; the go-live date cannot move
   once a month is closed). Legal form and `vatRegistered` already existed.
2. **Floors & units** — one basement level (`floorPrefix` renders −1 as "B"),
   six `UnitType`s, `sizeSqm` and `defaultRent`. `UnitUse` is now **derived**
   from the type. The unit **id is the label**: `G-01`, `2-01`, `9-PH`,
   `10-T`, `P1` — rules check `label == id`. VAT by type: office, terrace and
   parking yes; apartment, penthouse, storage no. Admin section 4 has the
   "Mixed-use B + G + 10" preset (34 units + 7 bays), refused once units
   exist.
3. **Shareholder shares** — `Building.shares`, a list of at most 10, totalling
   exactly 10000 bps, enforced in rules by an **unrolled sum** (rules have no
   fold, which is what caps it at ten). `domain/shares.dart` has
   `sharesProblem`, `splitNet` (last holder takes the remainder so parts
   reconcile exactly) and `formatBps`. Overview has the Five Shares card;
   Admin section 2 edits them.
4. **Bank accounts** — `accounts/{id}` (type current/savings/cash, bank, the
   **last four digits only**, balance on go-live, purpose, earmarks),
   `transfers/{id}` and `reconciliations/{id}`, both **write-once** with their
   audit entry. `Expense.paidFrom` is gone: payments and expenses carry
   `accountId`, and the rules refuse either unless it names an account that
   exists. `domain/accounts.dart` has `accountBalance`, `accountMovements`
   (running balance) and `unreserved`. New screen per `Accounts.dc.html`;
   Admin section 3 configures every account and earmark.

5. **Leases** — `tenantWithholds` on `Lease` (phone and end date already
   existed). `openingBalanceInvoice` now takes `owedOn`, which the state
   passes as the **go-live date**, so the whole opening position lands on one
   day instead of whenever it was typed. CSV import gained `end` and
   `withholds` columns, both validated with their line number. Expiry alerts
   live in `domain/lease_alerts.dart` — three days by default (Matty, Dec
   2026; it was 90/60/30), then expired. The first window is configurable, and
   60 and 30 appear when they fall inside it; a lease already replaced on its unit is skipped. The banner is
   on Overview (which **is** mobile Today) and Floors & Units, and shares a
   stakeholder digest through the existing message sheet. Admin section 5
   lists every lease.

6. **Withholding on a payment** — `Payment.withheldSantim` and
   `withholdingReceiptNo`. Allocations sum to **`settled` (cash + withheld)**,
   not to `amount`, which is why `paidByInvoice`/`statusOf`/`balanceOf` needed
   no change: the invoice reads paid while only the cash moves a balance.
   `withholdingOn()` applies `TaxRules.withholdingRate` to the rent **before
   VAT**. Only a lease with `tenantWithholds` may withhold, a receipt number
   is required when it does and refused when it doesn't.

7. **Two-owner approval and withholding both ways.** A spend at or above
   `approvalThreshold` needs **two different owners** — expenses and transfers
   alike, `approvals` keyed by uid, enforced in rules. One owner alone may
   *refuse*: agreement is needed to spend, not to decline. Supplier
   withholding takes the rate and the goods/services thresholds from
   `TaxRules`; `ExpenseCategory.supply` says which a bill is, salaries
   excluded.

8. **Staff and payroll.** `staff/{id}` (owner-only, never deleted — a sealed
   pay run names them; give a last day instead) and `payruns/{yyyymm}`, where
   **the id is the month**: that is what stops a month being paid twice,
   because a second attempt is a create on a document that already exists.
   `domain/payroll.dart` works out each line from the salaries and the
   brackets; the figures are **stored on the run**, not recalculated, so a
   sealed month keeps saying what was paid after a salary or a bracket
   changes. Employment tax is progressive over `TaxRules.employmentBrackets`;
   pension is a flat 7% from the employee and 11% from the building, both on
   the basic salary. Only the three "paid over" records may be added
   afterwards, each once and each with a receipt number — the repository
   writes **one field** per call so the rules can refuse a second attempt.
   New Payroll screen per `Payroll.dc.html`; Admin section 6 is Staff.

9. **The Tax Center rebuilt** per `Tax.dc.html`. `domain/tax_center.dart`
   holds it all: the month's **four returns** (VAT, supplier withholding,
   employee income tax, pension), the fiscal year's **four Ethiopian
   quarters** for the advances on profit tax, the **yearly reckoning**
   (turnover → allowed expenses → taxable profit → the higher of the rate on
   profit and the minimum on turnover, less the advances and the tax tenants
   withheld), and **withholding both ways**. `reports.taxPackCsv` is the
   "Export for accountant" button. Ownership editing now lives only in Admin,
   which is where the design's "CHANGE IN ADMIN" points.

10. **The founding charter.** Admin is now the eight steps of moving a real
    building in, in the design's order and numbering, with a strip across the
    top saying where each stands — worked out in `domain/setup_progress.dart`
    from what is actually entered, never from a ticked checklist. Four states,
    of which only `needed` blocks the seal (something entered is incomplete or
    contradictory). Vacant units and having no staff never block, because both
    are normal. Each chip scrolls to its section and carries its reason.

11. **The seal and the backup.** `seal/opening` holds the confirmations, keyed
    by uid, and the moment the second one landed. Once sealed, the rules
    refuse to move `goLiveDate`, to change any account's `openingBalance`, and
    to raise any new opening-balance invoice — and the state refuses the same
    three with the reason. `domain/backup.dart` writes the whole ledger as one
    JSON document (santim, ISO dates) to the clipboard: Spark has no storage
    and no export job, so a backup is something a person takes. Nothing reads
    it back, deliberately — a restore that rewrote write-once entries would
    undo the point of them.

12. **Overview and the phone's Today.** One screen, laid out for the width it
    has, in the design's order: what is in the bank today (a card per account,
    plus the total and the last bank check that agreed), then anything needing
    a decision, then the month's rent, the four figures, and the slower
    questions. On a phone it is titled "Today", shows two accounts, the two
    big actions somebody standing in the building needs, and "Who Owes" before
    anything else. "Taxes This Month" is built from `tax_center`, so it and the
    Tax Center cannot disagree. Occupancy bars are coloured by what each floor
    is mostly for, with a key naming only the kinds this building has.

Plus, outside the numbered steps: **every rate and threshold in design
section 7 is now editable in Admin** — withholding and its goods/services
thresholds, minimum turnover tax, the quarterly advance, last year's profit
tax, both pension rates and the alert days (rent ending, on the phone, and
deadlines — each 3 unless an owner changes it). Steps 7 and 8 consumed the
withholding and pension rates, Step 9 the rest. `TaxRules.fromMap` falls
back to the seeded value for every key, so an older stored map still loads.

Things worth knowing:

- **`Building.shares` ≠ `Building.coOwners`.** Shares split the company's
  profit (the Five Shares card). `coOwners` exists only for the `individuals`
  legal form, where each owner is taxed personally — `estimateRentalTax`
  still uses it, with tests. Don't merge them.
- **Rules cannot check that a share's uid is an owner member.** That needs one
  document read per shareholder, past the per-request limit. `sharesProblem()`
  checks it instead; the rules file says so where it matters.
- **`LeaseAlert.whenText` is English only** — it is the sentence the shared
  message uses. On screen the banner builds its own from translatable pieces,
  because "in 30 days" cannot be a translation key. Don't wrap `whenText` in
  `tr()`.
- **A PENDING TRANSFER MOVES NOTHING, but a pending EXPENSE does.**
  `Transfer.counts` is approved-only; `leftTheAccount()` counts pending
  expenses. Not an inconsistency: an expense records money already handed to
  a supplier, which rejecting cannot un-pay, while a transfer between the
  building's own accounts simply does not happen if the owners say no.
- **`Expense.amount` is the bill; `Expense.cashPaid` is what left the
  account.** Supplier withholding is the difference. Balances and the
  movements table use `cashPaid`; the P&L and the VAT use `amount`.
- **Supplier withholding thresholds are per CONTRACT in law, per BILL here.**
  A contract split across several under-threshold invoices is not caught. A
  known limitation, documented at `supplierWithholdingOn`.
- **`Payment.amount` is cash; `Payment.settled` is cash + withheld.** Account
  balances use `amount`, invoices are credited `settled`. Don't "simplify" the
  allocations to sum to `amount` — that is what makes withholding work.
- **An account balance subtracts approved AND pending expenses**
  (`leftTheAccount` in `domain/accounts.dart`), because the cash left when
  finance paid it. `Expense.counts` (approved-only) still drives the P&L and
  every tax figure — don't merge the two. Rejected expenses are excluded on
  the basis that a refused expense was paid back; there is no refund entry
  yet, so that is a known gap.
- **A pay run does not post to the accounts.** It is the calculation; the
  three payments it implies are still entered as expenses from the account
  they left. A deliberate seam — the screen says so — but it means payroll
  figures and account balances are only reconciled by a person.
- **Payday counts as the month being over.** `payRunProblem` takes
  `monthIsOver`, and the state passes "the last day has arrived", not "the
  month has passed", because a building pays its staff on the last day.
- **A pay run is sealed by an owner, including on the demo.** The sample
  building seals last month with the salaries paid and the tax and pension
  still outstanding, so the "Paid over?" card has something to show.
- **`FilingState` draws a line between filed and paid.** The ledger can know
  what it worked out and, for payroll, what was handed over with a receipt.
  It cannot know whether a VAT or withholding return was *filed* — so those
  read "ready to file" for ever, and the screen says why. Don't add a
  "filed" tick without a record behind it.
- **No tax date is the app's.** `deadlineFor()` matches a return to one of
  the accountant's deadlines on a keyword, and shows "date from your
  accountant" when there is none. Matching on words is loose; the
  alternative is the app choosing filing dates, which it must never do.
- **The quarters are Ethiopian months, not three-month blocks.** Q1 is Hamle
  to Meskerem (and so swallows Pagume); the rest are three Ethiopian months
  each. `taxQuarters()` has tests that the four cover the fiscal year with no
  gap and no overlap.
- **Payroll is not added to the yearly expenses.** `YearlyReckoning` reports
  `sealedPayrollCost` beside them so an owner can check the salary expenses
  cover the pay runs; adding both would count payroll twice.
- **`advancesForEndedQuarters` is what is DUE, not what was paid.** There is
  no ledger entry for an advance payment, so the reckoning deducts the
  quarters that have ended and the label says so.

- **The building document's update rule is AT its expression ceiling.** A rule
  may evaluate about a thousand expressions; the unrolled shares sum and the
  tax-rate table have spent that. Adding one more *unconditional* term to it
  (even `a == b`) made Firestore refuse to evaluate the rule at all, which
  reads as PERMISSION_DENIED on a perfectly good write. That is why the seal
  lives in `seal/opening` and not in two fields on the building. If you need
  another building-wide flag, put it in its own document too. A term added
  *inside* an existing short-circuiting chain (as the sealed check on
  `goLiveDate` is) costs nothing when the chain exits early.
- **The seal needs two different owners, with no "one owner" fallback.** Rules
  cannot count owners, so letting one suffice would mean allowing one
  everywhere. A single-owner building must invite a second owner first, and
  the screen says so.
- **A backup is a copy, not an archive format.** Nothing imports it.

- **`Building.isNamed` decides whether a building has a name.** A
  `[placeholder]` is not one. The Overview's title and the setup strip both
  read it, so they cannot disagree; the title interpolates the name and is
  therefore not a translation key, like 'The Four Shares' beside it.
- **"Matched the bank" is a claim only a person can make.** The Overview shows
  it from the most recent reconciliation that agreed, and says "no bank check
  recorded yet" otherwise. Don't infer it from the figures agreeing today.
- **The demo seeds one matched bank check** so that line has something to say;
  its figure is whatever the ledger itself showed on the day, because a sample
  gap would put an unexplained discrepancy on screen.

An audit entry for a decision is keyed **per approver**:
`decision_<expenseId>_<uid>` and `transferdecision_<id>_<uid>`. A fixed id
would let only the first of two approvers through — the rules check
`existsAfter` on their own entry.

Rules note: compare approval maps as **key lists**, not maps. An empty map
literal is not something these rules can call `.keys()` on, and the symptom
is an evaluation error rather than a refusal.

The audit `kind` whitelist in `firestore.rules` is a closed list
(`payment, reversal, expense, approval, invoice, member, setting, lease,
transfer, reconciliation, payroll, seal`). Steps 1, 3, account configuration
and staff reuse `setting`.
Adding a value to `AuditKind` also means adding a case to the colour switch
in `members_screen.dart`, which the analyzer will insist on.

Web: **one deployment, four things inside it.** Everything ships from
`landing_page/` to the `estates-app` project.

| path | what | built with |
|---|---|---|
| `/` | the landing page | `landing_page/index.html`, static |
| `/demo` | the demo page, the link to hand out | `landing_page/demo.html`, static |
| `/demo/app/` | the sample building | `--base-href=/demo/app/ --dart-define=ESTATES_DEMO=true` → `landing_page/demo/app/` |
| `/app/` | the real ledger | `--base-href=/app/` → `landing_page/app/` |

`mysticledger-estates.vercel.app` is **superseded** — the old standalone demo.
Still up, no longer deployed to; `/demo/app/` is the canonical one.

Both app directories are gitignored build output, so **whichever you do not
rebuild is whatever was last copied there**. The two builds differ only by a
`--dart-define`, and the quickest way to tell them apart is that the demo's
`main.dart.js` contains **no Firebase config at all**: `ESTATES_DEMO` is a
compile-time const, so the whole initialisation branch is tree-shaken and the
demo build cannot reach the real database even by accident.

`landing_page/vercel.json` routes it: `/demo` → `demo.html` explicitly (so the
`demo/` directory beside it is never consulted for the bare path), then the two
SPA fallbacks. The `vercel.json` each Flutter build leaves inside its own
directory is ignored by Vercel — only the deploy root's counts — and
`.vercelignore` keeps both out of the upload along with any `.vercel` link.

**`web/index.html` carries a loading splash**, and both builds copy it. A cold
load is ~4MB over the wire and Flutter paints nothing until it has all landed.
The splash removes itself when Flutter mounts `flutter-view`/`flt-glass-pane`,
with a 30s timeout so a renamed element means an overstaying splash and never
a hidden app. Don't give it a percentage — nothing there knows the progress.

**`demo.html` now carries the full Three.js/GSAP treatment, on purpose —
this reverses an earlier decision.** It used to load neither, deliberately,
to stay light for a stakeholder clicking straight through to "Open the Demo."
Overridden explicitly: the ask was for the same award-winning feel as the
landing page, not a lighter version of it. Don't "fix" it back to being
JS-free — that is no longer the intent.

What made the reversal affordable is `scene.js`: the one-third of `app.js`
that never belonged to the landing page alone — the Three.js tower
(`initBuildingScene`), the custom cursor and magnetic buttons
(`initCursorAndMagnets`), and the generic `.section-pad`/`.section-head`
reveal (`revealSections`, pure class selectors, no page-specific markup).
`app.js` now imports all three from there instead of defining them inline;
`index.html`'s behaviour is unchanged, only reorganised — it's the same
functions, called from the same places. `demo.html` imports the same three,
plus its own `demo.js` choreography: a gentler four-stage scroll/camera
story than the landing page's own (this is a walkthrough, not a hero
sequence), and `setGlow(role)` — a new capability on the scene controller —
washing every floor gold, amber or emerald as the three role cards
(Owner, Building Manager, Finance) come into view, so the model answers what the card next to it says in
words. The role glow is bound to hover above `.roles-grid`'s 960px
breakpoint (a fixed 3-column row there, so scroll position can't tell the
cards apart) and to scroll below it (where they stack and pass one at a
time) — never both on the same visit.

**`setGlow` tweens `glassMat.emissive`, not the trim band, and opacity, not
just colour — both learned by shipping the wrong version first and checking
it in a browser.** `trimMat`/`lineMat` are a thin accent strip; `glassMat`
is the floor's whole visible face and is what actually has to change for a
wash to read at all. And colour alone doesn't read as "dimmed": the scene
carries two *fixed* point lights, one gold one emerald, always on, so even
a grey material keeps picking up their cast — fading every material's
*opacity* is the one thing those lights can't relight. If you touch
`setGlow` again, check it against a screenshot, not just the diff.
`trimMat.emissiveIntensity` is left alone on purpose: `renderFrame` already
overwrites it every frame for the active-floor pulse.

**`lang.js` holds the language choice** (`localStorage`, `clarion.lang` — the
old `tewekay.lang` is still read once as a fallback), read
and written by both pages. It used to be a local variable in `app.js`, so
switching to Amharic and clicking through to another page lost it.

**Two different things were called "demo".** The nav's and the CTA's buttons
open a *walkthrough-request form*, not a demo — they say "Book a Walkthrough"
now. "Live Demo" / "Open the Demo" always means `/demo`.

**`estates-app` is git-linked and was publishing the wrong site.** A push
built the repo root, whose `vercel.json` publishes the *Mystic Ledger*
landing page, and it replaced Clarion with it. Its Ignored Build Step is now
`exit 0`, the same guard the demo project has. Don't remove it: Vercel cannot
build Flutter, so a git deploy can only ever publish the wrong thing.

`flutter build web` wipes `build/`, so **build one, copy it out, build the
other, copy it out, then deploy `landing_page/` once.** `vercel link` drops a
live `VERCEL_OIDC_TOKEN` into `landing_page/.env.local`;
`landing_page/.vercelignore` keeps it out of the upload — delete it anyway.

Firebase: project **`mystic-ledger-estates`** (on the shimelesbezawork
account), Firestore in **eur3**. `.firebaserc` records it.

Don't change these project settings: Root Directory **empty** (an upload of
`landing_page/` has no `estates/` inside it) and Ignored Build Step **`exit 0`**
(the project auto-deploys `main`, but Vercel cannot build Flutter, and with
an empty root a git deploy publishes the *Mystic Ledger* landing page over
Clarion — so git deploys are cancelled and CLI deploys are the only way this
ships). `--archive=tgz` matters: the CLI's per-file upload has failed here
with "Not authorized" where the archive path works. (The old reason — that it
"stalls on thousands of files" — no longer applies: the whole deploy is **102
files**, since Flutter consolidated canvaskit.)

**Keep the payload down.** Two Flutter builds is 83MB on disk, and three
`--archive=tgz` deploys of that failed in a row — the upload completed and the
finalise call then died with `fetch failed`, while a 13.7MB deploy had gone
through first time. `.vercelignore` now drops `*.symbols`: Flutter writes a
symbolication map beside each canvaskit variant, 16MB across the two builds,
and nothing ever fetches them. See README → "Put it on the web".

## It is a platform, not one building

Estates is meant to become a subscription product other buildings use, with
TAMSS as the first tenant. Most of that already exists and must not be
rebuilt: every building is `buildings/{id}`, and `firestore.rules` isolates
tenants by requiring a `members/{uid}` document. Any signed-in user can create
their own building. A uid can be a member of many buildings, listed by a
collection-group query (`BuildingSetup.membershipsFor`), with
`userBuildings/{uid}` remembering the last one opened.

Decisions already made — don't re-litigate:

- **No general ledger, no chart of accounts, no double-entry bookkeeping —
  reversed (Matty, Dec 2026).** A "Wave 1: general ledger" was proposed as
  part of a larger ERP build-out (chart of accounts, journal entries,
  auto-posting, a trial balance/balance sheet/P&L/cash-flow suite, year-end
  close) and then explicitly declined before any of it was built. The point
  of Estates is making it easy for owners and stakeholders to see the
  building's numbers at a high level — not to become bookkeeping software.
  Don't propose this again; if asked for "more financial depth," point at
  what already exists (`domain/reports.dart`'s `MonthReport`, the Tax
  Center, the CSV exports) rather than a chart of accounts.
- **Sequencing.** TAMSS first: finish steps 7–12 and get the real building in
  daily use before building billing. Pricing and limits are guesses until
  somebody has used it.
- **Payments: Chapa, in ETB.** Stripe is not an option — no Ethiopian payouts,
  and buyers in Addis pay in birr via telebirr/CBE/cards.
- **The webhook is a Vercel Function, not a Cloud Function**, so Firebase
  stays on **Spark**. It writes `buildings/{b}/billing/*` with the Admin SDK,
  which bypasses the rules; clients may read that and never write it.
- **No plan model or limits yet.** The billing path exists and nothing reads
  it. Adding dead configuration once (the `TaxRules` rate table) was enough.

## Push

Four pieces, all built, none of them on Blaze:

| piece | where |
|---|---|
| device tokens | `userBuildings/{uid}/devices/{token}`, own rules block + tests |
| the sender | `server/` — a Vercel Function with a service-account key |
| web background delivery | `web/firebase-messaging-sw.js`, hand-written |
| the app | `lib/services/push.dart`, called through `EstatesState`'s `Nudge` |

Three things to know before changing any of it:

- **The app asks for the send; nothing triggers it.** Spark withholds Cloud
  Functions, so there is no Firestore trigger. The nudge happens after the
  write succeeds and **never throws**: the entry stands whether or not anybody
  is told, and the in-app list is the source of truth. Don't "fix" this by
  making a write wait on a notification.
- **The caller names a kind and a document id, never the words.**
  `server/lib/compose.js` reads the document and writes the sentence. If text
  came from the client, any member could push anything to the owners' phones.
  The server also re-checks membership by hand (the Admin SDK bypasses the
  rules), refuses a document not in a state worth telling anyone about, and
  throttles to one send per document per minute via `buildings/{b}/pushlog`,
  which no client can reach because the rules match no such path.
- **Only a write somebody else must act on nudges anybody.** A spend under the
  approval limit needs no decision; one owner's approval out of two decides
  nothing yet. Both are tested in `test/push_nudge_test.dart`.

`PushKind` is in `lib/domain/push_kind.dart` so the state can name a kind
without the widget tree importing `firebase_messaging`. The channel is
`clarion_approvals`, separate from `estates_alerts`, so rent reminders can be
silenced without silencing an approval. **iOS push is deferred** — APNs needs
a paid Apple membership; iPhone users get the installable web app, where PWA
push has worked since iOS 16.4.

Nothing pushes until `server/` is deployed and the web build carries
`ESTATES_PUSH_URL` and `ESTATES_VAPID_KEY` — see `server/README.md` and
`HANDOFF.md` §3B. That is why the absence is quiet rather than broken.

Two things to settle when billing is built:

- **A lapsed subscription must not lock an owner out of their own financial
  records.** Read-only is the defensible behaviour; barring people from rent
  and tax records they are required to keep invites a dispute.
- **The rules' document-read budget is nearly spent.** Several rules already
  call `role()`, `closedThrough()` and `threshold()`, and a request may read
  only about ten documents. Gate on a subscription in the screens and the
  state, not with another `get()` in every money rule.

## Next (needs Matty / the building)

1. Create the Estates Firebase project (separate from Mystic Ledger):
   Email/Password auth, `flutterfire configure`, deploy rules + hosting.
   Then add a "Try it" link on `landing_page/index.html`.
2. Owners decide: company vs individual co-owners; VAT-registered?
3. Accountant confirms rates and enters real deadlines.
4. Move the building in (wizard, tenant CSV with opening balances, invites).
5. App Check before real tenant data (README → Release).
6. Then: whatever the real users ask for after the first month.

Android: `flutter_local_notifications` needs **core library desugaring** —
it schedules with `java.time` and its AAR metadata refuses to build without
it. `android/app/build.gradle.kts` enables it and pins
`desugar_jdk_libs:2.1.4`, the version already in the Gradle cache. A release
APK builds and takes over half an hour; without `android/key.properties` it is
**debug-signed** (`apksigner` says `CN=Android Debug`), which is fine for
passing round and wrong for a public download.

Ideas not built yet: overpayment credit, receipt photos (needs a free
storage workaround — Spark has no Cloud Storage), pagination once there is
more than a year of history, Amharic review by a native speaker.
