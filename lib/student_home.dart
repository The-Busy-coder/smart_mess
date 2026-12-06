import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'cutoff.dart';

final _db = FirebaseFirestore.instance;
String _day(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
const _mealNames = ['breakfast', 'lunch', 'dinner'];
IconData _mealIcon(String m) => m == 'breakfast'
    ? Icons.free_breakfast
    : m == 'lunch'
        ? Icons.lunch_dining
        : Icons.dinner_dining;
Color _mealColor(String m) => m == 'breakfast'
    ? Colors.amber.shade800
    : m == 'lunch'
        ? Colors.green.shade600
        : Colors.indigo.shade400;
Color _levelColor(num v) => v < 30
    ? Colors.green
    : v < 60
        ? Colors.orange
        : Colors.red;
Color _catColor(String c) => c == 'high'
    ? Colors.red
    : c == 'moderate'
        ? Colors.orange
        : Colors.green;

String _ago(Timestamp? t) {
  if (t == null) return 'just now';
  final d = DateTime.now().difference(t.toDate());
  return d.inDays > 0
      ? '${d.inDays}d ago'
      : d.inHours > 0
          ? '${d.inHours}h ago'
          : d.inMinutes > 0
              ? '${d.inMinutes}m ago'
              : 'just now';
}

Widget _empty(BuildContext c, IconData icon, String title, [String? sub]) =>
    Center(
        child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 64, color: Theme.of(c).colorScheme.outline),
              const SizedBox(height: 12),
              Text(title, style: Theme.of(c).textTheme.titleMedium),
              if (sub != null)
                Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(sub, textAlign: TextAlign.center)),
            ])));

ShapeBorder _round([double r = 20]) =>
    RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));

class StudentHome extends StatefulWidget {
  final String uid;
  const StudentHome({super.key, required this.uid});
  @override
  State<StudentHome> createState() => _StudentHomeState();
}

class _StudentHomeState extends State<StudentHome> {
  int _i = 0;
  static const _titles = [
    'Smart Mess',
    'Menu',
    'Meal opt-out',
    'Rewards',
    'Complaints'
  ];

  Future<void> _profile() async {
    final ref = _db.doc('users/${widget.uid}');
    final u = (await ref.get()).data() ?? {};
    if (!mounted) return;
    final email = TextEditingController(text: '${u['familyEmail'] ?? ''}');
    var consent = u['familyConsent'] == true;
    await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sc) => StatefulBuilder(
            builder: (sc, setS) => Padding(
                padding: EdgeInsets.only(
                    bottom: MediaQuery.of(sc).viewInsets.bottom),
                child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Family contact',
                              style: Theme.of(sc).textTheme.titleLarge),
                          const SizedBox(height: 4),
                          Text(
                              'If your Waste Meter gets very high, the mess admin may email a short report to this address after reviewing it. You will be warned in the app first and can raise a complaint.',
                              style: Theme.of(sc).textTheme.bodySmall),
                          const SizedBox(height: 12),
                          TextField(
                              controller: email,
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                  labelText: 'Parent / guardian email',
                                  border: OutlineInputBorder())),
                          SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                  'I agree to this report being shared'),
                              value: consent,
                              onChanged: (v) => setS(() => consent = v)),
                          SizedBox(
                              width: double.infinity,
                              child: FilledButton(
                                  onPressed: () async {
                                    final e = email.text.trim();
                                    if (e.isNotEmpty &&
                                        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                            .hasMatch(e)) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(const SnackBar(
                                              content: Text(
                                                  'Enter a valid email address.')));
                                      return;
                                    }
                                    await ref.update({
                                      'familyEmail': e,
                                      'familyConsent': consent && e.isNotEmpty
                                    });
                                    if (sc.mounted) Navigator.pop(sc);
                                  },
                                  child: const Text('Save'))),
                        ])))));
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _Dashboard(uid: widget.uid),
      const _MenuTab(),
      _OptOut(uid: widget.uid),
      _Rewards(uid: widget.uid),
      _Complaints(uid: widget.uid)
    ];
    return Scaffold(
      appBar: AppBar(title: Text(_titles[_i]), actions: [
        IconButton(
            tooltip: 'Family contact',
            icon: const Icon(Icons.family_restroom),
            onPressed: _profile),
        IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: FirebaseAuth.instance.signOut)
      ]),
      body: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: KeyedSubtree(key: ValueKey(_i), child: pages[_i])),
      bottomNavigationBar: StreamBuilder<QuerySnapshot>(
        stream: _db
            .collection('complaints')
            .where('studentId', isEqualTo: widget.uid)
            .where('status', isEqualTo: 'pending')
            .snapshots(),
        builder: (c, s) {
          final n = s.data?.size ?? 0;
          Widget rep(IconData i) =>
              Badge(isLabelVisible: n > 0, label: Text('$n'), child: Icon(i));
          return NavigationBar(
              selectedIndex: _i,
              onDestinationSelected: (i) => setState(() => _i = i),
              destinations: [
                const NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home),
                    label: 'Home'),
                const NavigationDestination(
                    icon: Icon(Icons.menu_book_outlined),
                    selectedIcon: Icon(Icons.menu_book),
                    label: 'Menu'),
                const NavigationDestination(
                    icon: Icon(Icons.event_busy_outlined),
                    selectedIcon: Icon(Icons.event_busy),
                    label: 'Opt-out'),
                const NavigationDestination(
                    icon: Icon(Icons.card_giftcard_outlined),
                    selectedIcon: Icon(Icons.card_giftcard),
                    label: 'Rewards'),
                NavigationDestination(
                    icon: rep(Icons.report_outlined),
                    selectedIcon: rep(Icons.report),
                    label: 'Complaints'),
              ]);
        },
      ),
    );
  }
}

// ---------- Home ----------
class _Dashboard extends StatelessWidget {
  final String uid;
  const _Dashboard({required this.uid});

  Widget _tile(BuildContext c, IconData i, Color color, String value,
          String label) =>
      Expanded(
          child: Card(
              elevation: 0,
              color: color.withAlpha(30),
              shape: _round(),
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(i, color: color),
                        const SizedBox(height: 10),
                        Text(value,
                            style: Theme.of(c)
                                .textTheme
                                .headlineMedium
                                ?.copyWith(fontWeight: FontWeight.bold)),
                        Text(label)
                      ]))));

  @override
  Widget build(BuildContext context) =>
      StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _db.doc('users/$uid').snapshots(),
        builder: (c, s) {
          final m = s.data?.data();
          if (m == null)
            return const Center(child: CircularProgressIndicator());
          final cs = Theme.of(c).colorScheme, t = Theme.of(c).textTheme;
          final meter = ((m['wasteMeter'] ?? 0) as num)
              .toDouble()
              .clamp(0.0, 100.0)
              .toDouble();
          final points = (m['points'] ?? 0) as num,
              streak = ((m['streak'] ?? 0) as num).toInt();
          final best = ((m['bestStreak'] ?? m['streak'] ?? 0) as num)
              .toInt(); // badges stay unlocked once earned
          final first = '${m['name'] ?? ''}'.trim().split(' ').first;
          final color = _levelColor(meter), clean = streak.clamp(0, 5);
          final title = meter < 30
              ? 'Looking good!'
              : meter < 60
                  ? 'Getting high'
                  : 'Time to clean your plate';
          final sub = meter < 30
              ? 'Your plate habits are great. Keep it up.'
              : meter < 60
                  ? 'Try to finish what you take.'
                  : 'Repeated high waste may be reported.';
          final next =
              [7, 30, 100].firstWhere((n) => best < n, orElse: () => 0);
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text(first.isEmpty ? 'Hello!' : 'Hi, $first',
                style: t.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
            Text(DateFormat('EEEE, d MMMM').format(DateTime.now()),
                style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            _IncidentBanner(uid: uid),
            const SizedBox(height: 16),
            Card(
                elevation: 0,
                color: cs.surfaceContainerLow,
                shape: _round(24),
                child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Row(children: [
                      SizedBox(
                          width: 112,
                          height: 112,
                          child: TweenAnimationBuilder<double>(
                              tween: Tween(end: meter / 100),
                              duration: const Duration(milliseconds: 700),
                              builder: (_, v, __) =>
                                  Stack(fit: StackFit.expand, children: [
                                    CircularProgressIndicator(
                                        value: v,
                                        strokeWidth: 12,
                                        strokeCap: StrokeCap.round,
                                        backgroundColor: color.withAlpha(35),
                                        color: color),
                                    Center(
                                        child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                          Text('${(v * 100).round()}%',
                                              style: t.headlineSmall?.copyWith(
                                                  fontWeight: FontWeight.bold)),
                                          Text('waste meter',
                                              style: t.labelSmall)
                                        ])),
                                  ]))),
                      const SizedBox(width: 20),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(title,
                                style: t.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold, color: color)),
                            const SizedBox(height: 4),
                            Text(sub, style: t.bodySmall),
                            const SizedBox(height: 12),
                            if (meter > 0) ...[
                              Row(children: [
                                for (var i = 0; i < 5; i++)
                                  Padding(
                                      padding: const EdgeInsets.only(right: 4),
                                      child: Icon(
                                          i < clean
                                              ? Icons.check_circle
                                              : Icons.circle_outlined,
                                          size: 20,
                                          color: i < clean
                                              ? Colors.green
                                              : cs.outline))
                              ]),
                              const SizedBox(height: 4),
                              Text('$clean of 5 clean-plate days to reset',
                                  style: t.labelSmall),
                            ] else
                              Text('Your meter is clear.',
                                  style: t.labelMedium),
                          ])),
                    ]))),
            const SizedBox(height: 4),
            Row(children: [
              _tile(c, Icons.stars, Colors.amber.shade700, '$points',
                  'Reward points'),
              _tile(c, Icons.local_fire_department, Colors.deepOrange,
                  '$streak', 'Day streak'),
            ]),
            Card(
                elevation: 0,
                color: cs.surfaceContainerLow,
                shape: _round(),
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Badges',
                              style: t.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 12),
                          Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: [
                                for (final n in [7, 30, 100])
                                  Column(children: [
                                    CircleAvatar(
                                        radius: 26,
                                        backgroundColor: best >= n
                                            ? Colors.amber.withAlpha(60)
                                            : cs.surfaceContainerHighest,
                                        child: Icon(
                                            best >= n
                                                ? Icons.workspace_premium
                                                : Icons.lock_outline,
                                            size: 28,
                                            color: best >= n
                                                ? Colors.amber.shade800
                                                : cs.outline)),
                                    const SizedBox(height: 4),
                                    Text('$n-day', style: t.labelMedium)
                                  ])
                              ]),
                          const SizedBox(height: 14),
                          if (next == 0)
                            const Text('All badges unlocked. Amazing!')
                          else ...[
                            ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                    value: streak / next, minHeight: 8)),
                            const SizedBox(height: 6),
                            Text(
                                '${next - streak} more clean day${next - streak == 1 ? '' : 's'} to the $next-day badge',
                                style: t.bodySmall),
                          ],
                        ]))),
            const SizedBox(height: 8),
            Text('Recent meals',
                style: t.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            _MealList(uid: uid, limit: 7),
          ]);
        },
      );
}

/// Student's recent meals. [trailing] lets the Complaints tab add its own actions.
class _MealList extends StatelessWidget {
  final String uid;
  final int limit;
  final Widget Function(QueryDocumentSnapshot<Map<String, dynamic>>)? trailing;
  const _MealList({required this.uid, required this.limit, this.trailing});
  @override
  Widget build(BuildContext context) =>
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _db
            .collection('meals')
            .where('studentId', isEqualTo: uid)
            .snapshots(),
        builder: (c, s) {
          if (!s.hasData)
            return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()));
          final docs = [...s.data!.docs]..sort((a, b) =>
              (b['date'] as Timestamp).compareTo(a['date'] as Timestamp));
          if (docs.isEmpty)
            return Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: _empty(c, Icons.restaurant, 'No meals recorded yet',
                    'Your plate results will show up here.'));
          final cs = Theme.of(c).colorScheme;
          return Column(children: [
            for (final d in docs.take(limit))
              Card(
                margin: const EdgeInsets.symmetric(vertical: 4),
                elevation: 0,
                color: cs.surfaceContainerLow,
                shape: _round(16),
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: Row(children: [
                      CircleAvatar(
                          backgroundColor:
                              _mealColor('${d['meal']}').withAlpha(40),
                          child: Icon(_mealIcon('${d['meal']}'),
                              color: _mealColor('${d['meal']}'))),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(_cap('${d['meal']}'),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)),
                            Text(
                                DateFormat('EEE, d MMM')
                                    .format((d['date'] as Timestamp).toDate()),
                                style: Theme.of(c).textTheme.bodySmall),
                          ])),
                      Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Chip(
                                visualDensity: VisualDensity.compact,
                                side: BorderSide.none,
                                backgroundColor:
                                    _catColor('${d['category']}').withAlpha(40),
                                label: Text(
                                    '${d['wastePct']}% · ${d['category']}',
                                    style: TextStyle(
                                        color: _catColor('${d['category']}'),
                                        fontWeight: FontWeight.bold))),
                            if (trailing != null) trailing!(d),
                          ]),
                    ])),
              )
          ]);
        },
      );
}

// ---------- Menu ----------
class _MenuTab extends StatefulWidget {
  const _MenuTab();
  @override
  State<_MenuTab> createState() => _MenuTabState();
}

class _MenuTabState extends State<_MenuTab> {
  DateTime _date = DateTime.now();
  late Stream<DocumentSnapshot<Map<String, dynamic>>> _stream =
      _db.doc('menu/${_day(_date)}').snapshots();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme,
        t = Theme.of(context).textTheme,
        today = DateTime.now();
    final h = today.hour;
    final upNext = _day(_date) != _day(today)
        ? null
        : h < 10
            ? 'breakfast'
            : h < 15
                ? 'lunch'
                : h < 22
                    ? 'dinner'
                    : null;
    return Column(children: [
      SizedBox(
          height: 78,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            itemCount: 7,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final d = today.add(Duration(days: i)),
                  sel = _day(d) == _day(_date);
              return Material(
                  color: sel ? cs.primary : cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => setState(() {
                            _date = d;
                            _stream = _db.doc('menu/${_day(d)}').snapshots();
                          }),
                      child: SizedBox(
                          width: 58,
                          child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                    i == 0
                                        ? 'Today'
                                        : DateFormat('EEE').format(d),
                                    style: t.labelSmall?.copyWith(
                                        color: sel
                                            ? cs.onPrimary
                                            : cs.onSurfaceVariant)),
                                Text('${d.day}',
                                    style: t.titleLarge?.copyWith(
                                        fontWeight: FontWeight.bold,
                                        color:
                                            sel ? cs.onPrimary : cs.onSurface)),
                              ]))));
            },
          )),
      Expanded(
          child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _stream,
        builder: (c, s) {
          if (!s.hasData)
            return const Center(child: CircularProgressIndicator());
          final m = s.data!.data();
          if (m == null)
            return _empty(c, Icons.menu_book_outlined, 'Menu not published yet',
                'Check back later for ${DateFormat('EEEE').format(_date)}.');
          return ListView(padding: const EdgeInsets.all(12), children: [
            for (final k in _mealNames)
              Card(
                  elevation: 0,
                  color: k == upNext
                      ? _mealColor(k).withAlpha(30)
                      : cs.surfaceContainerLow,
                  shape: _round(),
                  child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CircleAvatar(
                                backgroundColor: _mealColor(k).withAlpha(40),
                                child:
                                    Icon(_mealIcon(k), color: _mealColor(k))),
                            const SizedBox(width: 14),
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Row(children: [
                                    Text(_cap(k),
                                        style: t.titleMedium?.copyWith(
                                            fontWeight: FontWeight.bold)),
                                    if (k == upNext)
                                      Padding(
                                          padding:
                                              const EdgeInsets.only(left: 8),
                                          child: Chip(
                                              label: const Text('Up next'),
                                              visualDensity:
                                                  VisualDensity.compact,
                                              side: BorderSide.none,
                                              backgroundColor:
                                                  _mealColor(k).withAlpha(50)))
                                  ]),
                                  const SizedBox(height: 4),
                                  Text(('${m[k] ?? ''}').trim().isEmpty
                                      ? 'Not set'
                                      : '${m[k]}'),
                                ])),
                          ])))
          ]);
        },
      )),
    ]);
  }
}

// ---------- Opt-out ----------
class _OptOut extends StatefulWidget {
  final String uid;
  const _OptOut({required this.uid});
  @override
  State<_OptOut> createState() => _OptOutState();
}

class _OptOutState extends State<_OptOut> {
  final _sel = <String>{};
  bool _loaded = false, _dirty = false, _saving = false;
  Timer? _timer;
  Cutoff _cut = const Cutoff();
  DateTime get _tomorrow => DateTime.now().add(const Duration(days: 1));
  String get _docId => '${widget.uid}_${_day(_tomorrow)}';

  @override
  void initState() {
    super.initState();
    Cutoff.load().then((c) {
      if (mounted) setState(() => _cut = c);
    });
    _db.doc('optouts/$_docId').get().then((d) {
      _sel.addAll(List<String>.from(d.data()?['meals'] ?? []));
      if (mounted) setState(() => _loaded = true);
    }).catchError((_) {
      if (mounted) setState(() => _loaded = true);
    });
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    await _db.doc('optouts/$_docId').set({
      'uid': widget.uid,
      'date': _day(_tomorrow),
      'meals': _sel.toList(),
      'updatedAt': FieldValue.serverTimestamp()
    });
    if (!mounted) return;
    setState(() {
      _saving = false;
      _dirty = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Saved. Thanks for helping reduce waste!')));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    final closed = !_cut.isOpen(_tomorrow);
    final left = _cut.closesAt(_tomorrow).difference(DateTime.now().toUtc()),
        leftText = left.inHours > 0
            ? '${left.inHours}h ${left.inMinutes % 60}m'
            : '${left.inMinutes + 1}m';
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    return Column(children: [
      Expanded(
          child: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
            elevation: 0,
            color: cs.primaryContainer,
            shape: _round(24),
            child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Tomorrow',
                          style: t.labelLarge
                              ?.copyWith(color: cs.onPrimaryContainer)),
                      Text(DateFormat('EEEE, d MMMM').format(_tomorrow),
                          style: t.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: cs.onPrimaryContainer)),
                      const SizedBox(height: 10),
                      Chip(
                          avatar: Icon(
                              closed ? Icons.lock_clock : Icons.timer_outlined,
                              size: 18,
                              color: closed ? Colors.red : cs.primary),
                          label: Text(closed
                              ? 'Closed (${_cut.label} cut-off)'
                              : 'Closes in $leftText')),
                    ]))),
        const SizedBox(height: 16),
        Text(
            'Tap the meals you will NOT eat. The mess then cooks only what is needed.',
            style: t.bodyMedium),
        const SizedBox(height: 12),
        for (final m in _mealNames)
          Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Builder(builder: (_) {
                final on = _sel.contains(m), color = _mealColor(m);
                return Material(
                    color: on ? color.withAlpha(35) : cs.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: BorderSide(
                            color: on ? color : Colors.transparent, width: 2)),
                    child: InkWell(
                        customBorder: _round(),
                        onTap: closed
                            ? null
                            : () => setState(() {
                                  on ? _sel.remove(m) : _sel.add(m);
                                  _dirty = true;
                                }),
                        child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(children: [
                              CircleAvatar(
                                  radius: 24,
                                  backgroundColor: color.withAlpha(45),
                                  child: Icon(_mealIcon(m), color: color)),
                              const SizedBox(width: 14),
                              Expanded(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                    Text(_cap(m),
                                        style: t.titleMedium?.copyWith(
                                            fontWeight: FontWeight.bold)),
                                    Text(on ? 'Skipping' : 'Eating',
                                        style: t.bodySmall?.copyWith(
                                            color: on
                                                ? color
                                                : cs.onSurfaceVariant))
                                  ])),
                              AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 200),
                                  child: Icon(
                                      on
                                          ? Icons.check_circle
                                          : Icons.circle_outlined,
                                      key: ValueKey(on),
                                      color: on ? color : cs.outline)),
                            ]))));
              })),
        const SizedBox(height: 4),
        Text(
            _sel.isEmpty
                ? "You're eating all meals tomorrow."
                : "You'll skip: ${_sel.map(_cap).join(', ')}.",
            style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
      ])),
      SafeArea(
          top: false,
          child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                      onPressed: closed || !_dirty || _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : Icon(_dirty ? Icons.save : Icons.check),
                      label: Text(_saving
                          ? 'Saving…'
                          : _dirty
                              ? 'Save'
                              : 'Saved'))))),
    ]);
  }
}

// ---------- Complaints ----------
class _Complaints extends StatelessWidget {
  final String uid;
  const _Complaints({required this.uid});

  static const _quick = [
    'The plate was already clean',
    'Wrong student identified',
    'I did not take this food',
    'Other'
  ];

  Future<void> _raise(
      BuildContext c, QueryDocumentSnapshot<Map<String, dynamic>> meal) async {
    final text = TextEditingController();
    final send = await showModalBottomSheet<bool>(
        context: c,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sc) => Padding(
            padding:
                EdgeInsets.only(bottom: MediaQuery.of(sc).viewInsets.bottom),
            child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          'Complaint about ${_cap('${meal['meal']}')} · ${DateFormat('d MMM').format((meal['date'] as Timestamp).toDate())}',
                          style: Theme.of(sc).textTheme.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                          'Waste recorded: ${meal['wastePct']}%. The admin will review the evidence photos.',
                          style: Theme.of(sc).textTheme.bodySmall),
                      const SizedBox(height: 12),
                      Wrap(spacing: 8, children: [
                        for (final q in _quick)
                          ActionChip(
                              label: Text(q), onPressed: () => text.text = q)
                      ]),
                      const SizedBox(height: 12),
                      TextField(
                          controller: text,
                          maxLines: 3,
                          decoration: const InputDecoration(
                              labelText: 'Why was this wrong?',
                              border: OutlineInputBorder())),
                      const SizedBox(height: 12),
                      SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                              onPressed: () => Navigator.pop(sc, true),
                              icon: const Icon(Icons.send),
                              label: const Text('Submit complaint'))),
                    ]))));
    if (send != true || !c.mounted) return;
    if (text.text.trim().isEmpty) {
      ScaffoldMessenger.of(c).showSnackBar(
          const SnackBar(content: Text('Please tell us what went wrong.')));
      return;
    }
    await _db.collection('complaints').add({
      'studentId': uid,
      'mealId': meal.id,
      'reason': text.text.trim(),
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp()
    });
    if (c.mounted)
      ScaffoldMessenger.of(c)
          .showSnackBar(const SnackBar(content: Text('Complaint submitted.')));
  }

  Widget _status(String s) {
    final up = s == 'upheld',
        pending = s == 'pending',
        color = pending
            ? Colors.orange
            : up
                ? Colors.green
                : Colors.red;
    return Chip(
        visualDensity: VisualDensity.compact,
        side: BorderSide.none,
        backgroundColor: color.withAlpha(40),
        avatar: Icon(
            pending
                ? Icons.hourglass_top
                : up
                    ? Icons.check_circle
                    : Icons.cancel,
            size: 16,
            color: color),
        label: Text(
            pending
                ? 'Under review'
                : up
                    ? 'Upheld · refunded'
                    : 'Rejected',
            style: TextStyle(color: color, fontWeight: FontWeight.bold)));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _db
          .collection('complaints')
          .where('studentId', isEqualTo: uid)
          .snapshots(),
      builder: (c, s) {
        final all = [
          ...(s.data?.docs ?? <QueryDocumentSnapshot<Map<String, dynamic>>>[])
        ];
        int ts(QueryDocumentSnapshot<Map<String, dynamic>> d) =>
            (d.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ??
            DateTime.now().millisecondsSinceEpoch;
        all.sort((a, b) => ts(b).compareTo(ts(a)));
        final byMeal = {
          for (final d in all) '${d.data()['mealId']}': '${d.data()['status']}'
        };
        return ListView(padding: const EdgeInsets.all(16), children: [
          Card(
              elevation: 0,
              color: cs.secondaryContainer,
              shape: _round(),
              child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    Icon(Icons.info_outline, color: cs.onSecondaryContainer),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Text(
                            'Think a penalty was unfair? You can raise a complaint within 4 days of the meal.',
                            style: TextStyle(color: cs.onSecondaryContainer)))
                  ]))),
          const SizedBox(height: 12),
          Text('Your meals',
              style: t.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          _MealList(
              uid: uid,
              limit: 10,
              trailing: (d) {
                final st = byMeal[d.id];
                if (st != null) return _status(st);
                final age = DateTime.now()
                    .difference((d['date'] as Timestamp).toDate())
                    .inDays;
                if (age > 4)
                  return Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('Window closed', style: t.labelSmall));
                return Column(children: [
                  TextButton(
                      onPressed: () => _raise(c, d),
                      child: const Text('Complain')),
                  Text('${4 - age} day${4 - age == 1 ? '' : 's'} left',
                      style: t.labelSmall)
                ]);
              }),
          const SizedBox(height: 16),
          Text('My complaints',
              style: t.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          if (all.isEmpty)
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: _empty(
                    c, Icons.sentiment_satisfied_alt, 'No complaints yet'))
          else
            for (final d in all)
              Card(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  elevation: 0,
                  color: cs.surfaceContainerLow,
                  shape: _round(16),
                  child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              _status('${d.data()['status']}'),
                              const Spacer(),
                              Text(_ago(d.data()['createdAt'] as Timestamp?),
                                  style: t.labelSmall)
                            ]),
                            const SizedBox(height: 8),
                            Text('"${d.data()['reason'] ?? ''}"',
                                style: const TextStyle(
                                    fontStyle: FontStyle.italic)),
                          ]))),
        ]);
      },
    );
  }
}

// ---------- Rewards ----------
const _defaultRules = {
  'cleanMax': 5,
  'lowMax': 20,
  'moderateMax': 50,
  'cleanPoints': 10,
  'lowPoints': 5,
  'moderatePoints': 0,
  'highPoints': -5,
  'moderateMeter': 10,
  'highMeter': 25,
  'resetDays': 5,
  'optOutPoints': 2,
};

class _Rewards extends StatefulWidget {
  final String uid;
  const _Rewards({required this.uid});
  @override
  State<_Rewards> createState() => _RewardsState();
}

class _RewardsState extends State<_Rewards> {
  late final Future<DocumentSnapshot<Map<String, dynamic>>> _rules =
      _db.doc('config/rewards').get();
  String _sign(num n) => n > 0 ? '+$n' : '$n';

  Future<void> _redeem(QueryDocumentSnapshot<Map<String, dynamic>> r) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
                title: Text('Redeem ${r['title']}?'),
                content: Text(
                    '${r['cost']} points will be deducted from your balance.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Redeem'))
                ]));
    if (ok != true || !mounted) return;
    try {
      final res = await FirebaseFunctions.instance
          .httpsCallable('redeemReward')
          .call({'rewardId': r.id});
      if (!mounted) return;
      showDialog(
          context: context,
          builder: (_) => AlertDialog(
                  icon: const Icon(Icons.celebration, size: 40),
                  title: const Text('Show this code at the counter'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    SelectableText('${res.data['code']}',
                        style: Theme.of(context)
                            .textTheme
                            .headlineMedium
                            ?.copyWith(
                                fontWeight: FontWeight.bold, letterSpacing: 4)),
                    const SizedBox(height: 8),
                    Text('${r['title']}')
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Done'))
                  ]));
    } on FirebaseFunctionsException catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.message ?? 'Could not redeem.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _db.doc('users/${widget.uid}').snapshots(),
      builder: (c, us) {
        final points = ((us.data?.data()?['points'] ?? 0) as num).toInt();
        return ListView(padding: const EdgeInsets.all(16), children: [
          Card(
              elevation: 0,
              color: cs.primaryContainer,
              shape: _round(24),
              child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(children: [
                    Icon(Icons.stars, size: 44, color: Colors.amber.shade700),
                    const SizedBox(width: 14),
                    Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('$points',
                              style: t.displaySmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: cs.onPrimaryContainer)),
                          Text('reward points',
                              style: TextStyle(color: cs.onPrimaryContainer))
                        ]),
                  ]))),
          FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              future: _rules,
              builder: (c, rs) {
                final Map<String, dynamic> r = {
                  ..._defaultRules,
                  ...?rs.data?.data()
                };
                num n(String k) => r[k] as num;
                final lines = [
                  'Clean plate (${n('cleanMax')}% or less left): ${_sign(n('cleanPoints'))} points',
                  'Low waste (under ${n('lowMax')}%): ${_sign(n('lowPoints'))} points',
                  'Moderate waste (under ${n('moderateMax')}%): ${_sign(n('moderatePoints'))} points, meter +${n('moderateMeter')}%',
                  'High waste: ${_sign(n('highPoints'))} points, meter +${n('highMeter')}%',
                  'Opting out of a meal in advance: +${n('optOutPoints')} points each',
                  '${n('resetDays')} clean days in a row resets your meter to 0%',
                ];
                return ExpansionTile(
                    leading: const Icon(Icons.help_outline),
                    title: const Text('How points work'),
                    children: [
                      for (final l in lines)
                        ListTile(dense: true, title: Text(l))
                    ]);
              }),
          const SizedBox(height: 8),
          Text('Rewards',
              style: t.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _db
                .collection('rewards')
                .where('active', isEqualTo: true)
                .snapshots(),
            builder: (c, s) {
              final docs = [
                ...(s.data?.docs ??
                    <QueryDocumentSnapshot<Map<String, dynamic>>>[])
              ]..sort((a, b) =>
                  ((a['cost'] ?? 0) as num).compareTo((b['cost'] ?? 0) as num));
              if (docs.isEmpty)
                return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: _empty(
                        c,
                        Icons.card_giftcard,
                        'No rewards available yet',
                        'The mess will add rewards soon.'));
              return Column(children: [
                for (final r in docs)
                  Builder(builder: (_) {
                    final cost = ((r['cost'] ?? 1) as num).toInt(),
                        can = points >= cost;
                    final desc = '${r.data()['description'] ?? ''}';
                    return Card(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        elevation: 0,
                        color: cs.surfaceContainerLow,
                        shape: _round(),
                        child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(children: [
                                    CircleAvatar(
                                        backgroundColor:
                                            Colors.amber.withAlpha(50),
                                        child: Icon(Icons.card_giftcard,
                                            color: Colors.amber.shade800)),
                                    const SizedBox(width: 12),
                                    Expanded(
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                          Text('${r['title']}',
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.w600)),
                                          if (desc.isNotEmpty)
                                            Text(desc, style: t.bodySmall)
                                        ])),
                                    Chip(
                                        visualDensity: VisualDensity.compact,
                                        label: Text('$cost pts')),
                                  ]),
                                  const SizedBox(height: 10),
                                  ClipRRect(
                                      borderRadius: BorderRadius.circular(4),
                                      child: LinearProgressIndicator(
                                          value:
                                              (points / cost).clamp(0.0, 1.0),
                                          minHeight: 6)),
                                  const SizedBox(height: 6),
                                  Row(children: [
                                    Expanded(
                                        child: Text(
                                            can
                                                ? 'You can redeem this'
                                                : '${cost - points} more points needed',
                                            style: t.labelSmall)),
                                    FilledButton(
                                        onPressed:
                                            can ? () => _redeem(r) : null,
                                        child: const Text('Redeem')),
                                  ]),
                                ])));
                  })
              ]);
            },
          ),
          const SizedBox(height: 12),
          Text('My redemptions',
              style: t.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _db
                .collection('redemptions')
                .where('studentId', isEqualTo: widget.uid)
                .snapshots(),
            builder: (c, s) {
              final now = DateTime.now().millisecondsSinceEpoch;
              int ts(QueryDocumentSnapshot<Map<String, dynamic>> d) =>
                  (d.data()['createdAt'] as Timestamp?)
                      ?.millisecondsSinceEpoch ??
                  now;
              final docs = [
                ...(s.data?.docs ??
                    <QueryDocumentSnapshot<Map<String, dynamic>>>[])
              ]..sort((a, b) => ts(b).compareTo(ts(a)));
              if (docs.isEmpty)
                return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Nothing redeemed yet.'));
              return Column(children: [
                for (final d in docs)
                  Builder(builder: (_) {
                    final done = d['status'] == 'fulfilled';
                    return Card(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        elevation: 0,
                        color: cs.surfaceContainerLow,
                        shape: _round(16),
                        child: ListTile(
                            title: Text('${d['title']}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)),
                            subtitle: Text(
                                'Code ${d.id} · ${_ago(d.data()['createdAt'] as Timestamp?)}'),
                            trailing: Chip(
                                visualDensity: VisualDensity.compact,
                                side: BorderSide.none,
                                backgroundColor:
                                    (done ? Colors.green : Colors.orange)
                                        .withAlpha(40),
                                label: Text(
                                    done ? 'Collected' : 'Ready to collect',
                                    style: TextStyle(
                                        color:
                                            done ? Colors.green : Colors.orange,
                                        fontWeight: FontWeight.bold)))));
                  })
              ]);
            },
          ),
          const SizedBox(height: 12),
          Text('Top streaks',
              style: t.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _db
                .collection('leaderboard')
                .where('streak', isGreaterThan: 0)
                .orderBy('streak', descending: true)
                .limit(10)
                .snapshots(),
            builder: (c, s) {
              final docs = s.data?.docs ?? [];
              if (docs.isEmpty)
                return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('No streaks yet. Be the first!'));
              return Column(children: [
                for (var i = 0; i < docs.length; i++)
                  Card(
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      elevation: 0,
                      shape: _round(14),
                      color: docs[i].id == widget.uid
                          ? cs.primaryContainer
                          : cs.surfaceContainerLow,
                      child: ListTile(
                          dense: true,
                          leading: i < 3
                              ? Icon(Icons.emoji_events,
                                  color: [
                                    Colors.amber.shade700,
                                    Colors.blueGrey,
                                    Colors.brown.shade400
                                  ][i])
                              : Text('${i + 1}', style: t.titleSmall),
                          title: Text(
                              '${docs[i]['name']}${docs[i].id == widget.uid ? ' (you)' : ''}'),
                          trailing:
                              Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.local_fire_department,
                                color: Colors.deepOrange, size: 18),
                            const SizedBox(width: 4),
                            Text('${docs[i]['streak']} days',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold))
                          ])))
              ]);
            },
          ),
        ]);
      },
    );
  }
}

class _IncidentBanner extends StatelessWidget {
  final String uid;
  const _IncidentBanner({required this.uid});
  @override
  Widget build(BuildContext context) =>
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _db
            .collection('incidents')
            .where('studentId', isEqualTo: uid)
            .where('status', isEqualTo: 'pending')
            .snapshots(),
        builder: (c, s) {
          if ((s.data?.size ?? 0) == 0) return const SizedBox.shrink();
          return Card(
              margin: const EdgeInsets.only(top: 12),
              elevation: 0,
              color: Colors.orange.withAlpha(40),
              shape: _round(),
              child: const Padding(
                  padding: EdgeInsets.all(14),
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.warning_amber, color: Colors.orange),
                        SizedBox(width: 10),
                        Expanded(
                            child: Text(
                                'Your Waste Meter has crossed the limit. A report may be shared with the mess management, the caretaker and your family contact (if you added one) after admin review. If you think this is unfair, raise a complaint from the Complaints tab.')),
                      ])));
        },
      );
}
