import 'package:flutter_test/flutter_test.dart';
import 'package:heartbeat/config.dart';
import 'package:heartbeat/ui/home_screen.dart';

void main() {
  test('repeatLabel formats the weekday bitmask', () {
    expect(repeatLabel(0), 'Once');
    expect(repeatLabel(0x7F), 'Every day');
    expect(repeatLabel((1 << 0) | (1 << 2) | (1 << 4)), 'Mon Wed Fri');
  });

  test('Objective list round-trips and skips unknown keys', () {
    final list = [Objective.morningGoals, Objective.eveningReflect];
    final csv = Objective.encodeList(list);
    expect(csv, 'morning_goals,evening_reflect');
    expect(Objective.parseList(csv), list);
    expect(Objective.parseList('morning_goals,bogus,evening_reflect'), list);
    expect(Objective.parseList(''), isEmpty);
  });
}
