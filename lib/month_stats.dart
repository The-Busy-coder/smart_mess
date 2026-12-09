import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Point values and waste bands. Any of them can be overridden in the Firestore document config/rewards.
const monthRules = <String, num>{
  'cleanMax': 5,
  'lowMax': 20,
  'moderateMax': 50,
  'cleanPoints': 10,
  'lowPoints': 5,
  'moderatePoints': 0,
  'highPoints': -5,
  'optOutPoints': 2,
};

/// Streak badges, in days of clean plates in a row within one month.
const badgeDays = [7, 16, 30];

/// A student's numbers for the current calendar month, worked out from their meal records.
/// Everything starts again on the 1st of each month.
class MonthStats {
  final DateTime monthStart;
  final int meals, points, streak, bestStreak;
  final double?
      avgWaste; // average waste % of this month's meals, null if there are none yet
  final DateTime? lastMeal;
  const MonthStats(
      {required this.monthStart,
      required this.meals,
      required this.points,
      required this.streak,
      required this.bestStreak,
      required this.avgWaste,
      required this.lastMeal});

  int get daysInMonth => DateTime(monthStart.year, monthStart.month + 1, 0).day;

  /// 7 and 16 days, then a full-month badge: 30 days, or the whole month when it is shorter (February).
  List<int> get badges => [
        badgeDays[0],
        badgeDays[1],
        daysInMonth < badgeDays[2] ? daysInMonth : badgeDays[2]
      ];

  DateTime get nextReset => DateTime(monthStart.year, monthStart.month + 1, 1);
  int get daysLeft {
    final n = DateTime.now();
    return nextReset.difference(DateTime(n.year, n.month, n.day)).inDays;
  }

  static MonthStats compute({
    required List<Map<String, dynamic>> meals,
    required List<Map<String, dynamic>> optouts,
    required List<Map<String, dynamic>> redemptions,
    required Map<String, num> r,
    required bool countUnverified,
    DateTime? now,
  }) {
    now ??= DateTime.now();
    final start = DateTime(now.year, now.month, 1),
        end = DateTime(now.year, now.month + 1, 1);
    final fmt = DateFormat('yyyy-MM-dd');
    bool inMonth(DateTime d) => !d.isBefore(start) && d.isBefore(end);

    final byDay = <String, List<double>>{};
    final eaten = <String>{};
    num points = 0;
    var total = 0.0, count = 0;
    DateTime? last;
    for (final m in meals) {
      final ts = m['date'];
      if (ts is! Timestamp) continue;
      final d = ts.toDate();
      if (!inMonth(d) || (m['identityVerified'] == false && !countUnverified))
        continue;
      final p = ((m['wastePct'] ?? 0) as num).toDouble(), day = fmt.format(d);
      total += p;
      count++;
      if (last == null || d.isAfter(last)) last = d;
      (byDay[day] ??= []).add(p);
      eaten.add('$day|${m['meal']}');
      points += p <= r['cleanMax']!
          ? r['cleanPoints']!
          : p < r['lowMax']!
              ? r['lowPoints']!
              : p < r['moderateMax']!
                  ? r['moderatePoints']!
                  : r['highPoints']!;
    }

    // Points for opting out in advance (not counted if the student ate that meal anyway).
    final today = fmt.format(now);
    for (final o in optouts) {
      final day = '${o['date'] ?? ''}', parsed = DateTime.tryParse(day);
      if (parsed == null || !inMonth(parsed) || day.compareTo(today) > 0)
        continue;
      for (final m in List<String>.from(o['meals'] ?? [])) {
        if (!eaten.contains('$day|$m')) points += r['optOutPoints']!;
      }
    }
    // Points already spent on rewards this month.
    for (final x in redemptions) {
      final ts = x['createdAt'];
      if (ts is Timestamp && inMonth(ts.toDate()))
        points -= (x['cost'] ?? 0) as num;
    }

    // Streak: days with recorded meals, oldest first. A day is clean when every meal that day is a clean plate.
    // Days without any recorded meal (opt-outs, leave, camera misses) neither add to nor break the streak.
    final days = byDay.keys.toList()..sort();
    var cur = 0, best = 0;
    for (final d in days) {
      cur = byDay[d]!.every((p) => p <= r['cleanMax']!) ? cur + 1 : 0;
      if (cur > best) best = cur;
    }
    return MonthStats(
        monthStart: start,
        meals: count,
        points: points < 0 ? 0 : points.round(),
        streak: cur,
        bestStreak: best,
        avgWaste: count == 0 ? null : total / count,
        lastMeal: last);
  }
}

/// Listens to the student's meals, opt-outs and redemptions and hands the builder fresh [MonthStats].
class MonthStatsBuilder extends StatefulWidget {
  final String uid;
  final Widget Function(BuildContext, MonthStats, Map<String, num>) builder;
  const MonthStatsBuilder(
      {super.key, required this.uid, required this.builder});
  @override
  State<MonthStatsBuilder> createState() => _MonthStatsBuilderState();
}

class _MonthStatsBuilderState extends State<MonthStatsBuilder> {
  final _db = FirebaseFirestore.instance;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _meals = _db
      .collection('meals')
      .where('studentId', isEqualTo: widget.uid)
      .snapshots();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _opt =
      _db.collection('optouts').where('uid', isEqualTo: widget.uid).snapshots();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _red = _db
      .collection('redemptions')
      .where('studentId', isEqualTo: widget.uid)
      .snapshots();
  Map<String, num> _rules = {...monthRules};
  bool _countUnverified = true;

  @override
  void initState() {
    super.initState();
    _db.doc('config/rewards').get().then((d) {
      final cfg = d.data() ?? {};
      final r = {...monthRules};
      cfg.forEach((k, v) {
        if (v is num && monthRules.containsKey(k)) r[k] = v;
      });
      if (mounted)
        setState(() {
          _rules = r;
          _countUnverified = cfg['countUnverified'] != false;
        });
    }).catchError((_) {});
  }

  List<Map<String, dynamic>> _rows(
          AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> s) =>
      s.data?.docs.map((d) => d.data()).toList() ?? [];

  @override
  Widget build(BuildContext context) =>
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _meals,
        builder: (c, m) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _opt,
          builder: (c, o) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _red,
            builder: (c, r) {
              if (m.hasError)
                return const Center(
                    child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                            'Could not load your meals. Check your connection and try again.')));
              if (!m.hasData)
                return const Center(child: CircularProgressIndicator());
              final st = MonthStats.compute(
                  meals: _rows(m),
                  optouts: _rows(o),
                  redemptions: _rows(r),
                  r: _rules,
                  countUnverified: _countUnverified);
              return widget.builder(c, st, _rules);
            },
          ),
        ),
      );
}
