import 'package:cloud_firestore/cloud_firestore.dart';

/// The daily deadline shared by students (opt-out) and the admin (menu changes).
/// Changes to a day's meals stop at [hour]:00 on the PREVIOUS day, in the time zone
/// given by [offsetMinutes] from UTC (330 = India). Configure in Firestore doc config/public.
class Cutoff {
  final int hour, offsetMinutes;
  const Cutoff([this.hour = 21, this.offsetMinutes = 330]);

  static Future<Cutoff> load() async {
    try {
      final m =
          (await FirebaseFirestore.instance.doc('config/public').get()).data();
      return Cutoff(((m?['cutoffHour'] ?? 21) as num).toInt(),
          ((m?['utcOffsetMinutes'] ?? 330) as num).toInt());
    } catch (_) {
      return const Cutoff();
    }
  }

  /// Moment (UTC) after which nothing can change for [mealDay]'s meals.
  DateTime closesAt(DateTime mealDay) =>
      DateTime.utc(mealDay.year, mealDay.month, mealDay.day - 1, hour)
          .subtract(Duration(minutes: offsetMinutes));

  bool isOpen(DateTime mealDay) =>
      DateTime.now().toUtc().isBefore(closesAt(mealDay));

  String get label =>
      '${hour % 12 == 0 ? 12 : hour % 12} ${hour % 24 < 12 ? 'AM' : 'PM'}';
}
