import 'package:flutter_application_1/core/utils/formatters.dart';
import 'package:flutter_application_1/widgets/readable.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formatDuration', () {
    expect(formatDuration(45), '45 min');
    expect(formatDuration(60), '1 hour');
    expect(formatDuration(120), '2 hours');
    expect(formatDuration(150), '2 hr 30 min');
  });

  group('Malaysia time (UTC+8)', () {
    test('toMyt adds eight hours', () {
      expect(
        toMyt(DateTime.utc(2026, 11, 19, 2)),
        DateTime.utc(2026, 11, 19, 10),
      );
    });

    test('toMyt rolls over to the next day after 4 PM UTC', () {
      expect(
        toMyt(DateTime.utc(2026, 11, 19, 16, 30)),
        DateTime.utc(2026, 11, 20, 0, 30),
      );
    });

    test('todayMyt is midnight of the Malaysia date', () {
      expect(
        todayMyt(DateTime.utc(2026, 11, 19, 15, 59)),
        DateTime.utc(2026, 11, 19),
      );
      expect(
        todayMyt(DateTime.utc(2026, 11, 19, 16)),
        DateTime.utc(2026, 11, 20),
      );
    });

    test('mytDayOf gives the Malaysia calendar day of a UTC instant', () {
      expect(
        mytDayOf(DateTime.utc(2026, 11, 19, 20)),
        DateTime.utc(2026, 11, 20),
      );
    });

    test('isSameMytDay compares the Malysia date, not the UTC date', () {
      final lateUtc = DateTime.utc(2026, 11, 19, 17);
      expect(isSameMytDay(lateUtc, DateTime.utc(2026, 11, 20)), isTrue);
      expect(isSameMytDay(lateUtc, DateTime.utc(2026, 11, 19)), isFalse);
    });

    test('todayMyt rolls over at the year end', () {
      expect(
        todayMyt(DateTime.utc(2026, 12, 31, 16)),
        DateTime.utc(2027, 1, 1),
      );
    });
  });

  group('clock text', () {
    test('midnight is 12:00 AM and noon is 12:00 PM', () {
      expect(formatClock(0, 0), '12:00 AM');
      expect(formatClock(12, 0), '12:00 PM');
    });

    test('openng and closing time of the salon (SRS CS)', () {
      expect(formatClock(8, 0), '8:00 AM');
      expect(formatClock(21, 0), '9:00 PM');
    });

    test('last minute of each half of the day', () {
      expect(formatClock(11, 59), '11:59 AM');
      expect(formatClock(23, 59), '11:59 PM');
    });

    test('formatTime shows Malaysia time for a UTC instant', () {
      expect(formatTime(DateTime.utc(2026, 11, 19, 2)), '10:00 AM');
      expect(formatTime(DateTime.utc(2026, 11, 19, 13, 30)), '9:30 PM');
    });

    test('formatTimeRange joins start and end with an en dash', () {
      final start = DateTime.utc(2026, 11, 19, 5);
      expect(
        formatTimeRange(start, start.add(const Duration(minutes: 150))),
        '1:00 PM – 3:30 PM',
      );
    });
  });

  group('date and money text', () {
    test('formatDate shows weekday, day, month and year', () {
      expect(formatDate(DateTime.utc(2026, 11, 19)), 'Thu, 19 Nov 2026');
      expect(formatDate(DateTime.utc(2026, 11, 22)), 'Sun, 22 Nov 2026');
      expect(formatDate(DateTime.utc(2026, 12, 25)), 'Fri, 25 Dec 2026');
      expect(formatDate(DateTime.utc(2027, 1, 1)), 'Fri, 1 Jan 2027');
    });

    test('formatRm always shows two decimals', () {
      expect(formatRm(0), 'RM 0.00');
      expect(formatRm(7.5), 'RM 7.50');
      expect(formatRm(60), 'RM 60.00');
      expect(formatRm(120), 'RM 120.00');
      expect(formatRm(9999.99), 'RM 9999.99');
    });
  });

  group('readable column (iPad layout)', () {
    test('a phone keeps the 16 dp gutter', () {
      final insets = readableInsets(390);
      expect(insets.left, 16);
      expect(insets.right, 16);
    });

    test('a wide screen centres a 720 dp column', () {
      final insets = readableInsets(1024);
      expect(insets.left, (1024 - readableWidth) / 2);
      expect(insets.right, insets.left);
    });

    test('exactly 720 dp wide still keeps the gutter', () {
      expect(readableInsets(readableWidth).left, 16);
    });

    test('vertical padding is always 16 dp', () {
      expect(readableInsets(390).top, 16);
      expect(readableInsets(1024).bottom, 16);
    });
  });
}
