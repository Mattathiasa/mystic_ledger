import '../models/building.dart';
import '../models/member.dart';
import '../models/money.dart';

/// The most shareholders the ledger will hold.
///
/// `firestore.rules` has to add the shares up to check they make exactly
/// 100%, and rules have no loop — the sum is written out term by term. Ten is
/// what that unrolled sum covers, and far more than this building needs.
const int maxShareholders = 10;

/// Every share together, in basis points. 10000 is 100%.
BasisPoints sharesTotalBps(List<Share> shares) =>
    shares.fold<int>(0, (sum, s) => sum + s.bps);

/// Why these shares can't be saved, or null when they are sound.
///
/// Empty is allowed: a building with no shares set simply shows no Five
/// Shares card yet. But as soon as one share exists they must make 100%,
/// because every figure derived from them would otherwise be wrong.
String? sharesProblem(List<Share> shares, {List<Member> members = const []}) {
  if (shares.isEmpty) return null;
  if (shares.length > maxShareholders) {
    return 'The ledger holds at most $maxShareholders shareholders.';
  }
  final seen = <String>{};
  for (final s in shares) {
    if (s.uid.trim().isEmpty) return 'Every share needs a shareholder.';
    if (!seen.add(s.uid)) return 'One person cannot hold two shares — add their parts together.';
    if (s.bps <= 0) return 'A share must be more than 0%.';
    if (s.bps > 10000) return 'A share cannot be more than 100%.';
    if (members.isNotEmpty) {
      final m = members.where((m) => m.uid == s.uid).firstOrNull;
      if (m == null) return 'A share points at somebody who is not a member of this building.';
      // Rules cannot check this — it would need one document read per
      // shareholder, past the limit rules allow — so it is checked here.
      if (!m.roles.contains(MemberRole.owner)) return '${m.name} must be an owner to hold a share.';
    }
  }
  final total = sharesTotalBps(shares);
  if (total != 10000) {
    return 'The shares add up to ${formatBps(total)}, not 100%.';
  }
  return null;
}

/// "20%", "33.33%" — basis points as people write a percentage.
String formatBps(BasisPoints bps) {
  final whole = bps ~/ 100, rest = bps % 100;
  if (rest == 0) return '$whole%';
  final two = rest.toString().padLeft(2, '0');
  return '$whole.${two.endsWith('0') ? two[0] : two}%';
}

/// One shareholder's slice of an amount.
class ShareOf {
  const ShareOf({required this.uid, required this.bps, required this.amount});

  final String uid;
  final BasisPoints bps;
  final Santim amount;
}

/// Splits [net] between [shares] so the parts add up to [net] exactly.
///
/// Rounding would otherwise lose or invent a santim: 100 birr over three
/// equal shares is 33.33 three times, which is a santim short. The last
/// shareholder takes the remainder, the same way `estimateRentalTax`
/// allocates co-owner shares, so the card always reconciles with the total.
///
/// Returns an empty list when the shares are unusable, so no screen shows a
/// figure built on a broken split.
List<ShareOf> splitNet(Santim net, List<Share> shares) {
  if (sharesProblem(shares) != null) return const [];
  final out = <ShareOf>[];
  var allocated = 0;
  for (var i = 0; i < shares.length; i++) {
    final s = shares[i];
    final amount = i == shares.length - 1 ? net - allocated : Money.percentOf(net, s.bps);
    allocated += amount;
    out.add(ShareOf(uid: s.uid, bps: s.bps, amount: amount));
  }
  return out;
}
