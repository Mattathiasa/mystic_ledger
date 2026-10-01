/// Runs the first-launch inbox scan without letting it hold onboarding hostage.
///
/// A phone with years of messages can make the inbox query slow, and some
/// devices throw on it outright. Onboarding must always finish, so this
/// resolves to [SmsCaptureService.backfillInbox]'s own convention: the number
/// of drafts queued, or -1 when the scan failed or did not finish in time.
///
/// On timeout the scan keeps running in the background — drafts it finds still
/// land in the queue and the Journal banner picks them up, because the service
/// notifies its listeners as it goes. Only the *wait* is bounded.
Future<int> boundedFirstScan(
  Future<int> Function() scan, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  try {
    return await scan().timeout(timeout);
  } catch (_) {
    return -1;
  }
}
