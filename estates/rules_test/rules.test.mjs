// Security-rules tests for Estates. They run against the local Firestore
// emulator — nothing touches a real project.
//
//   cd estates/rules_test && npm install && npm test
//
// Every promise the README makes about the ledger has a test here:
// roles, write-once money, the audit entry that must accompany each money
// write, approvals, closed months and one-time invites.

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
import {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} from '@firebase/rules-unit-testing';
import {
  doc, collection, getDoc, getDocs, setDoc, updateDoc, deleteDoc, writeBatch, serverTimestamp, Timestamp,
  collectionGroup, query, where,
} from 'firebase/firestore';
import assert from 'node:assert/strict';

const here = dirname(fileURLToPath(import.meta.url));
const B = 'tower';
const path = (...p) => ['buildings', B, ...p].join('/');
const ts = (y, m, d) => Timestamp.fromDate(new Date(Date.UTC(y, m - 1, d)));

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-estates',
    firestore: { rules: readFileSync(join(here, '..', 'firestore.rules'), 'utf8') },
  });
});

after(async () => { await env?.cleanup(); });

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'buildings', B), {
      name: 'Test Tower', city: 'Addis Ababa', floorCount: 10, ownership: 'unset', coOwners: [],
      vatRegistered: true, approvalThreshold: 3000000, createdBy: 'owner', closedThrough: null,
    });
    for (const [uid, roles] of [['owner', ['owner']], ['owner2', ['owner']], ['fin', ['finance']], ['stake', ['finance']], ['mgr', ['manager']]]) {
      await setDoc(doc(db, path('members', uid)), { uid, name: uid, email: `${uid}@x.et`, roles, note: '' });
    }
    await setDoc(doc(db, path('invoices', 'L1_202612')), {
      number: 'INV-202612-3-02', leaseId: 'L1', unitId: 'u', unitLabel: '3-02', tenantName: 'T',
      year: 2026, month: 12, rent: 8300000, vat: 1245000, dueDate: ts(2026, 12, 1), issuedAt: ts(2026, 12, 1),
      voided: false, kind: 'rent',
    });
    await setDoc(doc(db, path('payments', 'p0')), {
      unitId: 'u', allocations: { L1_202612: 100 }, amount: 100, method: 'cash', reference: '',
      receivedOn: ts(2026, 12, 2), recordedBy: 'fin', recordedByName: 'fin', recordedAt: ts(2026, 12, 2),
      reversesPaymentId: null, note: '',
    });
    await setDoc(doc(db, path('accounts', 'current')), {
      type: 'current', bankName: 'Test Bank', last4: '1234', openingBalance: 0,
      purpose: 'Rent in, bills out', earmarks: [],
    });
    await setDoc(doc(db, path('accounts', 'savings')), {
      type: 'savings', bankName: 'Test Bank', last4: '5678', openingBalance: 0,
      purpose: 'Reserves', earmarks: [],
    });
    await setDoc(doc(db, path('audit', 'a0')), {
      at: ts(2026, 12, 2), actorUid: 'fin', actorName: 'fin', kind: 'payment', summary: 'x', ref: 'payments/p0',
    });
  });
});

const as = (uid) => env.authenticatedContext(uid).firestore();
const audit = (uid, kind, summary = 'test entry') => ({
  at: serverTimestamp(), actorUid: uid, actorName: uid, kind, summary, ref: 'x',
});
const payment = (uid, extra = {}) => ({
  unitId: 'u', accountId: 'current',
  allocations: { L1_202612: 5000000 }, amount: 5000000, method: 'bank', reference: 'FT1',
  receivedOn: ts(2026, 12, 5), recordedBy: uid, recordedByName: uid, recordedAt: serverTimestamp(),
  reversesPaymentId: null, note: '', ...extra,
});
const expense = (uid, amount, status, extra = {}) => ({
  title: 'Diesel', category: 'fuel', amount, inputVat: 0, floor: null, accountId: 'current',
  spentOn: ts(2026, 12, 5), status, createdBy: uid, createdByName: uid, createdAt: serverTimestamp(),
  decidedBy: null, decidedByName: null, decidedAt: null, ...extra,
});

describe('finding which buildings you are in', () => {
  // A second building the test users are NOT members of, so the
  // collection-group rule can be shown to grant nothing extra.
  const OTHER = 'other-tower';

  beforeEach(async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, 'buildings', OTHER), {
        name: 'Other Tower', city: 'Addis Ababa', floorCount: 4, ownership: 'unset',
        coOwners: [], vatRegistered: false, approvalThreshold: 0, createdBy: 'stranger',
        closedThrough: null,
      });
      // 'owner' is a member of both; 'stranger' only of the other one.
      await setDoc(doc(db, 'buildings', OTHER, 'members', 'owner'), {
        uid: 'owner', name: 'owner', email: 'owner@x.et', roles: ['finance'], note: '',
      });
      await setDoc(doc(db, 'buildings', OTHER, 'members', 'stranger'), {
        uid: 'stranger', name: 'stranger', email: 's@x.et', roles: ['owner'], note: '',
      });
    });
  });

  it('a collection-group query returns only your own memberships', async () => {
    const db = as('owner');
    const mine = await assertSucceeds(
      getDocs(query(collectionGroup(db, 'members'), where('uid', '==', 'owner'))),
    );
    // Both buildings 'owner' belongs to, and nothing else.
    assert.deepEqual(mine.docs.map((d) => d.ref.parent.parent.id).sort(), [B, OTHER].sort());
  });

  it('refuses a query for somebody else\'s memberships', async () => {
    const db = as('owner');
    await assertFails(
      getDocs(query(collectionGroup(db, 'members'), where('uid', '==', 'stranger'))),
    );
    // And an unfiltered sweep of every membership in the system.
    await assertFails(getDocs(query(collectionGroup(db, 'members'))));
  });

  it('grants nothing about a building you are not in', async () => {
    const db = as('fin'); // a member of B only
    await assertFails(getDoc(doc(db, 'buildings', OTHER)));
    await assertFails(getDoc(doc(db, 'buildings', OTHER, 'members', 'stranger')));
    // Not even your own name is there to find.
    const none = await assertSucceeds(
      getDocs(query(collectionGroup(db, 'members'), where('uid', '==', 'fin'))),
    );
    assert.deepEqual(none.docs.map((d) => d.ref.parent.parent.id), [B]);
  });
});

describe('reading', () => {
  it('members of any role can read the building and its ledger', async () => {
    for (const uid of ['owner', 'fin', 'stake', 'mgr']) {
      await assertSucceeds(getDoc(doc(as(uid), 'buildings', B)));
      await assertSucceeds(getDoc(doc(as(uid), path('payments', 'p0'))));
    }
  });

  it('signed-in strangers and signed-out users cannot', async () => {
    await assertFails(getDoc(doc(as('stranger'), 'buildings', B)));
    await assertFails(getDoc(doc(env.unauthenticatedContext().firestore(), path('payments', 'p0'))));
  });
});

describe('payments', () => {
  it('finance records a payment together with its audit entry', async () => {
    const db = as('fin');
    const b = writeBatch(db);
    b.set(doc(db, path('payments', 'p1')), payment('fin'));
    b.set(doc(db, path('audit', 'payment_p1')), audit('fin', 'payment'));
    await assertSucceeds(b.commit());
  });

  it('a payment without its audit entry is refused', async () => {
    await assertFails(setDoc(doc(as('fin'), path('payments', 'p2')), payment('fin')));
  });

  it('a manager records a payment with an audit entry', async () => {
    const db = as('mgr');
    const b = writeBatch(db);
    b.set(doc(db, path('payments', 'pm1')), payment('mgr'));
    b.set(doc(db, path('audit', 'payment_pm1')), audit('mgr', 'payment'));
    await assertSucceeds(b.commit());
  });

  it('a manager without the payments capability cannot record one', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('policy', 'approvals')), {
        requiredApprovers: 2, payday: null, defaultDueDay: 5,
        financeCapabilities: ['invoices', 'payments', 'expenses-enter', 'transfers-enter', 'leases'],
        managerCapabilities: ['invoices', 'expenses-enter', 'leases'],
      }));
    const db = as('mgr');
    const b = writeBatch(db);
    b.set(doc(db, path('payments', 'pm2')), payment('mgr'));
    b.set(doc(db, path('audit', 'payment_pm2')), audit('mgr', 'payment'));
    await assertFails(b.commit());
  });

  it('a member without the payments capability cannot record one', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('policy', 'approvals')), {
        requiredApprovers: 2, payday: null, defaultDueDay: 5,
        financeCapabilities: ['invoices', 'expenses-enter', 'transfers-enter', 'leases'],
      }));
    const db = as('stake');
    const b = writeBatch(db);
    b.set(doc(db, path('payments', 'p3')), payment('stake'));
    b.set(doc(db, path('audit', 'payment_p3')), audit('stake', 'payment'));
    await assertFails(b.commit());
  });

  it('nobody can record a payment in someone else\'s name', async () => {
    const db = as('fin');
    const b = writeBatch(db);
    b.set(doc(db, path('payments', 'p4')), payment('fin', { recordedBy: 'owner' }));
    b.set(doc(db, path('audit', 'payment_p4')), audit('fin', 'payment'));
    await assertFails(b.commit());
  });

  it('payments are never edited or deleted — not even by an owner', async () => {
    await assertFails(updateDoc(doc(as('owner'), path('payments', 'p0')), { amount: 1 }));
    await assertFails(deleteDoc(doc(as('owner'), path('payments', 'p0'))));
  });

  it('a negative amount is only allowed as a reversal', async () => {
    const db = as('fin');
    const bad = writeBatch(db);
    bad.set(doc(db, path('payments', 'p5')), payment('fin', { amount: -100, allocations: { L1_202612: -100 } }));
    bad.set(doc(db, path('audit', 'payment_p5')), audit('fin', 'reversal'));
    await assertFails(bad.commit());

    const ok = writeBatch(db);
    ok.set(doc(db, path('payments', 'p6')),
      payment('fin', { amount: -100, allocations: { L1_202612: -100 }, reversesPaymentId: 'p0', note: 'entered twice' }));
    ok.set(doc(db, path('audit', 'payment_p6')), audit('fin', 'reversal'));
    await assertSucceeds(ok.commit());
  });
});

describe('expenses and approvals', () => {
  const add = async (uid, id, amount, status) => {
    const db = as(uid);
    const b = writeBatch(db);
    b.set(doc(db, path('expenses', id)), expense(uid, amount, status));
    b.set(doc(db, path('audit', `expense_${id}`)), audit(uid, 'expense'));
    return b.commit();
  };

  it('finance may self-approve only below the threshold', async () => {
    await assertSucceeds(add('fin', 'e1', 1850000, 'approved')); // 18,500 < 30,000
    await assertFails(add('fin', 'e2', 4600000, 'approved'));    // 46,000 ≥ 30,000
    await assertSucceeds(add('fin', 'e3', 4600000, 'pending'));
  });

  // Adds `uid`'s approval to an expense. `done` says whether this write is
  // the one that completes it, which decides the status and decidedBy.
  const approve = (uid, id, priorApprovals, done) => {
    const db = as(uid);
    const b = writeBatch(db);
    b.update(doc(db, path('expenses', id)), {
      approvals: { ...priorApprovals, [uid]: { name: uid, at: serverTimestamp() } },
      status: done ? 'approved' : 'pending',
      decidedBy: done ? uid : null,
      decidedByName: done ? uid : null,
      decidedAt: done ? serverTimestamp() : null,
    });
    b.set(doc(db, path('audit', `decision_${id}_${uid}`)), audit(uid, 'approval'));
    return b.commit();
  };
  const held = (uid) => ({ [uid]: { name: uid, at: ts(2026, 12, 5) } });

  it('a large spend takes two DIFFERENT owners', async () => {
    await assertSucceeds(add('fin', 'e4', 4600000, 'pending'));

    // Finance cannot approve at all.
    await assertFails(approve('fin', 'e4', {}, false));

    // One owner is not enough: it may only stay pending.
    await assertFails(approve('owner', 'e4', {}, true));
    await assertSucceeds(approve('owner', 'e4', {}, false));

    // The same owner cannot make up the difference.
    await assertFails(approve('owner', 'e4', held('owner'), true));

    // A different owner completes it.
    await assertSucceeds(approve('owner2', 'e4', held('owner'), true));
  });

  it('an approval cannot strike another owner\'s off, or forge a second', async () => {
    await assertSucceeds(add('fin', 'e5', 4600000, 'pending'));
    await assertSucceeds(approve('owner', 'e5', {}, false));

    const db = as('owner2');
    // Dropping the first owner's approval while adding your own.
    let b = writeBatch(db);
    b.update(doc(db, path('expenses', 'e5')), {
      approvals: { owner2: { name: 'owner2', at: serverTimestamp() } },
      status: 'pending', decidedBy: null, decidedByName: null, decidedAt: null,
    });
    b.set(doc(db, path('audit', 'decision_e5_owner2')), audit('owner2', 'approval'));
    await assertFails(b.commit());

    // Writing somebody else's approval alongside your own.
    b = writeBatch(db);
    b.update(doc(db, path('expenses', 'e5')), {
      approvals: {
        ...held('owner'),
        owner2: { name: 'owner2', at: serverTimestamp() },
        stake: { name: 'stake', at: serverTimestamp() },
      },
      status: 'approved', decidedBy: 'owner2', decidedByName: 'owner2', decidedAt: serverTimestamp(),
    });
    b.set(doc(db, path('audit', 'decision_e5_owner2')), audit('owner2', 'approval'));
    await assertFails(b.commit());
  });

  it('one owner alone can refuse, and a decided expense is final', async () => {
    await assertSucceeds(add('fin', 'e6', 4600000, 'pending'));
    const reject = (uid) => {
      const db = as(uid);
      const b = writeBatch(db);
      b.update(doc(db, path('expenses', 'e6')), {
        status: 'rejected', decidedBy: uid, decidedByName: uid, decidedAt: serverTimestamp(),
      });
      b.set(doc(db, path('audit', `decision_e6_${uid}`)), audit(uid, 'approval'));
      return b.commit();
    };
    await assertFails(reject('fin'));
    await assertSucceeds(reject('owner'));
    // No longer pending, so nothing more can be decided.
    await assertFails(reject('owner2'));
    await assertFails(approve('owner2', 'e6', {}, true));
  });

  it('an owner entering a large spend may carry only their own approval', async () => {
    const db = as('owner');
    const withApprovals = (approvals, extra = {}) => {
      const b = writeBatch(db);
      b.set(doc(db, path('expenses', extra.id ?? 'e7')), {
        ...expense('owner', 4600000, 'pending'),
        approvals,
        ...extra,
      });
      b.set(doc(db, path('audit', `expense_${extra.id ?? 'e7'}`)), audit('owner', 'expense'));
      return b.commit();
    };
    await assertSucceeds(withApprovals({ owner: { name: 'owner', at: serverTimestamp() } }));
    // Not somebody else's, and not two at once.
    await assertFails(withApprovals({ owner2: { name: 'owner2', at: serverTimestamp() } }, { id: 'e8' }));
    await assertFails(withApprovals({
      owner: { name: 'owner', at: serverTimestamp() },
      owner2: { name: 'owner2', at: serverTimestamp() },
    }, { id: 'e9' }));
  });

  describe('with a required-approvers policy of one', () => {
    beforeEach(async () => {
      await env.withSecurityRulesDisabled((ctx) =>
        setDoc(doc(ctx.firestore(), path('policy', 'approvals')),
          { requiredApprovers: 1, payday: null, defaultDueDay: 5 }));
    });

    it('the creating owner completes a large spend on the spot', async () => {
      const db = as('owner');
      const b = writeBatch(db);
      b.set(doc(db, path('expenses', 'ep1')), expense('owner', 4600000, 'approved', {
        approvals: { owner: { name: 'owner', at: serverTimestamp() } },
        decidedBy: 'owner', decidedByName: 'owner', decidedAt: serverTimestamp(),
      }));
      b.set(doc(db, path('audit', 'expense_ep1')), audit('owner', 'expense'));
      await assertSucceeds(b.commit());
    });

    it('the same spend may still be left pending, with just the one approval', async () => {
      await assertSucceeds(add('owner', 'ep1b', 4600000, 'pending'));
    });

    it('finance cannot claim it approved, even though one owner would be enough', async () => {
      await assertFails(add('fin', 'ep1c', 4600000, 'approved'));
    });
  });

  describe('with a required-approvers policy of three', () => {
    beforeEach(async () => {
      await env.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await setDoc(doc(db, path('policy', 'approvals')),
          { requiredApprovers: 3, payday: null, defaultDueDay: 5 });
        await setDoc(doc(db, path('members', 'owner3')),
          { uid: 'owner3', name: 'owner3', email: 'owner3@x.et', roles: ['owner'], note: '' });
      });
    });

    it('two different owners are not enough; a third completes it', async () => {
      await assertSucceeds(add('fin', 'ep3', 4600000, 'pending'));
      await assertSucceeds(approve('owner', 'ep3', {}, false));
      await assertFails(approve('owner2', 'ep3', held('owner'), true));
      await assertSucceeds(approve('owner2', 'ep3', held('owner'), false));
      const twoDown = { ...held('owner'), ...held('owner2') };
      await assertFails(approve('owner3', 'ep3', twoDown, false));
      await assertSucceeds(approve('owner3', 'ep3', twoDown, true));
    });
  });
});

describe('withholding from a supplier', () => {
  // 20,000 birr: over the 10,000 services withholding threshold, but under
  // the 30,000 two-owner approval threshold, so these test withholding alone.
  const send = (id, extra) => {
    const db = as('fin');
    const b = writeBatch(db);
    b.set(doc(db, path('expenses', id)), expense('fin', 2000000, 'approved', extra));
    b.set(doc(db, path('audit', `expense_${id}`)), audit('fin', 'expense'));
    return b.commit();
  };

  it('accepts a withheld amount with its receipt number', async () => {
    await assertSucceeds(send('sw1', { withheldSantim: 60000, withholdingReceiptNo: 'WH-S-001' }));
  });

  it('refuses a withheld amount with no receipt, and a receipt with none withheld', async () => {
    await assertFails(send('sw2', { withheldSantim: 60000, withholdingReceiptNo: '' }));
    await assertFails(send('sw3', { withheldSantim: 0, withholdingReceiptNo: 'WH-S-002' }));
  });

  it('refuses withholding more than the bill is for', async () => {
    await assertFails(send('sw4', { withheldSantim: 2500000, withholdingReceiptNo: 'WH-S-003' }));
    await assertFails(send('sw5', { withheldSantim: -1, withholdingReceiptNo: 'WH-S-004' }));
  });
});

describe('invoices', () => {
  const issue = (id, data, auditId = 'issue_1') => {
    const db = as('fin');
    const b = writeBatch(db);
    b.set(doc(db, path('invoices', id)), {
      number: 'n', leaseId: 'L2', unitId: 'u2', unitLabel: '4-01', tenantName: 'T', year: 2026, month: 12,
      rent: 2200000, vat: 0, dueDate: ts(2026, 12, 5), issuedAt: serverTimestamp(), voided: false, kind: 'rent',
      issueAuditId: auditId, ...data,
    });
    b.set(doc(db, path('audit', auditId)), audit('fin', 'invoice'));
    return b.commit();
  };

  it('ids must be <leaseId>_<yyyymm>, so a month cannot be invoiced twice', async () => {
    await assertFails(issue('random-id', {}));
    await assertSucceeds(issue('L2_202612', {}));
    await assertFails(issue('L2_202612', {}, 'issue_2')); // already exists → would be an update
  });

  it('a daily invoice is named by its days, so they cannot be invoiced twice', async () => {
    const days = { kind: 'daily', from: ts(2026, 12, 25), to: ts(2026, 12, 27), dueDate: ts(2026, 12, 25) };
    await assertSucceeds(issue('L2_d20261225-20261227', days, 'issue_d1'));
    await assertFails(issue('L2_d20261225-20261227', days, 'issue_d2'));
    // Not the monthly id, not another rental's, and not without its days.
    await assertFails(issue('L2_202612', days, 'issue_d3'));
    await assertFails(issue('L9_d20261225-20261227', days, 'issue_d4'));
    await assertFails(issue('L2_d20261228-20261229', { ...days, from: null }, 'issue_d5'));
    await assertFails(issue('L2_d20261227-20261225', { ...days, from: ts(2026, 12, 27), to: ts(2026, 12, 25) }, 'issue_d6'));
  });

  it('one opening balance per lease, with no VAT', async () => {
    await assertSucceeds(issue('L2_opening', { kind: 'opening' }));
    await assertFails(issue('L3_opening', { leaseId: 'L3', kind: 'opening', vat: 100 }, 'issue_3'));
  });

  it('an invoice can be voided but never edited otherwise', async () => {
    await assertFails(updateDoc(doc(as('fin'), path('invoices', 'L1_202612')), { rent: 1 }));
    const ref = (db) => doc(db, path('invoices', 'L1_202612'));
    const voidIt = (uid, entry, invoice = { voided: true }) => {
      const db = as(uid);
      const b = writeBatch(db);
      b.update(ref(db), invoice);
      if (entry) b.set(doc(db, path('audit', 'void_L1_202612')), audit(uid, entry));
      return b.commit();
    };
    await assertFails(voidIt('fin', null)); // nobody would know who, or why
    await assertFails(voidIt('fin', 'setting'));
    await assertFails(voidIt('fin', 'invoice', { voided: true, rent: 1 }));
    await assertSucceeds(voidIt('fin', 'invoice'));
    await assertFails(updateDoc(ref(as('fin')), { voided: false }));
  });

  it('finance without "invoices" cannot issue one, but can once the matrix grants it', async () => {
    const asStake = (id, auditId) => {
      const db = as('stake');
      const b = writeBatch(db);
      b.set(doc(db, path('invoices', id)), {
        number: 'n', leaseId: 'L4', unitId: 'u4', unitLabel: '5-01', tenantName: 'T', year: 2026, month: 12,
        rent: 2200000, vat: 0, dueDate: ts(2026, 12, 5), issuedAt: serverTimestamp(), voided: false, kind: 'rent',
        issueAuditId: auditId,
      });
      b.set(doc(db, path('audit', auditId)), audit('stake', 'invoice'));
      return b.commit();
    };
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('policy', 'approvals')), {
        requiredApprovers: 2, payday: null, defaultDueDay: 5,
        financeCapabilities: ['payments', 'expenses-enter', 'transfers-enter', 'leases'],
      }));
    await assertFails(asStake('L4_202612', 'issue_stake_1'));

    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('policy', 'approvals')), {
        requiredApprovers: 2, payday: null, defaultDueDay: 5,
        financeCapabilities: ['invoices', 'payments', 'expenses-enter', 'transfers-enter', 'leases'],
      }));
    await assertSucceeds(asStake('L4_202612', 'issue_stake_2'));
  });
});

describe('closed months', () => {
  beforeEach(async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      updateDoc(doc(ctx.firestore(), 'buildings', B), { closedThrough: ts(2026, 11, 30) }));
  });

  it('refuses a payment dated in a closed month, accepts one after it', async () => {
    const db = as('fin');
    const late = writeBatch(db);
    late.set(doc(db, path('payments', 'p7')), payment('fin', { receivedOn: ts(2026, 11, 20) }));
    late.set(doc(db, path('audit', 'payment_p7')), audit('fin', 'payment'));
    await assertFails(late.commit());

    const ok = writeBatch(db);
    ok.set(doc(db, path('payments', 'p8')), payment('fin', { receivedOn: ts(2026, 12, 1) }));
    ok.set(doc(db, path('audit', 'payment_p8')), audit('fin', 'payment'));
    await assertSucceeds(ok.commit());
  });

  it('only an owner changes settings such as closing months', async () => {
    await assertFails(updateDoc(doc(as('fin'), 'buildings', B), { closedThrough: ts(2026, 12, 31) }));
    await assertSucceeds(updateDoc(doc(as('owner'), 'buildings', B), { closedThrough: ts(2026, 10, 31) }));
  });
});

const unit = (extra = {}) => ({
  floor: 0, label: 'G-01', type: 'office', use: 'commercial',
  description: 'Office', sizeSqm: 120, defaultRent: 9500000, chargesVat: true, ...extra,
});

describe('units', () => {
  it('an owner may add a unit whose id is its label', async () => {
    await assertSucceeds(setDoc(doc(as('owner'), path('units', 'G-01')), unit()));
  });

  it('refuses a unit whose label does not match its id', async () => {
    await assertFails(setDoc(doc(as('owner'), path('units', 'G-01')), unit({ label: 'G-02' })));
  });

  it('accepts the basement but nothing below it', async () => {
    const db = as('owner');
    await assertSucceeds(setDoc(doc(db, path('units', 'P1')), unit({
      floor: -1, label: 'P1', type: 'parking', sizeSqm: 0, defaultRent: 0,
    })));
    await assertFails(setDoc(doc(db, path('units', 'P2')), unit({
      floor: -2, label: 'P2', type: 'parking',
    })));
  });

  it('refuses an unknown unit type and a negative size or rent', async () => {
    const db = as('owner');
    await assertFails(setDoc(doc(db, path('units', 'G-02')), unit({ label: 'G-02', type: 'rooftop-bar' })));
    await assertFails(setDoc(doc(db, path('units', 'G-03')), unit({ label: 'G-03', sizeSqm: -1 })));
    await assertFails(setDoc(doc(db, path('units', 'G-04')), unit({ label: 'G-04', defaultRent: -1 })));
  });

  it('a member without "settings" cannot add units, and nobody deletes them', async () => {
    await assertFails(setDoc(doc(as('stake'), path('units', 'G-05')), unit({ label: 'G-05' })));
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('units', 'G-06')), unit({ label: 'G-06' })));
    await assertFails(deleteDoc(doc(as('owner'), path('units', 'G-06'))));
  });

  it('finance cannot add a unit by default, but can once granted "settings"', async () => {
    await assertFails(setDoc(doc(as('fin'), path('units', 'G-07')), unit({ label: 'G-07' })));
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('policy', 'approvals')), {
        requiredApprovers: 2, payday: null, defaultDueDay: 5,
        financeCapabilities: ['invoices', 'payments', 'expenses-enter', 'transfers-enter', 'leases', 'settings'],
      }));
    await assertSucceeds(setDoc(doc(as('fin'), path('units', 'G-07')), unit({ label: 'G-07' })));
  });
});

describe('building settings: tax numbers and the go-live date', () => {
  it('accepts a 10-digit TIN and VAT number, refuses anything else', async () => {
    const db = as('owner');
    await assertSucceeds(updateDoc(doc(db, 'buildings', B), { tin: '0012345678', vatNumber: '0087654321' }));
    await assertFails(updateDoc(doc(db, 'buildings', B), { tin: '123' }));
    await assertFails(updateDoc(doc(db, 'buildings', B), { tin: '00123456789' }));
    await assertFails(updateDoc(doc(db, 'buildings', B), { tin: '001234567x' }));
  });

  it('allows an empty tax number, because the owner may not have one yet', async () => {
    await assertSucceeds(updateDoc(doc(as('owner'), 'buildings', B), { tin: '', vatNumber: '' }));
  });

  it('only an owner sets the tax numbers', async () => {
    await assertFails(updateDoc(doc(as('fin'), 'buildings', B), { tin: '0012345678' }));
    await assertFails(updateDoc(doc(as('stake'), 'buildings', B), { tin: '0012345678' }));
  });

  it('the go-live date must be a timestamp', async () => {
    const db = as('owner');
    await assertSucceeds(updateDoc(doc(db, 'buildings', B), { goLiveDate: ts(2026, 7, 8) }));
    await assertFails(updateDoc(doc(db, 'buildings', B), { goLiveDate: '2026-07-08' }));
  });

  it('the go-live date cannot move once a month has been closed', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      updateDoc(doc(ctx.firestore(), 'buildings', B), {
        goLiveDate: ts(2026, 7, 8), closedThrough: ts(2026, 11, 30),
      }));
    const db = as('owner');
    // Moving it is refused; writing the same value through is still fine.
    await assertFails(updateDoc(doc(db, 'buildings', B), { goLiveDate: ts(2026, 8, 1) }));
    await assertSucceeds(updateDoc(doc(db, 'buildings', B), { goLiveDate: ts(2026, 7, 8) }));
  });
});

const account = (extra = {}) => ({
  type: 'current', bankName: 'Test Bank', last4: '9999', openingBalance: 1000000,
  purpose: 'Day to day', earmarks: [], ...extra,
});
const transfer = (uid, extra = {}) => ({
  fromAccountId: 'current', toAccountId: 'savings', amount: 500000, reason: 'Tax reserve',
  movedOn: ts(2026, 12, 5), recordedBy: uid, recordedByName: uid, recordedAt: serverTimestamp(),
  // 5,000 birr is under the 30,000 threshold, so it is done as recorded.
  status: 'approved', approvals: {}, decidedBy: null, decidedByName: null, decidedAt: null,
  ...extra,
});

/// A transfer over the threshold, which must wait for two owners.
const bigTransfer = (uid, extra = {}) => transfer(uid, {
  amount: 5000000, status: 'pending', ...extra,
});
const check = (uid, extra = {}) => ({
  accountId: 'current', bankSays: 1000000, ledgerSaid: 1000000, checkedOn: ts(2026, 12, 5),
  note: '', checkedBy: uid, checkedByName: uid, checkedAt: serverTimestamp(), ...extra,
});

const lease = (extra = {}) => ({
  unitId: 'G-01', tenantName: 'A Tenant', tenantPhone: '0911000000',
  monthlyRent: 8300000, dueDay: 1, start: ts(2026, 1, 1), end: null,
  deposit: 0, tenantWithholds: false, ...extra,
});

describe('withholding on a payment', () => {
  const withPay = (uid, extra = {}) => payment(uid, {
    amount: 4500000, withheldSantim: 500000, withholdingReceiptNo: 'WH-0412',
    allocations: { L1_202612: 5000000 }, ...extra,
  });

  const commit = async (db, id, body) => {
    const batch = writeBatch(db);
    batch.set(doc(db, path('payments', id)), body);
    batch.set(doc(db, path('audit', `payment_${id}`)), audit('fin', 'payment'));
    return batch.commit();
  };

  it('accepts cash plus a withheld amount with its receipt number', async () => {
    await assertSucceeds(commit(as('fin'), 'w1', withPay('fin')));
  });

  it('accepts a payment with nothing withheld', async () => {
    await assertSucceeds(commit(as('fin'), 'w2', withPay('fin', {
      amount: 5000000, withheldSantim: 0, withholdingReceiptNo: '',
    })));
  });

  it('refuses a withheld amount with no receipt number', async () => {
    await assertFails(commit(as('fin'), 'w3', withPay('fin', { withholdingReceiptNo: '' })));
  });

  it('refuses a receipt number when nothing was withheld', async () => {
    await assertFails(commit(as('fin'), 'w4', withPay('fin', {
      amount: 5000000, withheldSantim: 0, withholdingReceiptNo: 'WH-9',
    })));
  });

  it('refuses a negative or non-numeric withheld amount', async () => {
    await assertFails(commit(as('fin'), 'w5', withPay('fin', { withheldSantim: -500000 })));
    await assertFails(commit(as('fin'), 'w6', withPay('fin', { withheldSantim: '500000' })));
  });

  it('is still write-once once recorded', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('payments', 'wx')), withPay('fin')));
    await assertFails(updateDoc(doc(as('owner'), path('payments', 'wx')), { withheldSantim: 0 }));
    await assertFails(deleteDoc(doc(as('owner'), path('payments', 'wx'))));
  });
});

describe('leases', () => {
  it('finance saves a lease with an end date and a withholding flag', async () => {
    const db = as('fin');
    await assertSucceeds(setDoc(doc(db, path('leases', 'l1')), lease({
      end: ts(2027, 12, 31), tenantWithholds: true,
    })));
    // No end date is fine: the lease runs on.
    await assertSucceeds(setDoc(doc(db, path('leases', 'l2')), lease()));
  });

  it('rent by the day needs a last day, and the period is a closed list', async () => {
    const db = as('fin');
    await assertSucceeds(setDoc(doc(db, path('leases', 'd1')), lease({
      rentPeriod: 'daily', start: ts(2026, 12, 25), end: ts(2026, 12, 27),
    })));
    await assertSucceeds(setDoc(doc(db, path('leases', 'd2')), lease({ rentPeriod: 'monthly' })));
    await assertFails(setDoc(doc(db, path('leases', 'd3')), lease({ rentPeriod: 'daily' })));
    await assertFails(setDoc(doc(db, path('leases', 'd4')), lease({ rentPeriod: 'weekly', end: ts(2027, 1, 1) })));
  });

  it('refuses an end date before the start', async () => {
    await assertFails(setDoc(doc(as('fin'), path('leases', 'l3')), lease({
      start: ts(2026, 6, 1), end: ts(2026, 1, 1),
    })));
  });

  it('refuses a non-bool withholding flag and a negative deposit', async () => {
    const db = as('fin');
    await assertFails(setDoc(doc(db, path('leases', 'l4')), lease({ tenantWithholds: 'yes' })));
    await assertFails(setDoc(doc(db, path('leases', 'l5')), lease({ deposit: -1 })));
  });

  it('a member without "leases" cannot write one, and nobody deletes a lease', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('policy', 'approvals')), {
        requiredApprovers: 2, payday: null, defaultDueDay: 5,
        financeCapabilities: ['invoices', 'payments', 'expenses-enter', 'transfers-enter'],
      }));
    await assertFails(setDoc(doc(as('stake'), path('leases', 'l6')), lease()));
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('leases', 'l7')), lease()));
    await assertFails(deleteDoc(doc(as('owner'), path('leases', 'l7'))));
  });
});

describe('deadlines', () => {
  const deadline = (extra = {}) => ({
    title: 'Property tax', dueDate: ts(2027, 1, 8), amount: 12000000, note: '', done: false,
    doneAt: null, createdByName: 'o', ...extra,
  });

  it('a property tax is only done with a receipt number', async () => {
    const at = (id) => doc(as('owner'), path('deadlines', id));
    await assertSucceeds(setDoc(at('plain'), deadline({ done: true })));
    await assertSucceeds(setDoc(at('p1'), deadline({ kind: 'propertyTax', receiptNo: '' })));
    await assertFails(setDoc(at('p1'), deadline({ kind: 'propertyTax', receiptNo: '', done: true })));
    await assertSucceeds(setDoc(at('p1'), deadline({ kind: 'propertyTax', receiptNo: 'AA-77', done: true })));
    await assertFails(setDoc(at('p2'), deadline({ kind: 'something' })));
  });
});

describe('tax rates and thresholds', () => {
  const rules = (extra = {}) => ({
    label: 'Custom', companyRentalRate: 3000, vatRate: 1500,
    brackets: [{ upTo: 2400000, rate: 0 }, { upTo: null, rate: 3500 }],
    withholdingRate: 300, withholdingGoodsOver: 2000000, withholdingServicesOver: 1000000,
    minTurnoverTaxRate: 250, quarterlyAdvanceRate: 2500, lastYearProfitTax: 0,
    pensionEmployeeRate: 700, pensionEmployerRate: 1100, leaseAlertDays: 90, ...extra,
  });

  it('an owner sets every rate and threshold', async () => {
    await assertSucceeds(updateDoc(doc(as('owner'), 'buildings', B), { taxRules: rules() }));
  });

  it('accepts an employment schedule, and refuses an empty or huge one', async () => {
    const db = as('owner');
    await assertSucceeds(updateDoc(doc(db, 'buildings', B), {
      taxRules: rules({
        employmentBrackets: [
          { upTo: 200000, rate: 0 },
          { upTo: null, rate: 3500 },
        ],
      }),
    }));
    await assertFails(updateDoc(doc(db, 'buildings', B), {
      taxRules: rules({ employmentBrackets: [] }),
    }));
    await assertFails(updateDoc(doc(db, 'buildings', B), {
      taxRules: rules({
        employmentBrackets: Array.from({ length: 21 }, () => ({ upTo: null, rate: 0 })),
      }),
    }));
    await assertFails(updateDoc(doc(db, 'buildings', B), {
      taxRules: rules({ employmentBrackets: 'all of it' }),
    }));
  });

  it('an older stored map without the new keys still saves', async () => {
    await assertSucceeds(updateDoc(doc(as('owner'), 'buildings', B), {
      taxRules: {
        label: 'Old', companyRentalRate: 3000, vatRate: 1500,
        brackets: [{ upTo: null, rate: 3500 }],
      },
    }));
  });

  it('refuses a rate outside 0-100% and a negative threshold', async () => {
    const db = as('owner');
    for (const extra of [
      { withholdingRate: 10001 },
      { withholdingRate: -1 },
      { minTurnoverTaxRate: 20000 },
      { quarterlyAdvanceRate: -5 },
      { pensionEmployeeRate: 10001 },
      { pensionEmployerRate: -1 },
      { withholdingGoodsOver: -1 },
      { withholdingServicesOver: -1 },
      { lastYearProfitTax: -1 },
      { withholdingRate: '3' },
    ]) {
      await assertFails(updateDoc(doc(db, 'buildings', B), { taxRules: rules(extra) }));
    }
  });

  it('lease alerts must be between 1 and 365 days', async () => {
    const db = as('owner');
    await assertSucceeds(updateDoc(doc(db, 'buildings', B), { taxRules: rules({ leaseAlertDays: 1 }) }));
    await assertSucceeds(updateDoc(doc(db, 'buildings', B), { taxRules: rules({ leaseAlertDays: 365 }) }));
    await assertFails(updateDoc(doc(db, 'buildings', B), { taxRules: rules({ leaseAlertDays: 0 }) }));
    await assertFails(updateDoc(doc(db, 'buildings', B), { taxRules: rules({ leaseAlertDays: 366 }) }));
  });

  it('only an owner changes the rates', async () => {
    await assertFails(updateDoc(doc(as('fin'), 'buildings', B), { taxRules: rules() }));
    await assertFails(updateDoc(doc(as('stake'), 'buildings', B), { taxRules: rules() }));
  });
});

describe('billing', () => {
  beforeEach(async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('billing', 'subscription')), {
        plan: 'trial', status: 'active', provider: 'chapa',
      }));
  });

  it('every member can read the subscription', async () => {
    for (const uid of ['owner', 'fin', 'stake']) {
      await assertSucceeds(getDoc(doc(as(uid), path('billing', 'subscription'))));
    }
  });

  it('nobody can write it — not even an owner', async () => {
    for (const uid of ['owner', 'fin', 'stake']) {
      const db = as(uid);
      await assertFails(setDoc(doc(db, path('billing', 'subscription')), { plan: 'pro' }));
      await assertFails(updateDoc(doc(db, path('billing', 'subscription')), { status: 'active' }));
      await assertFails(deleteDoc(doc(db, path('billing', 'subscription'))));
      // Nor a brand new document alongside it.
      await assertFails(setDoc(doc(db, path('billing', 'invented')), { plan: 'pro' }));
    }
  });

  it('a stranger cannot read it', async () => {
    await assertFails(getDoc(doc(as('nobody'), path('billing', 'subscription'))));
  });
});

describe('accounts', () => {
  it('an owner adds an account; finance cannot by default', async () => {
    await assertSucceeds(setDoc(doc(as('owner'), path('accounts', 'a1')), account()));
    await assertFails(setDoc(doc(as('fin'), path('accounts', 'a2')), account()));
    await assertFails(setDoc(doc(as('stake'), path('accounts', 'a3')), account()));
  });

  it('finance can once granted "settings" — the same capability that covers units', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('policy', 'approvals')), {
        requiredApprovers: 2, payday: null, defaultDueDay: 5,
        financeCapabilities: ['invoices', 'payments', 'expenses-enter', 'transfers-enter', 'leases', 'settings'],
      }));
    await assertSucceeds(setDoc(doc(as('fin'), path('accounts', 'a4')), account()));
  });

  it('keeps only the last four digits of the account number', async () => {
    const db = as('owner');
    await assertSucceeds(setDoc(doc(db, path('accounts', 'ok')), account({ last4: '4321' })));
    // A cash box has no number at all.
    await assertSucceeds(setDoc(doc(db, path('accounts', 'box')), account({ type: 'cash', last4: '', bankName: '' })));
    await assertFails(setDoc(doc(db, path('accounts', 'bad1')), account({ last4: '12345' })));
    await assertFails(setDoc(doc(db, path('accounts', 'bad2')), account({ last4: '123' })));
    await assertFails(setDoc(doc(db, path('accounts', 'bad3')), account({ last4: '1000200030004000' })));
    await assertFails(setDoc(doc(db, path('accounts', 'bad4')), account({ last4: 1234 })));
  });

  it('refuses an unknown account type and is never deleted', async () => {
    const db = as('owner');
    await assertFails(setDoc(doc(db, path('accounts', 'x')), account({ type: 'crypto' })));
    await assertFails(deleteDoc(doc(db, path('accounts', 'current'))));
  });
});

describe('transfers between accounts', () => {
  it('finance moves money with an audit entry', async () => {
    const db = as('fin');
    const batch = writeBatch(db);
    batch.set(doc(db, path('transfers', 't1')), transfer('fin'));
    batch.set(doc(db, path('audit', 'transfer_t1')), audit('fin', 'transfer'));
    await assertSucceeds(batch.commit());
  });

  it('a transfer without its audit entry is refused', async () => {
    const db = as('fin');
    await assertFails(setDoc(doc(db, path('transfers', 't2')), transfer('fin')));
  });

  it('money cannot move to the account it came from', async () => {
    const db = as('fin');
    const batch = writeBatch(db);
    batch.set(doc(db, path('transfers', 't3')), transfer('fin', { toAccountId: 'current' }));
    batch.set(doc(db, path('audit', 'transfer_t3')), audit('fin', 'transfer'));
    await assertFails(batch.commit());
  });

  it('refuses a zero or negative amount, an unknown account and no reason', async () => {
    const db = as('fin');
    for (const [id, extra] of [
      ['t4', { amount: 0 }],
      ['t5', { amount: -500000 }],
      ['t6', { toAccountId: 'nosuch' }],
      ['t7', { fromAccountId: 'nosuch' }],
      ['t8', { reason: '' }],
    ]) {
      const batch = writeBatch(db);
      batch.set(doc(db, path('transfers', id)), transfer('fin', extra));
      batch.set(doc(db, path('audit', `transfer_${id}`)), audit('fin', 'transfer'));
      await assertFails(batch.commit());
    }
  });

  it('a large transfer must be recorded as pending, not done', async () => {
    const db = as('fin');
    const send = (id, body) => {
      const b = writeBatch(db);
      b.set(doc(db, path('transfers', id)), body);
      b.set(doc(db, path('audit', `transfer_${id}`)), audit('fin', 'transfer'));
      return b.commit();
    };
    // Finance cannot wave a big move through by calling it approved.
    await assertFails(send('tb1', bigTransfer('fin', { status: 'approved' })));
    await assertSucceeds(send('tb2', bigTransfer('fin')));
    // Nor carry an approval it has no right to.
    await assertFails(send('tb3', bigTransfer('fin', {
      approvals: { owner: { name: 'owner', at: serverTimestamp() } },
    })));
  });

  it('a pending transfer takes two different owners', async () => {
    const db = as('fin');
    const b = writeBatch(db);
    b.set(doc(db, path('transfers', 'tp')), bigTransfer('fin'));
    b.set(doc(db, path('audit', 'transfer_tp')), audit('fin', 'transfer'));
    await assertSucceeds(b.commit());

    const decide = (uid, prior, done) => {
      const d = as(uid);
      const w = writeBatch(d);
      w.update(doc(d, path('transfers', 'tp')), {
        approvals: { ...prior, [uid]: { name: uid, at: serverTimestamp() } },
        status: done ? 'approved' : 'pending',
        decidedBy: done ? uid : null,
        decidedByName: done ? uid : null,
        decidedAt: done ? serverTimestamp() : null,
      });
      w.set(doc(d, path('audit', `transferdecision_tp_${uid}`)), audit(uid, 'approval'));
      return w.commit();
    };
    const heldBy = (uid) => ({ [uid]: { name: uid, at: ts(2026, 12, 5) } });

    await assertFails(decide('fin', {}, false));          // finance cannot approve
    await assertFails(decide('owner', {}, true));          // one owner is not enough
    await assertSucceeds(decide('owner', {}, false));
    await assertFails(decide('owner', heldBy('owner'), true)); // not twice
    await assertSucceeds(decide('owner2', heldBy('owner'), true));
  });

  it('the money on a transfer can never be edited', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('transfers', 'tm')), bigTransfer('fin')));
    const db = as('owner');
    for (const change of [
      { amount: 1 },
      { fromAccountId: 'savings' },
      { toAccountId: 'current' },
      { reason: 'something else' },
      { movedOn: ts(2026, 12, 9) },
    ]) {
      const w = writeBatch(db);
      w.update(doc(db, path('transfers', 'tm')), {
        ...change,
        approvals: { owner: { name: 'owner', at: serverTimestamp() } },
        status: 'pending', decidedBy: null, decidedByName: null, decidedAt: null,
      });
      w.set(doc(db, path('audit', 'transferdecision_tm_owner')), audit('owner', 'approval'));
      await assertFails(w.commit());
    }
  });

  it('finance without "transfers-enter" cannot move money, and nobody edits a transfer', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('policy', 'approvals')), {
        requiredApprovers: 2, payday: null, defaultDueDay: 5,
        financeCapabilities: ['invoices', 'payments', 'expenses-enter', 'leases'],
      }));
    const sdb = as('stake');
    const batch = writeBatch(sdb);
    batch.set(doc(sdb, path('transfers', 't9')), transfer('stake'));
    batch.set(doc(sdb, path('audit', 'transfer_t9')), audit('stake', 'transfer'));
    await assertFails(batch.commit());

    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('transfers', 'tx')), transfer('fin')));
    await assertFails(updateDoc(doc(as('owner'), path('transfers', 'tx')), { amount: 1 }));
    await assertFails(deleteDoc(doc(as('owner'), path('transfers', 'tx'))));
  });

  describe('with a required-approvers policy of one', () => {
    beforeEach(async () => {
      await env.withSecurityRulesDisabled((ctx) =>
        setDoc(doc(ctx.firestore(), path('policy', 'approvals')),
          { requiredApprovers: 1, payday: null, defaultDueDay: 5 }));
    });

    it('the recording owner completes a large transfer on the spot', async () => {
      const db = as('owner');
      const b = writeBatch(db);
      b.set(doc(db, path('transfers', 'tr1')), bigTransfer('owner', {
        status: 'approved',
        approvals: { owner: { name: 'owner', at: serverTimestamp() } },
        decidedBy: 'owner', decidedByName: 'owner', decidedAt: serverTimestamp(),
      }));
      b.set(doc(db, path('audit', 'transfer_tr1')), audit('owner', 'transfer'));
      await assertSucceeds(b.commit());
    });

    it('finance still cannot claim it approved on zero approvals', async () => {
      const db = as('fin');
      const b = writeBatch(db);
      b.set(doc(db, path('transfers', 'tr2')), bigTransfer('fin', { status: 'approved' }));
      b.set(doc(db, path('audit', 'transfer_tr2')), audit('fin', 'transfer'));
      await assertFails(b.commit());
    });
  });
});

describe('checking an account against the bank', () => {
  it('finance records a check with its audit entry', async () => {
    const db = as('fin');
    const batch = writeBatch(db);
    batch.set(doc(db, path('reconciliations', 'c1')), check('fin'));
    batch.set(doc(db, path('audit', 'check_c1')), audit('fin', 'reconciliation'));
    await assertSucceeds(batch.commit());
  });

  it('a zero or overdrawn statement figure is legal', async () => {
    const db = as('fin');
    for (const [id, bankSays] of [['c2', 0], ['c3', -250000]]) {
      const batch = writeBatch(db);
      batch.set(doc(db, path('reconciliations', id)), check('fin', { bankSays }));
      batch.set(doc(db, path('audit', `check_${id}`)), audit('fin', 'reconciliation'));
      await assertSucceeds(batch.commit());
    }
  });

  it('refuses an unknown account, a missing audit entry and any later edit', async () => {
    const db = as('fin');
    const bad = writeBatch(db);
    bad.set(doc(db, path('reconciliations', 'c4')), check('fin', { accountId: 'nosuch' }));
    bad.set(doc(db, path('audit', 'check_c4')), audit('fin', 'reconciliation'));
    await assertFails(bad.commit());

    await assertFails(setDoc(doc(db, path('reconciliations', 'c5')), check('fin')));

    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('reconciliations', 'cx')), check('fin')));
    await assertFails(updateDoc(doc(as('owner'), path('reconciliations', 'cx')), { bankSays: 1 }));
    await assertFails(deleteDoc(doc(as('owner'), path('reconciliations', 'cx'))));
  });
});

describe('payments and expenses must name an account', () => {
  it('refuses a payment with a missing or unknown accountId', async () => {
    const db = as('fin');
    for (const [id, extra] of [['pa', { accountId: '' }], ['pb', { accountId: 'nosuch' }]]) {
      const batch = writeBatch(db);
      batch.set(doc(db, path('payments', id)), payment('fin', extra));
      batch.set(doc(db, path('audit', `payment_${id}`)), audit('fin', 'payment'));
      await assertFails(batch.commit());
    }
  });

  it('refuses an expense with an unknown accountId', async () => {
    const db = as('fin');
    const batch = writeBatch(db);
    batch.set(doc(db, path('expenses', 'xa')), expense('fin', 100000, 'approved', { accountId: 'nosuch' }));
    batch.set(doc(db, path('audit', 'expense_xa')), audit('fin', 'expense'));
    await assertFails(batch.commit());
  });
});

describe('shareholder shares', () => {
  const shares = (...bps) => bps.map((b, i) => ({ uid: `holder${i + 1}`, bps: b }));

  it('accepts shares that make exactly 100%', async () => {
    const db = as('owner');
    await assertSucceeds(updateDoc(doc(db, 'buildings', B), { shares: shares(2000, 2000, 2000, 2000, 2000) }));
    await assertSucceeds(updateDoc(doc(db, 'buildings', B), { shares: shares(5000, 3000, 2000) }));
    // Uneven thirds still have to be made to total 10000 by the client.
    await assertSucceeds(updateDoc(doc(db, 'buildings', B), { shares: shares(3334, 3333, 3333) }));
  });

  it('refuses a total that is not 100%', async () => {
    const db = as('owner');
    await assertFails(updateDoc(doc(db, 'buildings', B), { shares: shares(2000, 2000, 2000, 2000, 1500) }));
    await assertFails(updateDoc(doc(db, 'buildings', B), { shares: shares(2000, 2000, 2000, 2000, 2500) }));
    await assertFails(updateDoc(doc(db, 'buildings', B), { shares: shares(3333, 3333, 3333) }));
    await assertFails(updateDoc(doc(db, 'buildings', B), { shares: shares(10000, 1) }));
  });

  it('allows an empty list, because nothing is set at the start', async () => {
    await assertSucceeds(updateDoc(doc(as('owner'), 'buildings', B), { shares: [] }));
  });

  it('refuses a zero, negative or oversized share, and bad shapes', async () => {
    const db = as('owner');
    await assertFails(updateDoc(doc(db, 'buildings', B), { shares: shares(10000, 0) }));
    await assertFails(updateDoc(doc(db, 'buildings', B), { shares: shares(12000, -2000) }));
    await assertFails(updateDoc(doc(db, 'buildings', B), { shares: [{ uid: 'holder1', bps: '10000' }] }));
    await assertFails(updateDoc(doc(db, 'buildings', B), { shares: [{ uid: '', bps: 10000 }] }));
    await assertFails(updateDoc(doc(db, 'buildings', B), { shares: 10000 }));
  });

  it('refuses more than ten shareholders, even when they total 100%', async () => {
    // Eleven shares of 1000, 909... would not total; use ten 900s plus one
    // 1000 so the only fault is the length.
    const eleven = Array.from({ length: 11 }, (_, i) => ({ uid: `h${i}`, bps: i === 10 ? 1000 : 900 }));
    await assertFails(updateDoc(doc(as('owner'), 'buildings', B), { shares: eleven }));
  });

  it('only an owner sets the shares', async () => {
    const ok = shares(2000, 2000, 2000, 2000, 2000);
    await assertFails(updateDoc(doc(as('fin'), 'buildings', B), { shares: ok }));
    await assertFails(updateDoc(doc(as('stake'), 'buildings', B), { shares: ok }));
  });
});

describe('the audit scroll', () => {
  it('cannot be edited or deleted', async () => {
    await assertFails(updateDoc(doc(as('owner'), path('audit', 'a0')), { summary: 'nothing happened' }));
    await assertFails(deleteDoc(doc(as('owner'), path('audit', 'a0'))));
  });

  it('entries cannot be written in someone else\'s name', async () => {
    await assertFails(setDoc(doc(as('fin'), path('audit', 'fake')), { ...audit('fin', 'setting'), actorUid: 'owner' }));
  });
});

describe('invites', () => {
  const later = Timestamp.fromDate(new Date(Date.now() + 3 * 864e5));
  beforeEach(async () => {
    await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), 'invites', 'ABCDEFGHJK'), {
      buildingId: B, buildingName: 'Test Tower', roles: ['finance'], note: 'Accountant', createdBy: 'owner',
      createdByName: 'owner', createdAt: Timestamp.now(), expiresAt: later, usedBy: null, usedAt: null,
    }));
  });

  const join = (uid, roles = ['finance']) => {
    const db = as(uid);
    const b = writeBatch(db);
    b.update(doc(db, 'invites', 'ABCDEFGHJK'), { usedBy: uid, usedAt: serverTimestamp() });
    b.set(doc(db, path('members', uid)), { uid, name: uid, email: '', roles, note: 'Accountant', inviteCode: 'ABCDEFGHJK' });
    b.set(doc(db, path('audit', `join_${uid}`)), audit(uid, 'member'));
    b.set(doc(db, 'userBuildings', uid), { buildingId: B });
    return b.commit();
  };

  it('a new user joins once, with exactly the invite\'s role', async () => {
    await assertFails(join('newbie', ['owner'])); // can't upgrade the roles
    await assertSucceeds(join('newbie'));
    await assertFails(join('second')); // already used
  });

  it('only owners create invites; codes cannot be listed', async () => {
    const inv = {
      buildingId: B, buildingName: 'Test Tower', roles: ['finance'], note: '', createdBy: 'fin',
      createdByName: 'fin', createdAt: serverTimestamp(), expiresAt: later, usedBy: null, usedAt: null,
    };
    await assertFails(setDoc(doc(as('fin'), 'invites', 'ZZZZZZZZZZ'), inv));
    await assertSucceeds(setDoc(doc(as('owner'), 'invites', 'YYYYYYYYYY'), { ...inv, createdBy: 'owner' }));
  });
});

describe('staff on the payroll', () => {
  const person = (extra = {}) => ({
    name: 'Guard One', role: 'Guard · night', monthlyGross: 600000, phone: '+251911000000',
    startedOn: ts(2025, 7, 1), endedOn: null, ...extra,
  });

  it('an owner adds and edits somebody', async () => {
    const db = as('owner');
    await assertSucceeds(setDoc(doc(db, path('staff', 's1')), person()));
    await assertSucceeds(setDoc(doc(db, path('staff', 's1')), person({ monthlyGross: 700000 })));
  });

  it('finance may read but not write', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('staff', 'sx')), person()));
    await assertSucceeds(getDoc(doc(as('fin'), path('staff', 'sx'))));
    await assertSucceeds(getDoc(doc(as('stake'), path('staff', 'sx'))));
    await assertFails(setDoc(doc(as('fin'), path('staff', 's2')), person()));
    await assertFails(setDoc(doc(as('stake'), path('staff', 's3')), person()));
  });

  it('finance can once granted "payroll"', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('policy', 'approvals')), {
        requiredApprovers: 2, payday: null, defaultDueDay: 5,
        financeCapabilities: ['invoices', 'payments', 'expenses-enter', 'transfers-enter', 'leases', 'payroll'],
      }));
    await assertSucceeds(setDoc(doc(as('fin'), path('staff', 's4')), person()));
  });

  it('refuses no name, no role, a zero salary and leaving before starting', async () => {
    const db = as('owner');
    for (const [id, extra] of [
      ['b1', { name: '' }],
      ['b2', { role: '' }],
      ['b3', { monthlyGross: 0 }],
      ['b4', { monthlyGross: -100 }],
      ['b5', { endedOn: ts(2025, 6, 1) }],
    ]) {
      await assertFails(setDoc(doc(db, path('staff', id)), person(extra)));
    }
  });

  it('a last day on or after the start day is fine', async () => {
    const db = as('owner');
    await assertSucceeds(setDoc(doc(db, path('staff', 'g1')), person({ endedOn: ts(2025, 7, 1) })));
    await assertSucceeds(setDoc(doc(db, path('staff', 'g2')), person({ endedOn: ts(2026, 12, 31) })));
  });

  it('nobody is ever deleted — a sealed pay run names them', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), path('staff', 'sd')), person()));
    await assertFails(deleteDoc(doc(as('owner'), path('staff', 'sd'))));
  });
});

describe('pay runs', () => {
  const line = (extra = {}) => ({
    staffId: 's1', name: 'Guard One', role: 'Guard · night',
    gross: 600000, incomeTax: 70000, employeePension: 42000, employerPension: 66000, ...extra,
  });
  const empty = { at: null, receiptNo: '' };
  const run = (uid, extra = {}) => ({
    year: 2026, month: 11, lines: [line()],
    sealedBy: uid, sealedByName: uid, sealedAt: serverTimestamp(),
    salariesPaid: empty, taxPaid: empty, pensionPaid: empty, ...extra,
  });
  const seal = (uid, id, body) => {
    const db = as(uid);
    const b = writeBatch(db);
    b.set(doc(db, path('payruns', id)), body ?? run(uid));
    b.set(doc(db, path('audit', `payrun_${id}`)), audit(uid, 'payroll'));
    return b.commit();
  };

  it('an owner seals a month, with its audit entry', async () => {
    await assertSucceeds(seal('owner', '202611'));
  });

  it('a pay run without its audit entry is refused', async () => {
    const db = as('owner');
    await assertFails(setDoc(doc(db, path('payruns', '202611')), run('owner')));
  });

  it('finance cannot seal a pay run', async () => {
    await assertFails(seal('fin', '202611', run('fin')));
  });

  it('the id has to be the month it says it is', async () => {
    await assertFails(seal('owner', '202612'));
    await assertFails(seal('owner', 'november'));
    await assertSucceeds(seal('owner', '202601', run('owner', { month: 1 })));
  });

  it('refuses an impossible month, no lines and a run sealed in another name', async () => {
    await assertFails(seal('owner', '202613', run('owner', { month: 13 })));
    await assertFails(seal('owner', '202600', run('owner', { month: 0 })));
    await assertFails(seal('owner', '202611', run('owner', { lines: [] })));
    await assertFails(seal('owner', '202611', run('owner', { sealedBy: 'owner2' })));
  });

  it('a month cannot be run twice, and a sealed run cannot be changed or deleted', async () => {
    await assertSucceeds(seal('owner', '202611'));
    await assertFails(seal('owner', '202611'));
    await assertFails(updateDoc(doc(as('owner'), path('payruns', '202611')), { lines: [line({ gross: 1 })] }));
    await assertFails(deleteDoc(doc(as('owner'), path('payruns', '202611'))));
  });

  it('every member reads the pay run', async () => {
    await assertSucceeds(seal('owner', '202611'));
    for (const uid of ['fin', 'stake', 'owner2']) {
      await assertSucceeds(getDoc(doc(as(uid), path('payruns', '202611'))));
    }
  });

  it('each payment is recorded once, with a receipt number', async () => {
    await assertSucceeds(seal('owner', '202611'));
    const ref = (uid) => doc(as(uid), path('payruns', '202611'));
    const paid = { at: serverTimestamp(), receiptNo: 'RCT-1' };

    await assertFails(updateDoc(ref('owner'), { taxPaid: { at: serverTimestamp(), receiptNo: '' } }));
    await assertSucceeds(updateDoc(ref('owner'), { taxPaid: paid }));
    // Already recorded: it cannot be re-dated, re-referenced or cleared.
    await assertFails(updateDoc(ref('owner'), { taxPaid: { at: serverTimestamp(), receiptNo: 'RCT-2' } }));
    await assertFails(updateDoc(ref('owner'), { taxPaid: empty }));
    // The other two are still open.
    await assertSucceeds(updateDoc(ref('owner2'), { salariesPaid: { ...paid, receiptNo: 'RCT-3' } }));
    await assertFails(updateDoc(ref('fin'), { pensionPaid: { ...paid, receiptNo: 'RCT-4' } }));
  });
});

describe('sealing the opening position', () => {
  const sealRef = (uid) => doc(as(uid), path('seal', 'opening'));
  const confirm = (uid, body) => {
    const db = as(uid);
    const b = writeBatch(db);
    b.set(doc(db, path('seal', 'opening')), body);
    b.set(doc(db, path('audit', `seal_${uid}`)), audit(uid, 'seal'));
    return b.commit();
  };
  const mine = (uid) => ({ [uid]: { name: uid, at: serverTimestamp() } });
  const theirs = (uid) => ({ [uid]: { name: uid, at: Timestamp.now() } });

  it('one owner confirms, the second seals it', async () => {
    await assertSucceeds(confirm('owner', { approvals: mine('owner'), sealedAt: null }));
    await assertSucceeds(confirm('owner2', {
      approvals: { ...theirs('owner'), ...mine('owner2') },
      sealedAt: serverTimestamp(),
    }));
    const seal = await getDoc(sealRef('stake'));
    assert.equal(Object.keys(seal.data().approvals).length, 2);
  });

  it('one owner alone cannot seal it', async () => {
    await assertFails(confirm('owner', { approvals: mine('owner'), sealedAt: serverTimestamp() }));
  });

  it('the same owner cannot count twice', async () => {
    await assertSucceeds(confirm('owner', { approvals: mine('owner'), sealedAt: null }));
    await assertFails(confirm('owner', { approvals: mine('owner'), sealedAt: null }));
    await assertFails(confirm('owner', {
      approvals: { ...theirs('owner'), ...mine('owner') },
      sealedAt: serverTimestamp(),
    }));
  });

  it('finance cannot confirm, and nobody can confirm in another name', async () => {
    await assertFails(confirm('fin', { approvals: mine('fin'), sealedAt: null }));
    await assertFails(confirm('stake', { approvals: mine('stake'), sealedAt: null }));
    await assertFails(confirm('owner', { approvals: theirs('owner2'), sealedAt: null }));
  });

  it('a confirmation needs its own audit entry', async () => {
    await assertFails(setDoc(sealRef('owner'), { approvals: mine('owner'), sealedAt: null }));
    const db = as('owner');
    const wrongId = writeBatch(db);
    wrongId.set(doc(db, path('seal', 'opening')), { approvals: mine('owner'), sealedAt: null });
    wrongId.set(doc(db, path('audit', 'seal_owner2')), audit('owner', 'seal'));
    await assertFails(wrongId.commit());
  });

  it('every member can read it; nobody can delete it', async () => {
    await assertSucceeds(confirm('owner', { approvals: mine('owner'), sealedAt: null }));
    for (const uid of ['fin', 'stake', 'owner2']) {
      await assertSucceeds(getDoc(sealRef(uid)));
    }
    await assertFails(deleteDoc(sealRef('owner')));
  });

  describe('once it is sealed', () => {
    beforeEach(async () => {
      await env.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await updateDoc(doc(db, 'buildings', B), { goLiveDate: ts(2026, 7, 8) });
        await setDoc(doc(db, path('seal', 'opening')), {
          approvals: { owner: { name: 'owner', at: Timestamp.now() }, owner2: { name: 'owner2', at: Timestamp.now() } },
          sealedAt: Timestamp.now(),
        });
      });
    });

    it('cannot be confirmed or sealed again', async () => {
      await assertFails(confirm('fin', { approvals: mine('fin'), sealedAt: null }));
      await assertFails(confirm('owner', {
        approvals: { ...theirs('owner'), ...theirs('owner2'), ...mine('owner') },
        sealedAt: serverTimestamp(),
      }));
    });

    it('the start date is frozen, but other settings still change', async () => {
      await assertFails(updateDoc(doc(as('owner'), 'buildings', B), { goLiveDate: ts(2026, 8, 1) }));
      await assertSucceeds(updateDoc(doc(as('owner'), 'buildings', B), { name: 'Still Editable' }));
    });

    it('an opening balance cannot be edited, and no account may claim one', async () => {
      await assertFails(updateDoc(doc(as('owner'), path('accounts', 'current')), { openingBalance: 500000 }));
      const account = {
        type: 'cash', bankName: '', last4: '', purpose: 'Petty cash', earmarks: [],
      };
      await assertFails(setDoc(doc(as('owner'), path('accounts', 'extra')), { ...account, openingBalance: 100000 }));
      await assertSucceeds(setDoc(doc(as('owner'), path('accounts', 'extra')), { ...account, openingBalance: 0 }));
    });

    it('no new opening-balance invoice can be raised, but rent carries on', async () => {
      const db = as('fin');
      const opening = {
        number: 'OPEN-1', leaseId: 'L9', unitId: 'u', unitLabel: '4-01', tenantName: 'T',
        year: 2026, month: 7, rent: 5000000, vat: 0, dueDate: ts(2026, 7, 8), issuedAt: serverTimestamp(),
        voided: false, kind: 'opening', issueAuditId: 'open_1',
      };
      const b = writeBatch(db);
      b.set(doc(db, path('invoices', 'L9_opening')), opening);
      b.set(doc(db, path('audit', 'open_1')), audit('fin', 'invoice'));
      await assertFails(b.commit());

      const rent = writeBatch(db);
      rent.set(doc(db, path('invoices', 'L9_202701')), {
        ...opening, kind: 'rent', year: 2027, month: 1, number: 'INV-1',
        dueDate: ts(2027, 1, 1), issueAuditId: 'rent_1',
      });
      rent.set(doc(db, path('audit', 'rent_1')), audit('fin', 'invoice'));
      await assertSucceeds(rent.commit());
    });
  });
});

describe('approvals and payroll policy', () => {
  const policyRef = (uid) => doc(as(uid), path('policy', 'approvals'));
  const policy = (extra = {}) => ({
    requiredApprovers: 2, payday: null, defaultDueDay: 5,
    financeCapabilities: ['invoices', 'payments', 'expenses-enter', 'transfers-enter', 'leases'],
    managerCapabilities: ['invoices', 'payments', 'expenses-enter', 'leases'],
    ...extra,
  });

  it('an owner sets it, within range', async () => {
    await assertSucceeds(setDoc(policyRef('owner'), policy({ requiredApprovers: 1 })));
    await assertSucceeds(setDoc(policyRef('owner'), policy({ requiredApprovers: 3, payday: 25 })));
    await assertFails(setDoc(policyRef('owner'), policy({ requiredApprovers: 0 })));
    await assertFails(setDoc(policyRef('owner'), policy({ requiredApprovers: 4 })));
    await assertFails(setDoc(policyRef('owner'), policy({ payday: 0 })));
    await assertFails(setDoc(policyRef('owner'), policy({ payday: 32 })));
    await assertFails(setDoc(policyRef('owner'), policy({ defaultDueDay: 0 })));
    await assertFails(setDoc(policyRef('owner'), policy({ defaultDueDay: 32 })));
  });

  it('a blank payday means the last day, and that is allowed', async () => {
    await assertSucceeds(setDoc(policyRef('owner'), policy({ payday: null })));
  });

  it('finance cannot set it, but every member reads it', async () => {
    await assertFails(setDoc(policyRef('fin'), policy()));
    await assertFails(setDoc(policyRef('stake'), policy()));
    await assertFails(setDoc(policyRef('mgr'), policy()));
    await assertSucceeds(setDoc(policyRef('owner'), policy()));
    for (const uid of ['fin', 'stake', 'mgr', 'owner2']) {
      await assertSucceeds(getDoc(policyRef(uid)));
    }
  });

  it('only the fixed id "approvals" is allowed, and it cannot be deleted', async () => {
    await assertFails(setDoc(doc(as('owner'), path('policy', 'other')), policy()));
    await assertSucceeds(setDoc(policyRef('owner'), policy()));
    await assertFails(deleteDoc(policyRef('owner')));
  });

  it('the matrix is a closed list — nothing outside kCapabilities, at most seven', async () => {
    await assertSucceeds(setDoc(policyRef('owner'), policy({ financeCapabilities: ['payroll', 'settings'] })));
    await assertSucceeds(setDoc(policyRef('owner'), policy({ financeCapabilities: [] })));
    await assertSucceeds(setDoc(policyRef('owner'), policy({ managerCapabilities: ['payroll'] })));
    await assertFails(setDoc(policyRef('owner'), policy({ financeCapabilities: ['made-up'] })));
    await assertFails(setDoc(policyRef('owner'), policy({ managerCapabilities: ['made-up'] })));
    await assertFails(setDoc(policyRef('owner'), policy({ managerCapabilities: 'leases' })));
    await assertFails(setDoc(policyRef('owner'), policy({
      financeCapabilities: ['invoices', 'payments', 'expenses-enter', 'transfers-enter', 'leases', 'settings', 'payroll', 'settings'],
    })));
    await assertFails(setDoc(policyRef('owner'), policy({ financeCapabilities: 'invoices' })));
  });
});

describe('the devices a person is reachable on', () => {
  const device = (extra = {}) => ({
    platform: 'android',
    updatedAt: serverTimestamp(),
    label: 'Pixel 8',
    ...extra,
  });
  const ref = (owner, who = owner, token = 'tok1') =>
    doc(as(who), 'userBuildings', owner, 'devices', token);

  it('a person registers their own device, and updates it', async () => {
    await assertSucceeds(setDoc(ref('owner'), device()));
    await assertSucceeds(setDoc(ref('owner'), device({ label: 'Pixel 8 Pro' })));
  });

  it('every platform the app runs on is allowed, and nothing else', async () => {
    for (const platform of ['android', 'ios', 'web', 'macos']) {
      await assertSucceeds(setDoc(ref('owner', 'owner', platform), device({ platform })));
    }
    await assertFails(setDoc(ref('owner', 'owner', 'bad'), device({ platform: 'nintendo' })));
  });

  it('nobody reads or writes anybody else\'s devices', async () => {
    await assertSucceeds(setDoc(ref('owner'), device()));
    // Not even another owner of the same building: who is reachable on which
    // phone is not a list a member should be able to assemble.
    await assertFails(getDoc(ref('owner', 'owner2')));
    await assertFails(setDoc(ref('owner', 'owner2'), device()));
    await assertFails(deleteDoc(ref('owner', 'fin')));
    await assertFails(getDoc(ref('owner', 'stake')));
  });

  it('a signed-out stranger gets nothing', async () => {
    const anon = env.unauthenticatedContext().firestore();
    await assertFails(getDoc(doc(anon, 'userBuildings', 'owner', 'devices', 'tok1')));
    await assertFails(setDoc(doc(anon, 'userBuildings', 'owner', 'devices', 'tok1'), device()));
  });

  it('a device record carries only what sending needs', async () => {
    await assertFails(setDoc(ref('owner'), { platform: 'android' }));
    await assertFails(setDoc(ref('owner'), { updatedAt: serverTimestamp() }));
    await assertFails(setDoc(ref('owner'), device({ label: 'x'.repeat(200) })));
  });

  it('a person removes their own device, which is how a sign-out is honoured', async () => {
    await assertSucceeds(setDoc(ref('owner'), device()));
    await assertSucceeds(deleteDoc(ref('owner')));
  });

  it('registering a device grants nothing in any building', async () => {
    await assertSucceeds(setDoc(ref('stake'), device()));
    // Having a phone in this building grants no write anywhere: the
    // building document itself is owner-only.
    await assertFails(updateDoc(doc(as('stake'), 'buildings', B), { name: 'Renamed' }));
  });
});

describe('the platform super admin', () => {
  // A custom claim, not a membership: 'matty' appears in no members list.
  const admin = () => env.authenticatedContext('matty', { superAdmin: true }).firestore();
  const policy = (extra = {}) => ({
    requiredApprovers: 2, payday: null, defaultDueDay: 5,
    financeCapabilities: ['invoices', 'payments', 'expenses-enter', 'transfers-enter', 'leases'],
    managerCapabilities: ['invoices', 'payments', 'expenses-enter', 'leases'],
    ...extra,
  });

  it('reads any building and lists them all, with no membership', async () => {
    const db = admin();
    const building = await assertSucceeds(getDoc(doc(db, 'buildings', B)));
    assert.equal(building.data().name, 'Test Tower');
    const all = await assertSucceeds(getDocs(collection(db, 'buildings')));
    assert.deepEqual(all.docs.map((d) => d.id), [B]);
    await assertSucceeds(getDoc(doc(db, path('members', 'owner'))));
    await assertSucceeds(getDocs(collection(db, path('members'))));
  });

  it('a signed-in user without the claim is still an outsider', async () => {
    const other = 'not-a-member';
    const plain = env.authenticatedContext(other).firestore();
    await assertFails(getDoc(doc(plain, 'buildings', B)));
    await assertFails(getDoc(doc(plain, path('members', 'owner'))));
    // A false claim is not the claim either.
    const falseClaim = env.authenticatedContext('matty', { superAdmin: false }).firestore();
    await assertFails(getDoc(doc(falseClaim, 'buildings', B)));
    await assertFails(getDoc(doc(falseClaim, path('members', 'owner'))));
  });

  it('changes any member\'s roles anywhere, but only to a real role set', async () => {
    const db = admin();
    await assertSucceeds(updateDoc(doc(db, path('members', 'fin')), { roles: ['finance', 'manager'] }));
    await assertSucceeds(updateDoc(doc(db, path('members', 'owner')), { roles: ['owner', 'finance'] }));
    await assertFails(updateDoc(doc(db, path('members', 'fin')), { roles: [] }));
    await assertFails(updateDoc(doc(db, path('members', 'fin')), { roles: ['stakeholder'] }));
    await assertFails(updateDoc(doc(db, path('members', 'fin')), { roles: 'finance' }));
    // Not a back door into membership: adding somebody is still an owner's
    // or an invite's job.
    await assertFails(setDoc(doc(db, path('members', 'stranger')), {
      uid: 'stranger', name: 'stranger', email: 's@x.et', roles: ['finance'], note: '',
    }));
  });

  it('edits the permissions matrix anywhere', async () => {
    const db = admin();
    await assertSucceeds(setDoc(doc(db, path('policy', 'approvals')), policy({ managerCapabilities: ['leases'] })));
    await assertSucceeds(updateDoc(doc(db, path('policy', 'approvals')), { financeCapabilities: ['payments'] }));
    await assertFails(setDoc(doc(db, path('policy', 'approvals')), policy({ financeCapabilities: ['made-up'] })));
    await assertSucceeds(getDoc(doc(db, path('policy', 'approvals'))));
  });

  it('keeps its hands off the money', async () => {
    const db = admin();
    await assertFails(setDoc(doc(db, path('payments', 'p1')), payment('matty')));
    await assertFails(setDoc(doc(db, path('expenses', 'e1')), expense('matty', 100, 'approved')));
    await assertFails(setDoc(doc(db, path('transfers', 't1')), {
      amount: 100, reason: 'x', fromAccountId: 'current', toAccountId: 'savings',
      movedOn: ts(2026, 12, 5), recordedBy: 'matty', recordedAt: serverTimestamp(),
      status: 'approved', approvals: {},
    }));
    await assertFails(updateDoc(doc(db, path('invoices', 'L1_202612')), { voided: true }));
    // And no audit line of its own either: a role change is not a money
    // entry, and the audit path stays members-only.
    await assertFails(setDoc(doc(db, path('audit', 'sa1')), audit('matty', 'member')));
  });

  it('cannot change a building\'s own settings, its seal, staff, pay runs or billing', async () => {
    const db = admin();
    await assertFails(updateDoc(doc(db, 'buildings', B), { name: 'Renamed' }));
    await assertFails(setDoc(doc(db, path('seal', 'opening')), {
      approvals: { matty: serverTimestamp() }, sealedAt: null,
    }));
    await assertFails(setDoc(doc(db, path('staff', 's1')), {
      name: 'A', role: 'Clerk', monthlyGross: 100, startedOn: ts(2026, 1, 1),
    }));
    await assertFails(setDoc(doc(db, path('payruns', '202612')), {
      year: 2026, month: 12, lines: [{ name: 'A', gross: 100 }],
      sealedBy: 'matty', sealedAt: serverTimestamp(),
      salariesPaid: { at: null }, taxPaid: { at: null }, pensionPaid: { at: null },
    }));
    await assertFails(setDoc(doc(db, path('billing', 'sub')), { plan: 'paid' }));
  });
});

describe('pages and single actions', () => {
  const FULL = ['invoices', 'payments', 'expenses-enter', 'transfers-enter', 'leases', 'settings', 'payroll'];
  const policyDoc = (extra = {}) => ({
    requiredApprovers: 2, payday: null, defaultDueDay: 5,
    financeCapabilities: FULL, managerCapabilities: FULL, ...extra,
  });
  const seed = (extra) => env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, path('policy', 'approvals')), policyDoc(extra));
    await setDoc(doc(db, path('staff', 's0')), {
      name: 'Guard', role: 'Guard', monthlyGross: 500000, startedOn: ts(2026, 1, 1), endedOn: null, phone: '',
    });
    await setDoc(doc(db, path('payruns', '202611')), { year: 2026, month: 11 });
  });
  const pay = (uid, id, extra = {}) => {
    const db = as(uid);
    return writeBatch(db)
      .set(doc(db, path('payments', id)), payment(uid, extra))
      .set(doc(db, path('audit', 'payment_' + id)), audit(uid, extra.amount < 0 ? 'reversal' : 'payment'))
      .commit();
  };
  const reversal = { amount: -100, allocations: { L1_202612: -100 }, reversesPaymentId: 'p0' };
  const unit = { floor: 3, label: '3-02', type: 'office', use: 'commercial', sizeSqm: 100, defaultRent: 0, chargesVat: true };
  const staff = { name: 'Cleaner', role: 'Cleaner', monthlyGross: 400000, startedOn: ts(2026, 1, 1), endedOn: null, phone: '' };
  const account = { type: 'cash', bankName: '', last4: '', openingBalance: 0, purpose: '', earmarks: [] };
  const deadline = { title: 'VAT', dueDate: ts(2027, 1, 7), done: false, amount: null };
  const lease = {
    unitId: 'u', tenantName: 'T', monthlyRent: 100000, dueDay: 5, start: ts(2026, 12, 1), end: null,
  };
  const privateReads = (uid) => [
    getDocs(collection(as(uid), path('staff'))),
    getDocs(collection(as(uid), path('payruns'))),
    getDocs(collection(as(uid), path('audit'))),
  ];

  it('a policy from before the lists existed reads and writes as it always did', async () => {
    await seed();
    for (const uid of ['fin', 'mgr']) {
      for (const r of privateReads(uid)) await assertSucceeds(r);
      await assertSucceeds(pay(uid, 'in_' + uid));
      await assertSucceeds(pay(uid, 'rev_' + uid, reversal));
    }
  });

  it('a building with no policy at all keeps its private pages open too', async () => {
    for (const r of privateReads('fin')) await assertSucceeds(r);
  });

  it('a closed Payroll page hides salaries and pay runs from that role alone', async () => {
    await seed({ financeBlocked: ['page-payroll'] });
    await assertFails(getDocs(collection(as('fin'), path('staff'))));
    await assertFails(getDoc(doc(as('fin'), path('staff', 's0'))));
    await assertFails(getDocs(collection(as('fin'), path('payruns'))));
    await assertSucceeds(getDocs(collection(as('fin'), path('audit'))));
    for (const uid of ['mgr', 'owner']) for (const r of privateReads(uid)) await assertSucceeds(r);
  });

  it('a closed Members & Audit page hides the scroll, and entries are still written', async () => {
    await seed({ financeBlocked: ['page-members'] });
    await assertFails(getDocs(collection(as('fin'), path('audit'))));
    await assertSucceeds(pay('fin', 'p1'));
  });

  it('recording and reversing a payment are separate', async () => {
    await seed({ financeBlocked: ['payments-reverse'], managerBlocked: ['payments-record'] });
    await assertSucceeds(pay('fin', 'p1'));
    await assertFails(pay('fin', 'p2', reversal));
    await assertFails(pay('mgr', 'p3'));
    await assertSucceeds(pay('mgr', 'p4', reversal));
  });

  it('each part of settings and payroll is separate', async () => {
    const writes = {
      'units-edit': (db) => setDoc(doc(db, path('units', '3-02')), unit),
      'accounts-edit': (db) => setDoc(doc(db, path('accounts', 'box')), account),
      'deadlines-edit': (db) => setDoc(doc(db, path('deadlines', 'd1')), deadline),
      'staff-edit': (db) => setDoc(doc(db, path('staff', 's1')), staff),
      'payruns-run': (db) => writeBatch(db)
        .set(doc(db, path('payruns', '202612')), {
          year: 2026, month: 12, lines: [{ name: 'Guard' }], sealedBy: 'fin', sealedAt: serverTimestamp(),
          salariesPaid: { at: null }, taxPaid: { at: null }, pensionPaid: { at: null },
        })
        .set(doc(db, path('audit', 'payrun_202612')), audit('fin', 'payroll')).commit(),
      'bank-check': (db) => writeBatch(db)
        .set(doc(db, path('reconciliations', 'c1')), {
          accountId: 'current', bankSays: 1, ledgerSaid: 1, checkedOn: ts(2026, 12, 5),
          checkedBy: 'fin', checkedAt: serverTimestamp(), note: '',
        })
        .set(doc(db, path('audit', 'check_c1')), audit('fin', 'reconciliation')).commit(),
    };
    for (const [part, write] of Object.entries(writes)) {
      await seed({ financeBlocked: [part] });
      await assertFails(write(as('fin')));
      await seed({ financeBlocked: Object.keys(writes).filter((p) => p !== part) });
      await assertSucceeds(write(as('fin')));
    }
  });

  it('issuing and voiding an invoice are separate', async () => {
    const voidIt = (uid) => {
      const db = as(uid);
      return writeBatch(db)
        .update(doc(db, path('invoices', 'L1_202612')), { voided: true })
        .set(doc(db, path('audit', 'void_L1_202612')), audit(uid, 'invoice')).commit();
    };
    const issue = (uid) => {
      const db = as(uid);
      return writeBatch(db)
        .set(doc(db, path('invoices', 'L2_202612')), {
          number: 'INV-2', leaseId: 'L2', unitId: 'u', unitLabel: '3-03', tenantName: 'T', year: 2026, month: 12,
          rent: 100000, vat: 0, dueDate: ts(2026, 12, 5), issuedAt: ts(2026, 12, 1), voided: false, kind: 'rent',
          issueAuditId: 'issue1',
        })
        .set(doc(db, path('audit', 'issue1')), audit(uid, 'invoice')).commit();
    };
    await seed({ financeBlocked: ['invoices-void'], managerBlocked: ['invoices-issue'] });
    await assertFails(voidIt('fin'));
    await assertFails(issue('mgr'));
    await assertSucceeds(issue('fin'));
    await assertSucceeds(voidIt('mgr'));
  });

  it('an importer may add a rental but not change one', async () => {
    await seed({ financeBlocked: ['leases-edit'] });
    await assertSucceeds(setDoc(doc(as('fin'), path('leases', 'L9')), lease));
    await assertFails(updateDoc(doc(as('fin'), path('leases', 'L9')), { tenantName: 'Other' }));
    await seed({ financeBlocked: ['leases-edit', 'leases-import'] });
    await assertFails(setDoc(doc(as('fin'), path('leases', 'L10')), lease));
  });

  it('two hats need one hat that has both the capability and the part', async () => {
    await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), path('members', 'both')), {
      uid: 'both', name: 'both', email: 'b@x.et', roles: ['manager', 'finance'], note: '',
    }));
    await seed({ financeBlocked: ['payments-reverse'], managerCapabilities: ['leases'] });
    await assertFails(pay('both', 'p1', reversal));
    await seed({ financeBlocked: ['payments-reverse', 'page-payroll'] });
    await assertSucceeds(pay('both', 'p2', reversal));
    await assertSucceeds(getDocs(collection(as('both'), path('staff'))));
  });

  it('an owner cannot be blocked', async () => {
    await seed({ financeBlocked: ['page-payroll', 'payments-record'], managerBlocked: ['page-payroll', 'payments-record'] });
    for (const r of privateReads('owner')) await assertSucceeds(r);
    await assertSucceeds(pay('owner', 'p1'));
  });

  it('the blocked lists are closed lists, owner-only, and never silently dropped', async () => {
    const ref = (uid) => doc(as(uid), path('policy', 'approvals'));
    await assertSucceeds(setDoc(ref('owner'), policyDoc()));
    await assertFails(setDoc(ref('owner'), policyDoc({ financeBlocked: ['made-up'] })));
    await assertFails(setDoc(ref('owner'), policyDoc({ managerBlocked: 'page-tax' })));
    await assertFails(setDoc(ref('fin'), policyDoc({ financeBlocked: [], managerBlocked: [] })));
    await assertSucceeds(setDoc(ref('owner'), policyDoc({ financeBlocked: ['page-tax'], managerBlocked: [] })));
    // An older release saving over it, without the lists.
    await assertFails(setDoc(ref('owner'), policyDoc()));
    await assertSucceeds(setDoc(ref('owner'), policyDoc({ financeBlocked: [], managerBlocked: [] })));
  });
});
