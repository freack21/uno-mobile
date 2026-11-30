import 'package:flutter_test/flutter_test.dart';
import 'package:uno_mobile/ui/daily.dart';

void main() {
  test('the day turns at midnight Indonesian time, like the server', () {
    expect(dailyToday(DateTime.utc(2026, 11, 28, 16, 59)), '2026-11-28');
    expect(dailyToday(DateTime.utc(2026, 11, 28, 17, 0)), '2026-11-29');
  });
}
