// What a notification says.
//
// Deliberately pure and deliberately server-side. The app asks for a *kind*
// and a document id, never for text: if the caller supplied the words, any
// member could push anything they liked to the owners' phones. So the server
// reads the document itself and writes the sentence from what is in it.
//
// Money is int santim everywhere in this ledger, as it is in the app.

export class NotifyError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

/// `1234567` → `12,345.67 Br`. Same shape as `Money.format` in the app,
/// without importing Dart.
export function birr(santim) {
  const n = Number(santim);
  if (!Number.isFinite(n)) return '—';
  const negative = n < 0;
  const whole = Math.floor(Math.abs(n) / 100);
  const cents = String(Math.abs(n) % 100).padStart(2, '0');
  const grouped = whole.toLocaleString('en-US');
  return `${negative ? '-' : ''}${grouped}.${cents} Br`;
}

/// The three things worth waking a phone for. Each names the collection the
/// server must read and who ends up hearing about it.
export const kinds = {
  expenseApproval: { collection: 'expenses', audience: 'otherOwners' },
  transferApproval: { collection: 'transfers', audience: 'otherOwners' },
  expenseDecision: { collection: 'expenses', audience: 'raiser' },
};

/// Builds the title and body from the document, or throws if this document is
/// not in a state anybody should be told about. The checks matter as much as
/// the words: without them, a member could re-notify a year-old expense.
export function compose({ kind, doc, buildingName, actorUid }) {
  const spec = kinds[kind];
  if (!spec) throw new NotifyError(400, `Unknown kind: ${kind}`);
  const where = buildingName && buildingName.trim().length > 0 ? buildingName.trim() : 'Your building';

  if (kind === 'expenseApproval' || kind === 'transferApproval') {
    if (doc.status !== 'pending') {
      throw new NotifyError(409, 'That is not waiting for a decision.');
    }
    const amount = birr(doc.amount);
    if (kind === 'expenseApproval') {
      const title = `${where}: an expense needs a second owner`;
      const what = (doc.title ?? '').trim() || 'An expense';
      const who = (doc.createdByName ?? '').trim();
      const body = who
        ? `${what} — ${amount}, raised by ${who}.`
        : `${what} — ${amount}.`;
      return { title, body, data: { kind, id: doc.id, screen: 'expenses' } };
    }
    const title = `${where}: a transfer needs a second owner`;
    const why = (doc.reason ?? '').trim() || 'A transfer between accounts';
    const who = (doc.recordedByName ?? '').trim();
    const body = who
      ? `${why} — ${amount}, recorded by ${who}.`
      : `${why} — ${amount}.`;
    return { title, body, data: { kind, id: doc.id, screen: 'accounts' } };
  }

  // expenseDecision — the raiser hears the answer, and only once it exists.
  if (doc.status !== 'approved' && doc.status !== 'rejected') {
    throw new NotifyError(409, 'That has not been decided yet.');
  }
  if (!doc.createdBy || doc.createdBy === actorUid) {
    // Nobody needs telling what they just did themselves.
    throw new NotifyError(409, 'Nobody to tell.');
  }
  const verdict = doc.status === 'approved' ? 'approved' : 'refused';
  const what = (doc.title ?? '').trim() || 'Your expense';
  const by = (doc.decidedByName ?? '').trim();
  return {
    title: `${where}: your expense was ${verdict}`,
    body: by
      ? `${what} — ${birr(doc.amount)}, ${verdict} by ${by}.`
      : `${what} — ${birr(doc.amount)}, ${verdict}.`,
    data: { kind, id: doc.id, screen: 'expenses' },
  };
}
