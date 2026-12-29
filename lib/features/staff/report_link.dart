import 'package:pharmacy_core/pharmacy_core.dart';

/// What a report is about: one `day`, the last `days` up to today, or a `month` of the calendar. The
/// day and the month are given by their first moment. Two of the three are null.
typedef ReportTime = ({DateTime? day, int? days, DateTime? month});

/// The reports, opened on a day or on the last [days].
String reportPath({DateTime? day, int? days}) => Uri(
  path: Paths.shopReports,
  queryParameters: day == null && days == null
      ? null
      : {
          if (day != null) 'day': day.toIso8601String().substring(0, 10),
          if (days != null) 'days': '$days',
        },
).toString();

/// What [reportPath] asked for. Null when it was nothing special, or nothing that makes sense.
ReportTime? reportTimeIn(Uri uri) {
  final day = DateTime.tryParse(uri.queryParameters['day'] ?? '');
  final days = int.tryParse(uri.queryParameters['days'] ?? '');
  if (day != null) return (day: DateTime(day.year, day.month, day.day), days: null, month: null);
  return days == null ? null : (day: null, days: days, month: null);
}
