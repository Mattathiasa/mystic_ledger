import 'firestore_codec.dart';
import 'money.dart';

/// propertyTax: paid to the government once a year, so paying one year's puts
/// the next year's in its place.
enum DeadlineKind { other, propertyTax }

/// A filing or payment date the accountant gives the building (VAT return,
/// rental income tax, land lease, insurance…). Entered by people, never
/// guessed by the app.
class Deadline {
  const Deadline({
    required this.id,
    required this.title,
    required this.dueDate,
    this.amount,
    this.note = '',
    this.done = false,
    this.doneAt,
    required this.createdByName,
    this.kind = DeadlineKind.other,
    this.receiptNo = '',
  });

  final String id;
  final String title;
  final DateTime dueDate;
  final Santim? amount;
  final String note;
  final bool done;
  final DateTime? doneAt;
  final String createdByName;
  final DeadlineKind kind;

  /// The government's receipt, once a property tax is paid.
  final String receiptNo;

  bool get isPropertyTax => kind == DeadlineKind.propertyTax;

  int daysLeft(DateTime today) => dateOnly(dueDate).difference(dateOnly(today)).inDays;

  Deadline copyWith({String? title, DateTime? dueDate, Santim? amount, bool clearAmount = false, String? note, bool? done, DateTime? doneAt, String? receiptNo}) =>
      Deadline(
        id: id,
        title: title ?? this.title,
        dueDate: dueDate ?? this.dueDate,
        amount: clearAmount ? null : (amount ?? this.amount),
        note: note ?? this.note,
        done: done ?? this.done,
        doneAt: doneAt ?? this.doneAt,
        createdByName: createdByName,
        kind: kind,
        receiptNo: receiptNo ?? this.receiptNo,
      );

  Map<String, Object?> toMap() => {
        'title': title,
        'dueDate': dueDate,
        'amount': amount,
        'note': note,
        'done': done,
        'doneAt': doneAt,
        'createdByName': createdByName,
        'kind': kind.name,
        'receiptNo': receiptNo,
      };

  factory Deadline.fromMap(String id, Map<String, Object?> m) => Deadline(
        id: id,
        title: readString(m['title']),
        dueDate: readDate(m['dueDate']),
        amount: m['amount'] == null ? null : readInt(m['amount']),
        note: readString(m['note']),
        done: m['done'] == true,
        doneAt: readDateOrNull(m['doneAt']),
        createdByName: readString(m['createdByName']),
        kind: readEnum(DeadlineKind.values, m['kind'], DeadlineKind.other),
        receiptNo: readString(m['receiptNo']),
      );
}
