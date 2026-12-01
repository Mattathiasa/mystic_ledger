import 'firestore_codec.dart';
import 'money.dart';

/// Where the building keeps its money. A cash box is an account too — the
/// ledger treats it the same way, so petty cash is as visible as the bank.
enum AccountType { current, savings, cash }

extension AccountTypeLabel on AccountType {
  String get label => switch (this) {
        AccountType.current => 'Current',
        AccountType.savings => 'Savings',
        AccountType.cash => 'Cash box',
      };

  /// "CURRENT ACCOUNT", "CASH BOX" — the heading the design puts on the card.
  String get cardLabel => switch (this) {
        AccountType.current => 'Current account',
        AccountType.savings => 'Savings account',
        AccountType.cash => 'Cash box',
      };

  /// A cash box has no bank and no account number.
  bool get isBank => this != AccountType.cash;
}

/// Money an owner has set aside inside an account: "Q2 profit tax advance",
/// "Elevator & facade reserve", "Tenant deposits held".
///
/// An earmark is a note to the owners, not a lock. Nothing stops a transfer
/// that spends reserved money — the card shows what is left unreserved so
/// that spending it is at least visible.
class Earmark {
  final String label;
  final Santim amount;

  const Earmark({required this.label, required this.amount});

  Map<String, Object?> toMap() => {'label': label, 'amount': amount};

  factory Earmark.fromMap(Map<String, Object?> m) =>
      Earmark(label: readString(m['label']), amount: readInt(m['amount']));
}

class Account {
  final String id;
  final AccountType type;

  /// Bank and branch, as the owners write it. Empty for a cash box.
  final String bankName;

  /// The LAST FOUR DIGITS ONLY of the account number.
  ///
  /// Deliberately never the full number: four digits are enough to tell two
  /// accounts apart, and a shared ledger that several people can read is no
  /// place to keep one. Validated here, in `EstatesState.saveAccount` and in
  /// `firestore.rules`.
  final String last4;

  /// What the account held on the building's go-live date. Every balance is
  /// this plus the movements recorded after that day.
  final Santim openingBalance;

  /// "Rent comes in here · bills go out from here" — what this account is for,
  /// in the owners' own words.
  final String purpose;

  final List<Earmark> earmarks;

  const Account({
    required this.id,
    required this.type,
    this.bankName = '',
    this.last4 = '',
    this.openingBalance = 0,
    this.purpose = '',
    this.earmarks = const [],
  });

  /// "<bank> · ••••1234", or just the bank when there is no number.
  String get subtitle {
    final parts = [
      if (bankName.trim().isNotEmpty) bankName.trim(),
      if (last4.isNotEmpty) '••••$last4',
    ];
    return parts.join(' · ');
  }

  Santim get earmarked => earmarks.fold<int>(0, (sum, e) => sum + e.amount);

  static final RegExp _fourDigits = RegExp(r'^[0-9]{4}$');

  /// Why this account can't be saved, or null when it is sound.
  String? get problem {
    if (last4.isNotEmpty && !_fourDigits.hasMatch(last4)) {
      return 'Enter the last 4 digits of the account number, nothing more.';
    }
    if (type.isBank && bankName.trim().isEmpty) {
      return 'Which bank is this account with?';
    }
    for (final e in earmarks) {
      if (e.label.trim().isEmpty) return 'Every set-aside amount needs a name.';
      if (e.amount < 0) return 'A set-aside amount cannot be negative.';
    }
    return null;
  }

  Account copyWith({
    AccountType? type,
    String? bankName,
    String? last4,
    Santim? openingBalance,
    String? purpose,
    List<Earmark>? earmarks,
  }) =>
      Account(
        id: id,
        type: type ?? this.type,
        bankName: bankName ?? this.bankName,
        last4: last4 ?? this.last4,
        openingBalance: openingBalance ?? this.openingBalance,
        purpose: purpose ?? this.purpose,
        earmarks: earmarks ?? this.earmarks,
      );

  Map<String, Object?> toMap() => {
        'type': type.name,
        'bankName': bankName,
        'last4': last4,
        'openingBalance': openingBalance,
        'purpose': purpose,
        'earmarks': earmarks.map((e) => e.toMap()).toList(),
      };

  factory Account.fromMap(String id, Map<String, Object?> m) => Account(
        id: id,
        type: readEnum(AccountType.values, m['type'], AccountType.current),
        bankName: readString(m['bankName']),
        last4: readString(m['last4']),
        openingBalance: readInt(m['openingBalance']),
        purpose: readString(m['purpose']),
        earmarks: ((m['earmarks'] as List?) ?? const [])
            .map((e) => Earmark.fromMap(Map<String, Object?>.from(e as Map)))
            .toList(),
      );
}
