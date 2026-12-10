import { strict as assert } from 'node:assert';
import { test } from 'node:test';
import { birr, compose, NotifyError } from '../lib/compose.js';

test('santim read as birr, grouped, two places', () => {
  assert.equal(birr(0), '0.00 Br');
  assert.equal(birr(1234567), '12,345.67 Br');
  assert.equal(birr(5), '0.05 Br');
  assert.equal(birr(-250000), '-2,500.00 Br');
  assert.equal(birr(undefined), '—');
});

const expense = {
  id: 'e1',
  title: 'Lift repair',
  amount: 4500000,
  status: 'pending',
  createdBy: 'netsanet',
  createdByName: 'Netsanet',
};

test('an expense waiting for a second owner', () => {
  const m = compose({ kind: 'expenseApproval', doc: expense, buildingName: 'TAMSS', actorUid: 'netsanet' });
  assert.equal(m.title, 'TAMSS: an expense needs a second owner');
  assert.equal(m.body, 'Lift repair — 45,000.00 Br, raised by Netsanet.');
  assert.equal(m.data.screen, 'expenses');
  assert.equal(m.data.id, 'e1');
});

test('a building with no name still says something', () => {
  const m = compose({ kind: 'expenseApproval', doc: expense, buildingName: '   ', actorUid: 'x' });
  assert.equal(m.title, 'Your building: an expense needs a second owner');
});

test('a transfer waiting for a second owner', () => {
  const m = compose({
    kind: 'transferApproval',
    doc: { id: 't1', reason: 'Top up the rent account', amount: 100000, status: 'pending', recordedByName: 'Netsanet' },
    buildingName: 'TAMSS',
    actorUid: 'netsanet',
  });
  assert.equal(m.title, 'TAMSS: a transfer needs a second owner');
  assert.equal(m.body, 'Top up the rent account — 1,000.00 Br, recorded by Netsanet.');
  assert.equal(m.data.screen, 'accounts');
});

test('nothing is sent about an entry that is not waiting', () => {
  for (const status of ['approved', 'rejected']) {
    assert.throws(
      () => compose({ kind: 'expenseApproval', doc: { ...expense, status }, buildingName: 'TAMSS', actorUid: 'x' }),
      (e) => e instanceof NotifyError && e.status === 409,
    );
  }
});

test('the raiser hears the verdict, named', () => {
  const approved = compose({
    kind: 'expenseDecision',
    doc: { ...expense, status: 'approved', decidedByName: 'Tizita' },
    buildingName: 'TAMSS',
    actorUid: 'tizita',
  });
  assert.equal(approved.title, 'TAMSS: your expense was approved');
  assert.equal(approved.body, 'Lift repair — 45,000.00 Br, approved by Tizita.');

  const refused = compose({
    kind: 'expenseDecision',
    doc: { ...expense, status: 'rejected', decidedByName: 'Tizita' },
    buildingName: 'TAMSS',
    actorUid: 'tizita',
  });
  assert.equal(refused.title, 'TAMSS: your expense was refused');
  assert.match(refused.body, /refused by Tizita\.$/);
});

test('a verdict that has not been reached is not news', () => {
  assert.throws(
    () => compose({ kind: 'expenseDecision', doc: expense, buildingName: 'TAMSS', actorUid: 'tizita' }),
    (e) => e instanceof NotifyError && e.status === 409,
  );
});

test('nobody is told what they just did themselves', () => {
  assert.throws(
    () => compose({
      kind: 'expenseDecision',
      doc: { ...expense, status: 'approved', decidedByName: 'Netsanet' },
      buildingName: 'TAMSS',
      actorUid: 'netsanet',
    }),
    (e) => e instanceof NotifyError && e.status === 409,
  );
});

test('an unknown kind is refused, not guessed at', () => {
  assert.throws(
    () => compose({ kind: 'sendEveryoneEverything', doc: expense, buildingName: 'TAMSS', actorUid: 'x' }),
    (e) => e instanceof NotifyError && e.status === 400,
  );
});
