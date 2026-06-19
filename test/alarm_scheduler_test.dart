import 'package:flutter_test/flutter_test.dart';
import 'package:heartbeat/alarms/alarm_scheduler.dart';
import 'package:heartbeat/data/database.dart';

Alarm _alarm({required int weekdays, int hour = 7, int minute = 0}) => Alarm(
      id: 1,
      label: '',
      hour: hour,
      minute: minute,
      weekdays: weekdays,
      enabled: true,
      objectives: '',
      createdAt: DateTime(2020),
    );

void main() {
  test('one-shot picks the next future hh:mm', () {
    final a = _alarm(weekdays: 0);
    // before 07:00 today -> today 07:00
    expect(
      AlarmScheduler.nextOccurrence(a, after: DateTime(2026, 6, 19, 6, 0)),
      DateTime(2026, 6, 19, 7, 0),
    );
    // after 07:00 today -> tomorrow 07:00
    expect(
      AlarmScheduler.nextOccurrence(a, after: DateTime(2026, 6, 19, 8, 0)),
      DateTime(2026, 6, 20, 7, 0),
    );
  });

  test('weekday mask picks the right next day', () {
    // 2026-06-19 is a Friday; Mon-only (bit0) -> next Monday 2026-06-22.
    final monOnly = _alarm(weekdays: 1);
    expect(
      AlarmScheduler.nextOccurrence(monOnly, after: DateTime(2026, 6, 19, 8, 0)),
      DateTime(2026, 6, 22, 7, 0),
    );
    // Friday (bit4) is today; before 07:00 -> today.
    final friOnly = _alarm(weekdays: 1 << 4);
    expect(
      AlarmScheduler.nextOccurrence(friOnly, after: DateTime(2026, 6, 19, 6, 0)),
      DateTime(2026, 6, 19, 7, 0),
    );
  });
}
