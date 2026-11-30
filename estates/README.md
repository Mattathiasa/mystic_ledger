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

## Connect Firebase (phase 2)

1. Create a **new** Firebase project for Estates. Don't reuse the personal
   Mystic Ledger project: one project has one rules file, and each deploy
   replaces it.
2. `flutterfire configure --project=<estates-project>` (replaces
   `lib/firebase_options.dart`)
3. `firebase use <estates-project> && firebase deploy --only firestore:rules`, run from **this folder**
4. Sign-in, building creation and member invites are the next phase. Until
   then the app falls back to the sample building.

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
