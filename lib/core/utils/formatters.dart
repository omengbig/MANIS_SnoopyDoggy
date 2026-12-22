/// Data is stored in UTC; the salon runs on Malaysia time (UTC+8, no DST).
const _myt = Duration(hours: 8);

/// A UTC instant as Malaysia wall-clock time (returned as a UTC DateTime so
/// its fields read as MYT without depending on the device time zone).
DateTime toMyt(DateTime utc) => utc.toUtc().add(_myt);

/// Today's date in Malaysia, at midnight.
DateTime todayMyt([DateTime? now]) {
  final t = toMyt(now ?? DateTime.now());
  return DateTime.utc(t.year, t.month, t.day);
}

/// The MYT calendar day (UTC midnight) a UTC instant falls on.
DateTime mytDayOf(DateTime utc) => todayMyt(utc);

bool isSameMytDay(DateTime utc, DateTime mytDay) {
  final t = toMyt(utc);
  return t.year == mytDay.year &&
      t.month == mytDay.month &&
      t.day == mytDay.day;
}

/// "8:00 AM" for a MYT wall-clock time.
String formatClock(int hour, int minute) {
  final h = hour % 12 == 0 ? 12 : hour % 12;
  return '$h:${minute.toString().padLeft(2, '0')} ${hour < 12 ? 'AM' : 'PM'}';
}

String formatTime(DateTime utc) {
  final t = toMyt(utc);
  return formatClock(t.hour, t.minute);
}

String formatTimeRange(DateTime startUtc, DateTime endUtc) =>
    '${formatTime(startUtc)} – ${formatTime(endUtc)}';

/// "2 hours", "2 hr 30 min" or "45 min".
String formatDuration(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return '$m min';
  if (m == 0) return '$h ${h == 1 ? 'hour' : 'hours'}';
  return '$h hr $m min';
}

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "Thu, 19 Nov 2026" for a MYT date.
String formatDate(DateTime mytDay) =>
    '${_days[mytDay.weekday - 1]}, ${mytDay.day} ${_months[mytDay.month - 1]} ${mytDay.year}';

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// "November 2026".
String formatMonth(DateTime month) =>
    '${_monthNames[month.month - 1]} ${month.year}';

/// The first day of [utc]'s MYT month (UTC midnight), as a report key.
DateTime mytMonthOf(DateTime utc) {
  final d = toMyt(utc);
  return DateTime.utc(d.year, d.month);
}

const _fullDays = [
  'MONDAY',
  'TUESDAY',
  'WEDNESDAY',
  'THURSDAY',
  'FRIDAY',
  'SATURDAY',
  'SUNDAY',
];

const _dayInitials = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

/// Single-letter weekday initial ("M", "T", "W", ...) for the 5-day strip.
String weekdayInitial(DateTime mytDay) => _dayInitials[mytDay.weekday - 1];

/// Monday (UTC midnight) of the ISO week containing [mytDay].
DateTime mondayOfWeek(DateTime mytDay) =>
    DateTime.utc(mytDay.year, mytDay.month, mytDay.day - (mytDay.weekday - 1));

/// "16–22 November 2026" (or "28 Nov – 4 Dec 2026" across months).
String formatWeekRange(DateTime mondayMyt) {
  final sunday = mondayMyt.add(const Duration(days: 6));
  if (mondayMyt.month == sunday.month && mondayMyt.year == sunday.year) {
    return '${mondayMyt.day}–${sunday.day} '
        '${_monthNames[mondayMyt.month - 1]} ${mondayMyt.year}';
  }
  return '${mondayMyt.day} ${_months[mondayMyt.month - 1]} – '
      '${sunday.day} ${_months[sunday.month - 1]} ${sunday.year}';
}

/// "SATURDAY / 21 NOVEMBER 2026" for Appointment Detail eyebrow headers.
String formatEyebrowDate(DateTime mytDay) =>
    '${_fullDays[mytDay.weekday - 1]} / ${mytDay.day} '
    '${_monthNames[mytDay.month - 1].toUpperCase()} ${mytDay.year}';

String formatRm(num amount) => 'RM ${amount.toStringAsFixed(2)}';
