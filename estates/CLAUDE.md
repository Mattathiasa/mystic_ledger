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

## Before every commit

```
flutter analyze          # must be 0 errors; fix infos too
flutter test             # 80+ tests, all must pass
cd rules_test && npm test   # after ANY change to firestore.rules (needs Java 21 + Node 22)
```

## Architecture (lib/)

- `models/` plain data + Firestore mapping. Money is **int santim**
  (`Santim`), rates are **basis points** — never `double` for money.
- `domain/` pure, unit-tested logic: `tax_rules` (Proc. 1395/2025 brackets,
  30% company, 15% VAT; Hamle 1 fiscal year), `invoice_generator`
  (deterministic ids `<leaseId>_<yyyymm>`, `<leaseId>_opening`),
  `ledger_math` (statuses, oldest-first allocation, month summary, VAT),
  `reports` (+ CSV), `ethiopian_calendar`, `tenant_import`, `sms_payment`,
  `messages` (Amharic/English reminders, receipts), `unit_plan`.
- `data/` `EstatesRepository` interface; `FirestoreEstatesRepository`
  (every money write in ONE batch with its audit entry; `_commit` doesn't
  hang offline; `syncErrors` stream) and `DemoEstatesRepository` (sample
  building, nothing saved). `building_setup.dart` = create building, join by
  invite.
- `state/estates_state.dart` — the single place every on-screen number is
  derived; all write actions check role + closed months here too.
  Re-exports `member.dart` (role permission extension).
- `screens/` Overview, Floors & Units, Rent & Invoices, Expenses, Tax Center,
  Reports, Members & Audit, Admin; `auth/` sign-in, gate, onboarding.
- `l10n/` `tr('English')` / `T('English')`; `am.dart` holds Amharic.
  Add a key there for every new interface string. Data is never translated.
- `firestore.rules` holds ALL security: member-only reads, owner/finance
  writes, write-once payments (reversals instead), audit via
  `existsAfter`, approval threshold, closed months, one-time invites.

## Status (Nov 2026)

Phases 1–6 done: screens, roles, invites, setup wizard, leases, opening
balances, CSV import, multi-month payments, bank-SMS fill, reminders &
receipts, reports & exports, closing months, deadlines, Admin page,
Ethiopian calendar, offline, hosting config, rules tests, Amharic UI, app id
`com.mattathiasa.estates`, release signing. Dark mode deliberately dropped.

## Next (needs Matty / the building)

1. Create the Estates Firebase project (separate from Mystic Ledger):
   Email/Password auth, `flutterfire configure`, deploy rules + hosting.
   Then add a "Try it" link on `landing_page/index.html`.
2. Owners decide: company vs individual co-owners; VAT-registered?
3. Accountant confirms rates and enters real deadlines.
4. Move the building in (wizard, tenant CSV with opening balances, invites).
5. App Check before real tenant data (README → Release).
6. Then: whatever the real users ask for after the first month.

Ideas not built yet: overpayment credit, receipt photos (needs a free
storage workaround — Spark has no Cloud Storage), pagination once there is
more than a year of history, Amharic review by a native speaker.
