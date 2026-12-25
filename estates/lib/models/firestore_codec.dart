import 'package:cloud_firestore/cloud_firestore.dart';

/// Small helpers so models read the same whether data came from Firestore
/// (Timestamp) or from the in-memory demo repository (DateTime).
DateTime readDate(Object? v) {
  if (v is Timestamp) return v.toDate();
  if (v is DateTime) return v;
  if (v is String) return DateTime.parse(v);
  throw FormatException('Not a date: $v');
}

DateTime? readDateOrNull(Object? v) => v == null ? null : readDate(v);

int readInt(Object? v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.round();
  return fallback;
}

String readString(Object? v, [String fallback = '']) => v is String ? v : fallback;

T readEnum<T extends Enum>(List<T> values, Object? v, T fallback) {
  for (final e in values) {
    if (e.name == v) return e;
  }
  return fallback;
}

Set<String> readStringSet(Object? v, Set<String> fallback) =>
    v is List ? v.whereType<String>().toSet() : fallback;

/// Date-only comparison helper: strips the time so "due Dec 5" is not overdue
/// until Dec 6 regardless of the hour.
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

int daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// Whole days from [a] to [b], ignoring the time of day. Counted in UTC so a
/// clock change between the two cannot lose one.
int daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
