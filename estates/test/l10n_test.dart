import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/l10n/am.dart';
import 'package:mystic_ledger_estates/l10n/l10n.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('English by default; Amharic when chosen; unknown strings stay English', () async {
    final l = L10n.instance;
    await l.setAmharic(false);
    expect(tr('Overview'), 'Overview');
    await l.setAmharic(true);
    expect(tr('Overview'), 'አጠቃላይ እይታ');
    expect(tr('Selam Trading PLC'), 'Selam Trading PLC');
    await l.setAmharic(false);
  });

  test('the choice is remembered', () async {
    await L10n.instance.setAmharic(true);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('estates.language'), 'am');
    await L10n.instance.setAmharic(false);
  });

  test('every page and role has an Amharic name, and no translation is empty', () {
    for (final key in [
      'Overview', 'Floors & Units', 'Rent & Invoices', 'Expenses', 'Tax Center', 'Reports',
      'Members & Audit', 'Admin', 'Owner', 'Building Manager', 'Finance', 'PAID', 'DUE', 'OVERDUE',
    ]) {
      expect(amharic[key], isNotNull, reason: key);
    }
    expect(amharic.values.where((v) => v.trim().isEmpty), isEmpty);
  });
}
