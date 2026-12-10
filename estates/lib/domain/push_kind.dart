/// The three things somebody else can do that need you.
///
/// Pure, and in `domain/` rather than beside the service, so the state can
/// name a kind without the whole widget tree pulling in `firebase_messaging`.
/// The names are the contract with `server/lib/compose.js`: the app sends a
/// kind and a document id and never the words, so that no member can push
/// text of their own choosing to the owners' phones.
enum PushKind {
  expenseApproval,
  transferApproval,
  expenseDecision,
}

/// Who gets asked to tell the others. [EstatesState] calls it after a write
/// has succeeded and ignores what happens next — see `services/push.dart` for
/// why a push that does not arrive is not an error.
typedef Nudge = Future<void> Function(PushKind kind, String docId);
