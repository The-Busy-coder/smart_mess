import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'cutoff.dart';

final _db = FirebaseFirestore.instance;
String _day(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
Color _meterColor(num v) => v < 30
    ? Colors.green
    : v < 60
        ? Colors.orange
        : Colors.red;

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

String _initialsOf(String n) {
  final p = n.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
  if (p.isEmpty) return '?';
  return (p.first[0] + (p.length > 1 ? p[1][0] : '')).toUpperCase();
}

Widget _emptyState(BuildContext c, IconData icon, String title,
        [String? sub]) =>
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

/// Admin = the catering company that supplies the mess food.
class AdminHome extends StatefulWidget {
  const AdminHome({super.key});
  @override
  State<AdminHome> createState() => _AdminHomeState();
}

class _AdminHomeState extends State<AdminHome> {
  int _i = 0;
  static const _titles = ['Dashboard', 'Disputes', 'Menu', 'Students', 'More'];

  @override
  Widget build(BuildContext context) {
    final pages = [
      _Overview(onGo: (i) => setState(() => _i = i)),
      const _Disputes(),
      const _MenuEditor(),
      const _Students(),
      const _More()
    ];
    return Scaffold(
      appBar: AppBar(title: Text(_titles[_i]), actions: [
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
            .where('status', isEqualTo: 'pending')
            .snapshots(),
        builder: (c, s) {
          final n = s.data?.size ?? 0;
          Widget gavel(IconData i) =>
              Badge(isLabelVisible: n > 0, label: Text('$n'), child: Icon(i));
          return NavigationBar(
              selectedIndex: _i,
              onDestinationSelected: (i) => setState(() => _i = i),
              destinations: [
                const NavigationDestination(
                    icon: Icon(Icons.dashboard_outlined),
                    selectedIcon: Icon(Icons.dashboard),
                    label: 'Overview'),
                NavigationDestination(
                    icon: gavel(Icons.gavel_outlined),
                    selectedIcon: gavel(Icons.gavel),
                    label: 'Disputes'),
                const NavigationDestination(
                    icon: Icon(Icons.restaurant_menu_outlined),
                    selectedIcon: Icon(Icons.restaurant_menu),
                    label: 'Menu'),
                const NavigationDestination(
                    icon: Icon(Icons.people_outline),
                    selectedIcon: Icon(Icons.people),
                    label: 'Students'),
                const NavigationDestination(
                    icon: Icon(Icons.apps_outlined),
                    selectedIcon: Icon(Icons.apps),
                    label: 'More'),
              ]);
        },
      ),
    );
  }
}

// ---------- Dashboard ----------
class _Overview extends StatefulWidget {
  final void Function(int) onGo;
  const _Overview({required this.onGo});
  @override
  State<_Overview> createState() => _OverviewState();
}

class _OverviewState extends State<_Overview> {
  int? _total;
  @override
  void initState() {
    super.initState();
    _db
        .collection('users')
        .where('role', isEqualTo: 'student')
        .count()
        .get()
        .then((r) {
      if (mounted) setState(() => _total = r.count);
    }).catchError((_) {});
  }

  Widget _tile(IconData i, String label, String value, Color color,
          VoidCallback onTap) =>
      Card(
        elevation: 0,
        color: color.withAlpha(30),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: InkWell(
            onTap: onTap,
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(i, color: color),
                      const SizedBox(height: 12),
                      Text(value,
                          style: Theme.of(context)
                              .textTheme
                              .headlineMedium
                              ?.copyWith(fontWeight: FontWeight.bold)),
                      Text(label)
                    ]))),
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    final h = DateTime.now().hour;
    final greet = h < 12
        ? 'Good morning'
        : h < 17
            ? 'Good afternoon'
            : 'Good evening';
    final onHero = cs.onPrimary;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(greet,
          style: t.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
      Text(DateFormat('EEEE, d MMMM').format(DateTime.now()),
          style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
      const SizedBox(height: 16),
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _db
            .collection('optouts')
            .where('date',
                isEqualTo: _day(DateTime.now().add(const Duration(days: 1))))
            .snapshots(),
        builder: (c, s) {
          final counts = {for (final m in _mealNames) m: <String>{}};

          for (final d in s.data?.docs ??
              <QueryDocumentSnapshot<Map<String, dynamic>>>[]) {
            final uid = d.data()['uid'] as String?;

            if (uid == null || uid.isEmpty) continue;

            for (final m in List<String>.from(d.data()['meals'] ?? [])) {
              if (counts.containsKey(m)) {
                counts[m]!.add(uid);
              }
            }
          }
          return Material(
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            color: cs.primary,
            child: InkWell(
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const _OptOutPage())),
              child: Ink(
                decoration: BoxDecoration(
                    gradient: LinearGradient(
                        colors: [cs.primary, cs.tertiary],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight)),
                child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Text("Tomorrow's meals",
                                style: t.titleMedium?.copyWith(
                                    color: onHero,
                                    fontWeight: FontWeight.bold)),
                            const Spacer(),
                            Icon(Icons.arrow_forward, color: onHero)
                          ]),
                          Text('Expected diners (tap to see who opted out)',
                              style: t.bodySmall
                                  ?.copyWith(color: onHero.withAlpha(210))),
                          const SizedBox(height: 16),
                          Row(children: [
                            for (final m in _mealNames)
                              Expanded(
                                  child: Column(children: [
                                Icon(_mealIcon(m), color: onHero),
                                const SizedBox(height: 4),
                                Text(
                                    _total == null
                                        ? '–'
                                        : '${_total! - counts[m]!.length}',
                                    style: t.headlineMedium?.copyWith(
                                        color: onHero,
                                        fontWeight: FontWeight.bold)),
                                Text('${_cap(m)}\n${counts[m]} skipping',
                                    textAlign: TextAlign.center,
                                    style: t.labelSmall?.copyWith(
                                        color: onHero.withAlpha(220))),
                              ]))
                          ]),
                        ])),
              ),
            ),
          );
        },
      ),
      const SizedBox(height: 12),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child: StreamBuilder<QuerySnapshot>(
                stream: _db
                    .collection('complaints')
                    .where('status', isEqualTo: 'pending')
                    .snapshots(),
                builder: (c, s) {
                  final n = s.data?.size ?? 0;
                  return _tile(
                      n == 0 ? Icons.verified : Icons.gavel,
                      'Pending complaints',
                      '$n',
                      n == 0 ? Colors.green : Colors.red,
                      () => widget.onGo(1));
                })),
        const SizedBox(width: 12),
        Expanded(
            child: _tile(
                Icons.people,
                'Registered students',
                _total == null ? '–' : '$_total',
                cs.primary,
                () => widget.onGo(3))),
      ]),
      const SizedBox(height: 12),
      StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _db.doc('menu/${_day(DateTime.now())}').snapshots(),
        builder: (c, s) {
          final m = s.data?.data();
          return Card(
              elevation: 0,
              color: cs.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Text("Today's menu",
                              style: t.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold)),
                          const Spacer(),
                          TextButton(
                              onPressed: () => widget.onGo(2),
                              child: Text(m == null ? 'Add' : 'Edit'))
                        ]),
                        if (m == null)
                          const Text("No menu published for today yet.")
                        else
                          for (final k in _mealNames)
                            Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Icon(_mealIcon(k),
                                          color: _mealColor(k), size: 20),
                                      const SizedBox(width: 10),
                                      Expanded(child: Text('${m[k] ?? '-'}'))
                                    ])),
                      ])));
        },
      ),
    ]);
  }
}

// ---------- Disputes ----------
class _Disputes extends StatefulWidget {
  const _Disputes();
  @override
  State<_Disputes> createState() => _DisputesState();
}

class _DisputesState extends State<_Disputes> {
  bool _pending = true;
  final _pendingS = _db
      .collection('complaints')
      .where('status', isEqualTo: 'pending')
      .snapshots();
  final _resolvedS = _db
      .collection('complaints')
      .where('status', whereIn: ['upheld', 'rejected']).snapshots();

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                          value: true,
                          label: Text('Pending'),
                          icon: Icon(Icons.hourglass_top)),
                      ButtonSegment(
                          value: false,
                          label: Text('Resolved'),
                          icon: Icon(Icons.history)),
                    ],
                    selected: {
                      _pending
                    },
                    onSelectionChanged: (s) =>
                        setState(() => _pending = s.first)))),
        Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _pending ? _pendingS : _resolvedS,
          builder: (c, s) {
            if (!s.hasData)
              return const Center(child: CircularProgressIndicator());
            final now = DateTime.now().millisecondsSinceEpoch;
            int ts(QueryDocumentSnapshot<Map<String, dynamic>> d) =>
                (d.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ??
                now;
            final docs = [...s.data!.docs]
              ..sort((a, b) => ts(b).compareTo(ts(a)));
            if (docs.isEmpty) {
              return _pending
                  ? _emptyState(c, Icons.check_circle_outline, 'All caught up!',
                      'No complaints are waiting for a decision.')
                  : _emptyState(c, Icons.history, 'Nothing resolved yet');
            }
            return ListView.builder(
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: docs.length,
                itemBuilder: (_, i) =>
                    _ComplaintCard(docs[i], key: ValueKey(docs[i].id)));
          },
        )),
      ]);
}

class _ComplaintCard extends StatefulWidget {
  final QueryDocumentSnapshot<Map<String, dynamic>> doc;
  const _ComplaintCard(this.doc, {super.key});
  @override
  State<_ComplaintCard> createState() => _ComplaintCardState();
}

class _ComplaintCardState extends State<_ComplaintCard> {
  late final Future<List<DocumentSnapshot<Map<String, dynamic>>>> _f =
      Future.wait([
    _db.doc('users/${widget.doc.data()['studentId']}').get(),
    _db.doc('meals/${widget.doc.data()['mealId']}').get(),
  ]);

  Future<void> _photos() async {
    final id = widget.doc.data()['mealId'];
    final r = await Future.wait(
        [_db.doc('meals/$id').get(), _db.doc('evidence/$id').get()]);
    if (!mounted) return;
    final m = r[0].data();
    final photos = (r[1].data()?['photos'] as List?)?.cast<String>() ?? [];
    if (photos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:
              Text('No photos available (they are deleted after 4 days).')));
      return;
    }
    _logView('$id', '${widget.doc.data()['studentId']}');
    showDialog(
        context: context,
        builder: (_) => _PhotoDialog(
            photos: photos,
            info: 'Waste ${m?['wastePct']}% (${m?['category']})'));
  }

  Future<void> _decide(String status) async {
    final up = status == 'upheld';
    final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
                title: Text(
                    up ? 'Uphold this complaint?' : 'Reject this complaint?'),
                content: Text(up
                    ? 'The student gets their points back and their Waste Meter is reduced.'
                    : 'The penalty stays in place.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(up ? 'Uphold' : 'Reject')),
                ]));
    if (ok != true) return;
    await widget.doc.reference.update({
      'status': status,
      'resolvedBy': FirebaseAuth.instance.currentUser!.uid,
      'resolvedAt': FieldValue.serverTimestamp()
    });
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(up
              ? 'Complaint upheld. Refund applied.'
              : 'Complaint rejected.')));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme, c = widget.doc.data();
    final status = '${c['status']}';
    return FutureBuilder<List<DocumentSnapshot<Map<String, dynamic>>>>(
      future: _f,
      builder: (_, s) {
        final u = s.data?[0].data(), m = s.data?[1].data();
        final name =
            '${u?['name'] ?? (s.hasData ? 'Unknown student' : 'Loading…')}';
        final cat = '${m?['category'] ?? ''}';
        final catColor = cat == 'high'
            ? Colors.red
            : cat == 'moderate'
                ? Colors.orange
                : Colors.green;
        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          elevation: 0,
          color: cs.surfaceContainerLow,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      CircleAvatar(
                          backgroundColor: cs.primaryContainer,
                          child: Text(_initialsOf(name),
                              style: TextStyle(
                                  color: cs.onPrimaryContainer,
                                  fontWeight: FontWeight.bold))),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)),
                            Text(
                                '${m == null ? 'Meal' : _cap('${m['meal']}')} · raised ${_ago(c['createdAt'] as Timestamp?)}',
                                style: Theme.of(context).textTheme.bodySmall),
                          ])),
                      if (m != null)
                        Chip(
                            visualDensity: VisualDensity.compact,
                            backgroundColor: catColor.withAlpha(40),
                            side: BorderSide.none,
                            label: Text('${m['wastePct']}% waste',
                                style: TextStyle(
                                    color: catColor,
                                    fontWeight: FontWeight.bold))),
                    ]),
                    const SizedBox(height: 12),
                    Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest.withAlpha(120),
                            borderRadius: BorderRadius.circular(12)),
                        child: Text(
                            ('${c['reason'] ?? ''}').isEmpty
                                ? 'No reason given.'
                                : '"${c['reason']}"',
                            style:
                                const TextStyle(fontStyle: FontStyle.italic))),
                    const SizedBox(height: 12),
                    if (status == 'pending')
                      Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            OutlinedButton.icon(
                                onPressed: _photos,
                                icon: const Icon(Icons.photo_library_outlined),
                                label: const Text('Photos')),
                            TextButton(
                                onPressed: () => _decide('rejected'),
                                child: const Text('Reject')),
                            FilledButton.icon(
                                onPressed: () => _decide('upheld'),
                                icon: const Icon(Icons.undo),
                                label: const Text('Uphold & refund')),
                          ])
                    else
                      Row(children: [
                        Chip(
                            avatar: Icon(
                                status == 'upheld'
                                    ? Icons.check_circle
                                    : Icons.cancel,
                                color: status == 'upheld'
                                    ? Colors.green
                                    : Colors.red,
                                size: 18),
                            label: Text(_cap(status))),
                        const SizedBox(width: 8),
                        Text(_ago(c['resolvedAt'] as Timestamp?)),
                      ]),
                  ])),
        );
      },
    );
  }
}

class _PhotoDialog extends StatelessWidget {
  final List<String> photos;
  final String info;
  const _PhotoDialog({required this.photos, required this.info});
  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(info),
        content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
                child: Column(children: [
              for (final p in photos)
                Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InteractiveViewer(
                        child: Image.memory(base64Decode(p),
                            gaplessPlayback: true,
                            errorBuilder: (_, __, ___) =>
                                const Text('Could not display this photo.')))),
            ]))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'))
        ],
      );
}

// ---------- Menu management ----------
class _MenuEditor extends StatefulWidget {
  const _MenuEditor();
  @override
  State<_MenuEditor> createState() => _MenuEditorState();
}

class _MenuEditorState extends State<_MenuEditor> {
  DateTime _date = DateTime.now();
  bool _dirty = false, _saving = false;
  Cutoff _cut = const Cutoff();
  final _c = {for (final k in _mealNames) k: TextEditingController()};

  // A day's menu is locked once students' opt-out for that day has closed.
  bool get _locked => !_cut.isOpen(_date);

  @override
  void initState() {
    super.initState();
    Cutoff.load().then((c) {
      if (mounted) setState(() => _cut = c);
    });
    _load(_date);
  }

  void _fill(Map<String, dynamic>? m) {
    for (final k in _c.keys) {
      _c[k]!.text = '${m?[k] ?? ''}';
    }
  }

  Future<void> _load(DateTime d) async {
    _fill((await _db.doc('menu/${_day(d)}').get()).data());
    if (mounted) setState(() => _dirty = false);
  }

  Future<void> _select(DateTime d) async {
    if (_dirty) {
      final ok = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
                  title: const Text('Discard changes?'),
                  content: const Text('You have unsaved changes for this day.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Keep editing')),
                    FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Discard'))
                  ]));
      if (ok != true) return;
    }
    setState(() => _date = d);
    _load(d);
  }

  Future<void> _copyPrevious() async {
    final m = (await _db
            .doc('menu/${_day(_date.subtract(const Duration(days: 1)))}')
            .get())
        .data();
    if (!mounted) return;
    if (m == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No menu found for the previous day.')));
      return;
    }
    _fill(m);
    setState(() => _dirty = true);
  }

  Widget _lockBanner() {
    final locked = _locked, color = locked ? Colors.red : Colors.blue;
    final until = DateFormat('EEE, d MMM')
        .format(_date.subtract(const Duration(days: 1)));
    return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: color.withAlpha(30),
            borderRadius: BorderRadius.circular(16)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(locked ? Icons.lock : Icons.schedule, color: color),
          const SizedBox(width: 10),
          Expanded(
              child: Text(locked
                  ? "Locked. Students' opt-out for this day closed at ${_cut.label} on $until, so the menu can no longer be changed."
                  : "You can edit this menu until ${_cut.label} on $until, when students' opt-out closes.")),
        ]));
  }

  Future<void> _save() async {
    if (_locked) return;
    setState(() => _saving = true);
    await _db
        .doc('menu/${_day(_date)}')
        .set({for (final k in _c.keys) k: _c[k]!.text.trim()});
    if (!mounted) return;
    setState(() {
      _saving = false;
      _dirty = false;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Menu saved')));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    final today = DateTime.now();
    return Column(children: [
      SizedBox(
          height: 78,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            itemCount: 15,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              if (i == 14)
                return IconButton.filledTonal(
                    tooltip: 'Pick a date',
                    icon: const Icon(Icons.calendar_month),
                    onPressed: () async {
                      final d = await showDatePicker(
                          context: context,
                          initialDate: _date,
                          firstDate: today.subtract(const Duration(days: 30)),
                          lastDate: today.add(const Duration(days: 365)));
                      if (d != null) _select(d);
                    });
              final d = today.add(Duration(days: i)),
                  sel = _day(d) == _day(_date);
              return Material(
                  color: sel ? cs.primary : cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => _select(d),
                      child: SizedBox(
                          width: 56,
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
                                if (!_cut.isOpen(d))
                                  Icon(Icons.lock,
                                      size: 12,
                                      color: sel ? cs.onPrimary : cs.outline),
                              ]))));
            },
          )),
      Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
          child: Row(children: [
            Expanded(
                child: Text(DateFormat('EEEE, d MMMM y').format(_date),
                    style:
                        t.titleMedium?.copyWith(fontWeight: FontWeight.bold))),
            TextButton.icon(
                onPressed: _locked ? null : _copyPrevious,
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('Copy previous day')),
          ])),
      Expanded(
          child: ListView(padding: const EdgeInsets.all(12), children: [
        _lockBanner(),
        for (final k in _mealNames)
          Card(
              elevation: 0,
              color: cs.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          CircleAvatar(
                              radius: 18,
                              backgroundColor: _mealColor(k).withAlpha(40),
                              child: Icon(_mealIcon(k),
                                  color: _mealColor(k), size: 20)),
                          const SizedBox(width: 10),
                          Text(_cap(k),
                              style: t.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold)),
                        ]),
                        const SizedBox(height: 10),
                        TextField(
                            controller: _c[k],
                            enabled: !_locked,
                            maxLines: 3,
                            minLines: 2,
                            onChanged: (_) {
                              if (!_dirty) setState(() => _dirty = true);
                            },
                            decoration: const InputDecoration(
                                hintText: 'e.g. Idli, sambar, coconut chutney',
                                border: OutlineInputBorder())),
                      ]))),
      ])),
      SafeArea(
          top: false,
          child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                      onPressed: _dirty && !_saving && !_locked ? _save : null,
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : Icon(_locked
                              ? Icons.lock
                              : _dirty
                                  ? Icons.save
                                  : Icons.check),
                      label: Text(_locked
                          ? 'Locked'
                          : _saving
                              ? 'Saving…'
                              : _dirty
                                  ? 'Save menu'
                                  : 'Saved'))))),
    ]);
  }
}

// ---------- Student management ----------
class _Students extends StatefulWidget {
  const _Students();
  @override
  State<_Students> createState() => _StudentsState();
}

class _StudentsState extends State<_Students> {
  String _q = '', _sort = 'name';
  final _search = TextEditingController();
  final _stream =
      _db.collection('users').where('role', isEqualTo: 'student').snapshots();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _manage(QueryDocumentSnapshot<Map<String, dynamic>> d) async {
    final delta = TextEditingController(), note = TextEditingController();
    final meter = ((d.data()['wasteMeter'] ?? 0) as num).toDouble();
    final cs = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    final action = await showModalBottomSheet<String>(
        context: context,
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
                      Row(children: [
                        CircleAvatar(
                            radius: 26,
                            backgroundColor: cs.primaryContainer,
                            child: Text(_initialsOf('${d['name']}'),
                                style: TextStyle(
                                    color: cs.onPrimaryContainer,
                                    fontWeight: FontWeight.bold))),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Text('${d['name']}', style: t.titleLarge),
                              Text(
                                  '${d.data()['rollNo'] ?? ''}  ·  ${d['email']}',
                                  style: t.bodySmall)
                            ])),
                      ]),
                      const SizedBox(height: 16),
                      Row(children: [
                        Expanded(
                            child: Card(
                                elevation: 0,
                                color: cs.surfaceContainerLow,
                                child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(children: [
                                      const Icon(Icons.stars,
                                          color: Colors.amber),
                                      Text('${d['points']}',
                                          style: t.headlineSmall?.copyWith(
                                              fontWeight: FontWeight.bold)),
                                      const Text('points')
                                    ])))),
                        Expanded(
                            child: Card(
                                elevation: 0,
                                color: cs.surfaceContainerLow,
                                child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(children: [
                                      Icon(Icons.local_fire_department,
                                          color: _meterColor(meter)),
                                      Text('${meter.round()}%',
                                          style: t.headlineSmall?.copyWith(
                                              fontWeight: FontWeight.bold)),
                                      const Text('waste meter')
                                    ])))),
                      ]),
                      const SizedBox(height: 8),
                      Text('Adjust points', style: t.titleSmall),
                      Wrap(spacing: 8, children: [
                        for (final v in [5, 10, -5, -10])
                          ActionChip(
                              label: Text(v > 0 ? '+$v' : '$v'),
                              onPressed: () => delta.text = '$v')
                      ]),
                      const SizedBox(height: 8),
                      TextField(
                          controller: delta,
                          keyboardType: const TextInputType.numberWithOptions(
                              signed: true),
                          decoration: const InputDecoration(
                              labelText: 'Points (negative to deduct)',
                              border: OutlineInputBorder())),
                      const SizedBox(height: 8),
                      TextField(
                          controller: note,
                          decoration: const InputDecoration(
                              labelText:
                                  'Reason (required, saved in audit log)',
                              border: OutlineInputBorder())),
                      const SizedBox(height: 16),
                      Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                              onPressed: () => Navigator.pop(sc, 'photo'),
                              icon: const Icon(Icons.face_retouching_natural),
                              label: const Text('Request a new face photo'))),
                      Row(children: [
                        Expanded(
                            child: OutlinedButton.icon(
                                onPressed: () => Navigator.pop(sc, 'meter'),
                                icon: const Icon(Icons.restart_alt),
                                label: const Text('Reset meter'))),
                        const SizedBox(width: 12),
                        Expanded(
                            child: FilledButton.icon(
                                onPressed: () => Navigator.pop(sc, 'points'),
                                icon: const Icon(Icons.check),
                                label: const Text('Apply points'))),
                      ]),
                    ]))));
    if (action == null || !mounted) return;
    final n = int.tryParse(delta.text.trim());
    if (note.text.trim().isEmpty ||
        (action == 'points' && (n == null || n == 0))) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a reason and a valid number.')));
      return;
    }
    final batch = _db.batch();
    if (action == 'photo') {
      batch.delete(_db.doc('faceEnrollments/${d.id}'));
    } else {
      batch.update(
          d.reference,
          action == 'points'
              ? {'points': FieldValue.increment(n!)}
              : {'wasteMeter': 0});
    }
    batch.set(_db.collection('auditLog').doc(), {
      'adminId': FirebaseAuth.instance.currentUser!.uid,
      'studentId': d.id,
      'type': action,
      'delta': action == 'points' ? n : null,
      'note': note.text.trim(),
      'at': FieldValue.serverTimestamp()
    });
    await batch.commit();
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(action == 'points'
              ? 'Points updated'
              : action == 'photo'
                  ? 'The student will be asked for a new photo'
                  : 'Waste meter reset')));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: TextField(
              controller: _search,
              onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
              decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Search name, roll no or email',
                  filled: true,
                  contentPadding: EdgeInsets.zero,
                  suffixIcon: _q.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _search.clear();
                            setState(() => _q = '');
                          }),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(28),
                      borderSide: BorderSide.none)))),
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            const Text('Sort:  '),
            for (final e in const {
              'name': 'Name',
              'points': 'Points',
              'meter': 'Waste meter'
            }.entries)
              Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                      label: Text(e.value),
                      selected: _sort == e.key,
                      onSelected: (_) => setState(() => _sort = e.key))),
          ])),
      Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _stream,
        builder: (c, s) {
          if (!s.hasData)
            return const Center(child: CircularProgressIndicator());
          num val(QueryDocumentSnapshot<Map<String, dynamic>> d, String k) =>
              (d.data()[k] ?? 0) as num;
          final docs = s.data!.docs
              .where((d) =>
                  '${d.data()['name']} ${d.data()['rollNo']} ${d.data()['email']}'
                      .toLowerCase()
                      .contains(_q))
              .toList()
            ..sort((a, b) => _sort == 'points'
                ? val(b, 'points').compareTo(val(a, 'points'))
                : _sort == 'meter'
                    ? val(b, 'wasteMeter').compareTo(val(a, 'wasteMeter'))
                    : '${a.data()['name']}'
                        .toLowerCase()
                        .compareTo('${b.data()['name']}'.toLowerCase()));
          if (docs.isEmpty)
            return _emptyState(
                c,
                Icons.person_search,
                'No students found',
                _q.isEmpty
                    ? 'Students appear here after they sign up.'
                    : 'Try a different search.');
          return ListView.builder(
              padding: const EdgeInsets.only(top: 4, bottom: 24),
              itemCount: docs.length,
              itemBuilder: (_, i) {
                final d = docs[i], meter = val(d, 'wasteMeter').toDouble();
                return Card(
                    margin:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    elevation: 0,
                    color: cs.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    child: ListTile(
                      onTap: () => _manage(d),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                      leading: CircleAvatar(
                          backgroundColor: cs.primaryContainer,
                          child: Text(_initialsOf('${d.data()['name']}'),
                              style: TextStyle(
                                  color: cs.onPrimaryContainer,
                                  fontWeight: FontWeight.bold))),
                      title: Text('${d.data()['name']}',
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${d.data()['rollNo'] ?? d.data()['email']}'),
                            const SizedBox(height: 6),
                            Row(children: [
                              Expanded(
                                  child: ClipRRect(
                                      borderRadius: BorderRadius.circular(4),
                                      child: LinearProgressIndicator(
                                          value: (meter / 100).clamp(0, 1),
                                          minHeight: 6,
                                          color: _meterColor(meter)))),
                              const SizedBox(width: 8),
                              Text('${meter.round()}%',
                                  style:
                                      Theme.of(context).textTheme.labelSmall),
                            ]),
                          ]),
                      trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.stars,
                                color: Colors.amber, size: 20),
                            Text('${val(d, 'points')}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold))
                          ]),
                    ));
              });
        },
      )),
    ]);
  }
}

// ---------- Opt-out list: who skips which meal ----------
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
String _cap(String s) => s[0].toUpperCase() + s.substring(1);

class _OptOutPage extends StatefulWidget {
  const _OptOutPage();
  @override
  State<_OptOutPage> createState() => _OptOutPageState();
}

class _OptOutPageState extends State<_OptOutPage> {
  DateTime _date = DateTime.now().add(const Duration(days: 1));
  String _filter = 'all', _q = '';
  int? _total; // registered students, to show how many will actually eat
  final _search = TextEditingController();
  final Map<String, Map<String, dynamic>> _users = {};
  final Set<String> _requested = {};
  late Stream<QuerySnapshot<Map<String, dynamic>>> _stream = _makeStream();

  Stream<QuerySnapshot<Map<String, dynamic>>> _makeStream() => _db
      .collection('optouts')
      .where('date', isEqualTo: _day(_date))
      .snapshots();

  @override
  void initState() {
    super.initState();
    _db
        .collection('users')
        .where('role', isEqualTo: 'student')
        .count()
        .get()
        .then((r) {
      if (mounted) setState(() => _total = r.count);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadNames(Iterable<String> uids) async {
    final need = uids.where((u) => !_requested.contains(u)).toList();
    if (need.isEmpty) return;
    _requested.addAll(need);
    for (var i = 0; i < need.length; i += 30) {
      final chunk =
          need.sublist(i, i + 30 > need.length ? need.length : i + 30);
      final snap = await _db
          .collection('users')
          .where(FieldPath.documentId, whereIn: chunk)
          .get();
      for (final d in snap.docs) {
        _users[d.id] = d.data();
      }
      for (final u in chunk) {
        _users.putIfAbsent(u, () => {});
      }
    }
    if (mounted) setState(() {});
  }

  String _name(String uid) =>
      '${_users[uid]?['name'] ?? (_users.containsKey(uid) ? 'Unknown student' : 'Loading…')}';

  String _initials(String uid) {
    final parts = _name(uid)
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts[1][0] : ''))
        .toUpperCase();
  }

  bool _matches(String uid) {
    if (_q.isEmpty) return true;
    final u = _users[uid] ?? {};
    return '${u['name']} ${u['rollNo']} ${u['email']}'
        .toLowerCase()
        .contains(_q);
  }

  String _dayLabel() {
    final n = DateTime.now();
    final diff = DateTime(_date.year, _date.month, _date.day)
        .difference(DateTime(n.year, n.month, n.day))
        .inDays;
    return diff == 0
        ? 'Today'
        : diff == 1
            ? 'Tomorrow'
            : diff == -1
                ? 'Yesterday'
                : DateFormat('EEEE').format(_date);
  }

  void _setDate(DateTime d) => setState(() {
        _date = d;
        _stream = _makeStream();
        _filter = 'all';
      });

  void _shift(int days) {
    final d = _date.add(Duration(days: days));
    if (d.isBefore(DateTime.now().subtract(const Duration(days: 30))) ||
        d.isAfter(DateTime.now().add(const Duration(days: 7)))) return;
    _setDate(d);
  }

  Future<void> _pick() async {
    final d = await showDatePicker(
        context: context,
        initialDate: _date,
        firstDate: DateTime.now().subtract(const Duration(days: 30)),
        lastDate: DateTime.now().add(const Duration(days: 7)));
    if (d != null) _setDate(d);
  }

  void _details(String uid, List<String> meals) {
    final u = _users[uid] ?? {};
    final t = Theme.of(context).textTheme;
    showModalBottomSheet(
        context: context,
        showDragHandle: true,
        builder: (_) => Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                CircleAvatar(
                    radius: 32,
                    child: Text(_initials(uid),
                        style: const TextStyle(fontSize: 22))),
                const SizedBox(height: 12),
                Text(_name(uid), style: t.titleLarge),
                if (u['rollNo'] != null && '${u['rollNo']}'.isNotEmpty)
                  Text('Roll no: ${u['rollNo']}'),
                if (u['email'] != null) Text('${u['email']}'),
                const SizedBox(height: 16),
                Text('Skipping on ${DateFormat('EEE, d MMM').format(_date)}',
                    style: t.labelLarge),
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  for (final m in meals)
                    Chip(
                        avatar:
                            Icon(_mealIcon(m), size: 18, color: _mealColor(m)),
                        label: Text(_cap(m)))
                ]),
              ]),
            ));
  }

  Widget _dateBar() => Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Row(children: [
        IconButton(
            icon: const Icon(Icons.chevron_left), onPressed: () => _shift(-1)),
        Expanded(
            child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _pick,
                child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(children: [
                      Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(_dayLabel(),
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.bold)),
                            const SizedBox(width: 6),
                            const Icon(Icons.calendar_month, size: 18)
                          ]),
                      Text(DateFormat('d MMM yyyy').format(_date),
                          style: Theme.of(context).textTheme.labelSmall),
                    ])))),
        IconButton(
            icon: const Icon(Icons.chevron_right), onPressed: () => _shift(1)),
      ]));

  Widget _stat(String m, int n) {
    final sel = _filter == m,
        color = _mealColor(m),
        cs = Theme.of(context).colorScheme,
        t = Theme.of(context).textTheme;
    return Expanded(
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Material(
              color: sel ? color.withAlpha(40) : cs.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                      color: sel ? color : Colors.transparent, width: 2)),
              child: InkWell(
                customBorder: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                onTap: () => setState(() => _filter = sel ? 'all' : m),
                child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(children: [
                      Icon(_mealIcon(m), color: color),
                      const SizedBox(height: 4),
                      TweenAnimationBuilder<double>(
                          tween: Tween(end: n.toDouble()),
                          duration: const Duration(milliseconds: 500),
                          builder: (_, v, __) => Text('${v.round()}',
                              style: t.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold, color: color))),
                      Text(_cap(m), style: t.labelMedium),
                      if (_total != null)
                        Text('${_total! - n} eating',
                            style: t.labelSmall
                                ?.copyWith(color: cs.onSurfaceVariant)),
                    ])),
              ),
            )));
  }

  Widget _empty(bool none) => Center(
      child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(none ? Icons.restaurant : Icons.search_off,
                size: 64, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(none ? 'No opt-outs for this day yet' : 'No matching students',
                style: Theme.of(context).textTheme.titleMedium),
            if (none)
              const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                      'Students can opt out until the cut-off time the evening before.',
                      textAlign: TextAlign.center)),
          ])));

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Meal opt-outs')),
      body: Column(children: [
        _dateBar(),
        Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _stream,
          builder: (c, s) {
            if (!s.hasData)
              return const Center(child: CircularProgressIndicator());
            final perStudent = <String, List<String>>{};
            for (final d in s.data!.docs) {
              final meals = List<String>.from(d['meals'] ?? [])
                  .where(_mealNames.contains)
                  .toList();
              if (meals.isNotEmpty) perStudent[d['uid'] as String] = meals;
            }
            final counts = {
              for (final m in _mealNames)
                m: perStudent.values.where((l) => l.contains(m)).length
            };
            WidgetsBinding.instance
                .addPostFrameCallback((_) => _loadNames(perStudent.keys));
            final rows = perStudent.entries
                .where((e) =>
                    (_filter == 'all' || e.value.contains(_filter)) &&
                    _matches(e.key))
                .toList()
              ..sort((a, b) => _name(a.key).compareTo(_name(b.key)));
            return Column(children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: Row(children: [
                    for (final m in _mealNames) _stat(m, counts[m]!)
                  ])),
              Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                      controller: _search,
                      onChanged: (v) =>
                          setState(() => _q = v.trim().toLowerCase()),
                      decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          hintText: 'Search student or roll no',
                          filled: true,
                          contentPadding: EdgeInsets.zero,
                          suffixIcon: _q.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    _search.clear();
                                    setState(() => _q = '');
                                  }),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(28),
                              borderSide: BorderSide.none)))),
              Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                  child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                          '${rows.length} student${rows.length == 1 ? '' : 's'}${_filter == 'all' ? ' skipping a meal' : ' skipping ${_filter}'}',
                          style: Theme.of(context)
                              .textTheme
                              .labelLarge
                              ?.copyWith(color: cs.onSurfaceVariant)))),
              Expanded(
                  child: rows.isEmpty
                      ? _empty(perStudent.isEmpty)
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 24),
                          itemCount: rows.length,
                          itemBuilder: (_, i) {
                            final uid = rows[i].key,
                                meals = rows[i].value,
                                u = _users[uid];
                            return TweenAnimationBuilder<double>(
                              key: ValueKey(uid),
                              tween: Tween(begin: 0, end: 1),
                              duration: Duration(
                                  milliseconds: 250 + (i < 8 ? i * 40 : 320)),
                              builder: (_, v, child) => Opacity(
                                  opacity: v,
                                  child: Transform.translate(
                                      offset: Offset(0, 12 * (1 - v)),
                                      child: child)),
                              child: Card(
                                  margin: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 4),
                                  elevation: 0,
                                  color: cs.surfaceContainerLow,
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16)),
                                  child: ListTile(
                                    onTap: () => _details(uid, meals),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(16)),
                                    leading: CircleAvatar(
                                        backgroundColor: cs.primaryContainer,
                                        child: Text(_initials(uid),
                                            style: TextStyle(
                                                color: cs.onPrimaryContainer,
                                                fontWeight: FontWeight.bold))),
                                    title: Text(_name(uid),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600)),
                                    subtitle: Text(
                                        '${u?['rollNo'] ?? u?['email'] ?? ''}'),
                                    trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          for (final m in _mealNames)
                                            if (meals.contains(m))
                                              Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          left: 4),
                                                  child: CircleAvatar(
                                                      radius: 14,
                                                      backgroundColor:
                                                          _mealColor(m)
                                                              .withAlpha(40),
                                                      child: Icon(_mealIcon(m),
                                                          size: 16,
                                                          color:
                                                              _mealColor(m)))),
                                        ]),
                                  )),
                            );
                          },
                        )),
            ]);
          },
        )),
      ]),
    );
  }
}

// ---------- Rewards: redeem codes + catalogue ----------
class _RewardsAdmin extends StatefulWidget {
  const _RewardsAdmin();
  @override
  State<_RewardsAdmin> createState() => _RewardsAdminState();
}

class _RewardsAdminState extends State<_RewardsAdmin> {
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _fulfil() async {
    final code = _code.text.trim();
    if (code.isEmpty) return;
    setState(() => _busy = true);
    try {
      final r = await FirebaseFunctions.instance
          .httpsCallable('fulfillRedemption')
          .call({'code': code});
      if (!mounted) return;
      _code.clear();
      showDialog(
          context: context,
          builder: (_) => AlertDialog(
                  icon: const Icon(Icons.check_circle,
                      color: Colors.green, size: 44),
                  title: Text('Hand over: ${r.data['title']}'),
                  content: Text(
                      '${r.data['studentName']}  (${r.data['rollNo']})',
                      textAlign: TextAlign.center),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Done'))
                  ]));
    } on FirebaseFunctionsException catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.message ?? 'Could not verify the code.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit([QueryDocumentSnapshot<Map<String, dynamic>>? d]) async {
    final title = TextEditingController(text: '${d?.data()['title'] ?? ''}');
    final desc =
        TextEditingController(text: '${d?.data()['description'] ?? ''}');
    final cost =
        TextEditingController(text: d == null ? '' : '${d.data()['cost']}');
    final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
                title: Text(d == null ? 'Add reward' : 'Edit reward'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                      controller: title,
                      decoration: const InputDecoration(
                          labelText: 'Title (e.g. Free snack)')),
                  TextField(
                      controller: desc,
                      decoration: const InputDecoration(
                          labelText: 'Description (optional)')),
                  TextField(
                      controller: cost,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'Cost in points')),
                ]),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Save'))
                ]));
    if (ok != true) return;
    final c = int.tryParse(cost.text.trim());
    if (title.text.trim().isEmpty || c == null || c <= 0) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Enter a title and a cost above 0.')));
      return;
    }
    final data = {
      'title': title.text.trim(),
      'description': desc.text.trim(),
      'cost': c
    };
    if (d == null) {
      await _db.collection('rewards').add(
          {...data, 'active': true, 'createdAt': FieldValue.serverTimestamp()});
    } else {
      await d.reference.update(data);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Card(
          elevation: 0,
          color: cs.primaryContainer,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Redeem a code',
                        style: t.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: cs.onPrimaryContainer)),
                    Text("Enter the code on the student's phone.",
                        style: TextStyle(color: cs.onPrimaryContainer)),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(
                          child: TextField(
                              controller: _code,
                              textCapitalization: TextCapitalization.characters,
                              onSubmitted: (_) => _fulfil(),
                              decoration: const InputDecoration(
                                  hintText: 'e.g. 9F3A12BC',
                                  filled: true,
                                  border: OutlineInputBorder(
                                      borderSide: BorderSide.none)))),
                      const SizedBox(width: 8),
                      FilledButton(
                          onPressed: _busy ? null : _fulfil,
                          child: Text(_busy ? '…' : 'Verify')),
                    ]),
                  ]))),
      const SizedBox(height: 16),
      Row(children: [
        Text('Rewards catalogue',
            style: t.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        const Spacer(),
        FilledButton.tonalIcon(
            onPressed: () => _edit(),
            icon: const Icon(Icons.add),
            label: const Text('Add')),
      ]),
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _db.collection('rewards').snapshots(),
        builder: (c, s) {
          final docs = [
            ...(s.data?.docs ?? <QueryDocumentSnapshot<Map<String, dynamic>>>[])
          ]..sort((a, b) =>
              ((a['cost'] ?? 0) as num).compareTo((b['cost'] ?? 0) as num));
          if (docs.isEmpty)
            return _emptyState(c, Icons.card_giftcard, 'No rewards yet',
                'Add what students can redeem, like a snack or a fee discount.');
          return Column(children: [
            for (final d in docs)
              Card(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  elevation: 0,
                  color: cs.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  child: ListTile(
                      onTap: () => _edit(d),
                      leading: CircleAvatar(
                          backgroundColor: Colors.amber.withAlpha(50),
                          child: Icon(Icons.card_giftcard,
                              color: Colors.amber.shade800)),
                      title: Text('${d['title']}',
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                          '${d['cost']} points${'${d.data()['description'] ?? ''}'.isEmpty ? '' : ' · ${d['description']}'}'),
                      trailing: Switch(
                          value: d['active'] == true,
                          onChanged: (v) => d.reference.update({'active': v}))))
          ]);
        },
      ),
      const SizedBox(height: 8),
      Text('Switch a reward off to hide it from students. Tap one to edit it.',
          style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
    ]);
  }
}

// 3
Future<void> _logView(String mealId, [String? studentId]) =>
    _db.collection('auditLog').add({
      'adminId': FirebaseAuth.instance.currentUser!.uid,
      'type': 'viewed_evidence',
      'mealId': mealId,
      if (studentId != null) 'studentId': studentId,
      'at': FieldValue.serverTimestamp(),
    }).then((_) {}, onError: (_) {});

class _Names {
  final Map<String, String> _m = {};
  final Set<String> _req = {};
  String of(Object? id) => id == null ? '-' : _m['$id'] ?? 'Loading…';
  Future<bool> load(Iterable<Object?> ids) async {
    final need = ids
        .whereType<String>()
        .where((i) => !_req.contains(i))
        .toSet()
        .toList();
    if (need.isEmpty) return false;
    _req.addAll(need);
    for (var i = 0; i < need.length; i += 30) {
      final chunk =
          need.sublist(i, i + 30 > need.length ? need.length : i + 30);
      final snap = await _db
          .collection('users')
          .where(FieldPath.documentId, whereIn: chunk)
          .get();
      for (final d in snap.docs) {
        _m[d.id] = '${d.data()['name'] ?? 'Unknown'}';
      }
      for (final id in chunk) {
        _m.putIfAbsent(id, () => 'Unknown');
      }
    }
    return true;
  }
}

class _More extends StatelessWidget {
  const _More();
  void _open(BuildContext c, String title, Widget page) => Navigator.push(
      c,
      MaterialPageRoute(
          builder: (_) =>
              Scaffold(appBar: AppBar(title: Text(title)), body: page)));

  Widget _item(BuildContext c, IconData i, Color col, String title, String sub,
          Widget page) =>
      Card(
          margin: const EdgeInsets.symmetric(vertical: 5),
          elevation: 0,
          color: Theme.of(c).colorScheme.surfaceContainerLow,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: ListTile(
              onTap: () => _open(c, title, page),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              leading: CircleAvatar(
                  backgroundColor: col.withAlpha(40),
                  child: Icon(i, color: col)),
              title: Text(title,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(sub),
              trailing: const Icon(Icons.chevron_right)));

  @override
  Widget build(BuildContext context) =>
      ListView(padding: const EdgeInsets.all(16), children: [
        StreamBuilder<QuerySnapshot>(
            stream: _db
                .collection('incidents')
                .where('status', isEqualTo: 'pending')
                .snapshots(),
            builder: (c, s) {
              final n = s.data?.size ?? 0;
              return _item(
                  c,
                  Icons.assignment_late,
                  Colors.red,
                  'Incident reports',
                  n == 0
                      ? 'Nothing waiting for review'
                      : '$n waiting for review',
                  const _Reports());
            }),
        Builder(
            builder: (c) => _item(
                c,
                Icons.insights,
                Colors.blue,
                'Meal planning',
                'Expected diners and how much to cook',
                const _Planning())),
        Builder(
            builder: (c) => _item(
                c,
                Icons.bar_chart,
                Colors.purple,
                'Waste analytics',
                'Trends and CSV export',
                const _Analytics())),
        Builder(
            builder: (c) => _item(
                c,
                Icons.card_giftcard,
                Colors.amber.shade800,
                'Rewards',
                'Catalogue and counter redemption',
                const _RewardsAdmin())),
        Builder(
            builder: (c) => _item(c, Icons.history, Colors.teal, 'Audit log',
                'Who changed or viewed what', const _Audit())),
      ]);
}

// ---------- Meal planning (demand prediction) ----------
class _Planning extends StatefulWidget {
  const _Planning();
  @override
  State<_Planning> createState() => _PlanningState();
}

class _PlanningState extends State<_Planning> {
  static const _buffer =
      0.05; // cook 5% extra   ---------------------------------------------------->>>>>>>>>>>>>>>>>>> buffer meal
  DateTime _date = DateTime.now().add(const Duration(days: 1));
  int? _students;
  List<Map<String, dynamic>> _hist = [];
  bool _busy = false;
  late Stream<QuerySnapshot<Map<String, dynamic>>> _opt = _optStream();

  Stream<QuerySnapshot<Map<String, dynamic>>> _optStream() => _db
      .collection('optouts')
      .where('date', isEqualTo: _day(_date))
      .snapshots();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final from = _day(DateTime.now().subtract(const Duration(days: 8)));
    final r = await Future.wait([
      _db.collection('users').where('role', isEqualTo: 'student').count().get(),
      _db
          .collection('dailyStats')
          .where('day', isGreaterThanOrEqualTo: from)
          .get(),
    ]);
    if (!mounted) return;
    setState(() {
      _students = (r[0] as AggregateQuerySnapshot).count;
      _hist = (r[1] as QuerySnapshot<Map<String, dynamic>>)
          .docs
          .map((d) => d.data())
          .where((d) => d['day'] != _day(DateTime.now()))
          .toList();
    });
  }

  Future<void> _refresh() async {
    setState(() => _busy = true);
    try {
      await FirebaseFunctions.instance
          .httpsCallable('rebuildStats')
          .call({'days': 14});
      await _load();
    } on FirebaseFunctionsException catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.message ?? 'Could not refresh.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Average share of eligible students (not opted out) who were recorded eating, plus how many days it is based on.
  (double?, int) _showUp(String m) {
    var sum = 0.0, n = 0;
    for (final h in _hist) {
      final mm = (h['meals'] as Map?)?[m] as Map?;
      if (mm == null) continue;
      final elig =
              ((h['students'] ?? 0) as num) - ((mm['optedOut'] ?? 0) as num),
          served = (mm['served'] ?? 0) as num;
      if (elig <= 0 || served == 0) continue;
      sum += (served / elig).clamp(0.0, 1.0).toDouble();
      n++;
    }
    return (n == 0 ? null : sum / n, n);
  }

  double _avgWaste(String m) {
    var w = 0.0, c = 0.0;
    for (final h in _hist) {
      final mm = (h['meals'] as Map?)?[m] as Map?;
      if (mm == null) continue;
      final served = ((mm['served'] ?? 0) as num).toDouble();
      w += ((mm['avgWaste'] ?? 0) as num).toDouble() * served;
      c += served;
    }
    return c == 0 ? 0 : w / c;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme,
        t = Theme.of(context).textTheme,
        today = DateTime.now();
    return ListView(padding: const EdgeInsets.all(16), children: [
      Wrap(spacing: 8, children: [
        for (var i = 1; i <= 3; i++)
          ChoiceChip(
              label: Text(i == 1
                  ? 'Tomorrow'
                  : DateFormat('EEE, d MMM')
                      .format(today.add(Duration(days: i)))),
              selected: _day(_date) == _day(today.add(Duration(days: i))),
              onSelected: (_) => setState(() {
                    _date = today.add(Duration(days: i));
                    _opt = _optStream();
                  }))
      ]),
      const SizedBox(height: 8),
      Card(
          elevation: 0,
          color: cs.secondaryContainer,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Icon(Icons.people, color: cs.onSecondaryContainer),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(
                        '${_students ?? '-'} registered students · ${_hist.length} day${_hist.length == 1 ? '' : 's'} of history',
                        style: TextStyle(color: cs.onSecondaryContainer))),
                TextButton.icon(
                    onPressed: _busy ? null : _refresh,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: Text(_busy ? '…' : 'Refresh stats')),
              ]))),
      const SizedBox(height: 8),
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _opt,
        builder: (c, s) {
          final out = {for (final m in _mealNames) m: <String>{}};

          for (final d in s.data?.docs ??
              <QueryDocumentSnapshot<Map<String, dynamic>>>[]) {
            final uid = d.data()['uid'] as String?;

            if (uid == null || uid.isEmpty) continue;

            for (final m in List<String>.from(d.data()['meals'] ?? [])) {
              if (out.containsKey(m)) {
                out[m]!.add(uid);
              }
            }
          }
          return Column(children: [
            for (final m in _mealNames)
              Builder(builder: (_) {
                final total = _students ?? 0,
                    optedOut = out[m]!.length,
                    elig = (total - optedOut).clamp(0, total);
                final (rate, days) = _showUp(m);
                final expected = rate == null ? elig : (elig * rate).round(),
                    cook = (expected * (1 + _buffer)).ceil(),
                    waste = _avgWaste(m);
                return Card(
                    margin: const EdgeInsets.symmetric(vertical: 5),
                    elevation: 0,
                    color: cs.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20)),
                    child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                CircleAvatar(
                                    backgroundColor:
                                        _mealColor(m).withAlpha(40),
                                    child: Icon(_mealIcon(m),
                                        color: _mealColor(m))),
                                const SizedBox(width: 12),
                                Expanded(
                                    child: Text(_cap(m),
                                        style: t.titleMedium?.copyWith(
                                            fontWeight: FontWeight.bold))),
                                Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text('Cook for', style: t.labelSmall),
                                      Text('~$cook',
                                          style: t.headlineMedium?.copyWith(
                                              fontWeight: FontWeight.bold,
                                              color: _mealColor(m)))
                                    ]),
                              ]),
                              const SizedBox(height: 8),
                              Text(
                                  '$total students − $optedOut opted out = $elig eligible'
                                  '${rate == null ? '' : '\nUsually ${(rate * 100).round()}% of them eat (last $days days) → about $expected diners'}',
                                  style: t.bodyMedium),
                              if (rate == null)
                                Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text('No history yet',
                                        style: t.bodySmall?.copyWith(
                                            color: cs.onSurfaceVariant))),
                              if (waste >= 30)
                                Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                        'Waste has averaged ${waste.round()}%: consider serving a little less.',
                                        style: t.bodySmall?.copyWith(
                                            color: Colors.orange.shade800))),
                            ])));
              })
          ]);
        },
      ),
      Text(
          'Plates recorded by the Pi count as diners, so students the camera misses make the show-up rate look lower than it is. Treat this as a guide, not an exact count.',
          style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
    ]);
  }
}

// ---------- Waste analytics + CSV ----------
class _Analytics extends StatefulWidget {
  const _Analytics();
  @override
  State<_Analytics> createState() => _AnalyticsState();
}

class _AnalyticsState extends State<_Analytics> {
  int _days = 14;
  bool _loading = true, _busy = false;
  List<Map<String, dynamic>> _docs = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final from = _day(DateTime.now().subtract(Duration(days: _days - 1)));
    final snap = await _db
        .collection('dailyStats')
        .where('day', isGreaterThanOrEqualTo: from)
        .get();
    final docs = snap.docs.map((d) => d.data()).toList()
      ..sort((a, b) => '${a['day']}'.compareTo('${b['day']}'));
    if (mounted)
      setState(() {
        _docs = docs;
        _loading = false;
      });
  }

  Future<void> _refresh() async {
    setState(() => _busy = true);
    try {
      await FirebaseFunctions.instance
          .httpsCallable('rebuildStats')
          .call({'days': _days});
      await _load();
    } on FirebaseFunctionsException catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.message ?? 'Could not refresh.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map _meal(Map<String, dynamic> d, String m) =>
      ((d['meals'] as Map?)?[m] as Map?) ?? {};

  String _csv() {
    final b = StringBuffer(
        'date,meal,students,opted_out,plates_recorded,avg_waste_pct,low,moderate,high\n');
    for (final d in _docs) {
      for (final m in _mealNames) {
        final x = _meal(d, m);
        b.writeln(
            '${d['day']},$m,${d['students']},${x['optedOut'] ?? 0},${x['served'] ?? 0},${x['avgWaste'] ?? 0},${x['low'] ?? 0},${x['moderate'] ?? 0},${x['high'] ?? 0}');
      }
    }
    return b.toString();
  }

  Widget _bars(List<double> v, List<String> l, Color color) => SizedBox(
      height: 150,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < v.length; i++)
          Expanded(
              child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                            v[i] == 0 || v.length > 14 ? '' : '${v[i].round()}',
                            style: const TextStyle(fontSize: 9)),
                        Flexible(
                            child: FractionallySizedBox(
                                heightFactor:
                                    (v[i] / 100).clamp(0.02, 1.0).toDouble(),
                                child: Container(
                                    decoration: BoxDecoration(
                                        color: color,
                                        borderRadius:
                                            BorderRadius.circular(4))))),
                        const SizedBox(height: 4),
                        Text(i % (v.length > 14 ? 5 : 1) == 0 ? l[i] : '',
                            style: const TextStyle(fontSize: 9)),
                      ])))
      ]));

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    var plates = 0.0, wasteSum = 0.0, high = 0.0, opted = 0.0;
    final perMeal = {
      for (final m in _mealNames) m: [0.0, 0.0]
    }; // [waste*plates, plates]
    final dayAvg = <double>[], dayLabel = <String>[];
    for (final d in _docs) {
      var dw = 0.0, dp = 0.0;
      for (final m in _mealNames) {
        final x = _meal(d, m),
            served = ((x['served'] ?? 0) as num).toDouble(),
            avg = ((x['avgWaste'] ?? 0) as num).toDouble();
        dw += avg * served;
        dp += served;
        high += ((x['high'] ?? 0) as num).toDouble();
        opted += ((x['optedOut'] ?? 0) as num).toDouble();
        perMeal[m]![0] += avg * served;
        perMeal[m]![1] += served;
      }
      plates += dp;
      wasteSum += dw;
      dayAvg.add(dp == 0 ? 0 : dw / dp);
      dayLabel.add('${'${d['day']}'.substring(8)}');
    }
    Widget tile(IconData i, Color c, String v, String l) => Expanded(
        child: Card(
            elevation: 0,
            color: c.withAlpha(30),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(i, color: c, size: 20),
                      const SizedBox(height: 6),
                      Text(v,
                          style: t.titleLarge
                              ?.copyWith(fontWeight: FontWeight.bold)),
                      Text(l, style: t.labelSmall)
                    ]))));
    return ListView(padding: const EdgeInsets.all(16), children: [
      Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final n in [7, 14, 30])
              ChoiceChip(
                  label: Text('Last $n days'),
                  selected: _days == n,
                  onSelected: (_) {
                    setState(() => _days = n);
                    _load();
                  }),
          ]),
      const SizedBox(height: 8),
      Row(children: [
        OutlinedButton.icon(
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
            label: Text(_busy ? 'Refreshing…' : 'Refresh stats')),
        const SizedBox(width: 8),
        FilledButton.icon(
            onPressed: _docs.isEmpty
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(text: _csv()));
                    if (context.mounted)
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text(
                              'CSV copied. Paste it into Excel or Google Sheets.')));
                  },
            icon: const Icon(Icons.copy),
            label: const Text('Copy CSV')),
      ]),
      const SizedBox(height: 12),
      if (_loading)
        const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()))
      else if (_docs.isEmpty)
        _emptyState(context, Icons.bar_chart, 'No statistics yet',
            'Tap "Refresh stats" once the Pi has recorded some meals.')
      else ...[
        Row(children: [
          tile(Icons.restaurant, Colors.blue, '${plates.round()}',
              'plates recorded'),
          tile(
              Icons.delete_outline,
              Colors.orange,
              plates == 0 ? '-' : '${(wasteSum / plates).round()}%',
              'average waste'),
          tile(Icons.warning_amber, Colors.red, '${high.round()}',
              'high-waste plates'),
        ]),
        const SizedBox(height: 12),
        Text('Average waste per day (%)',
            style: t.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        _bars(dayAvg, dayLabel, cs.primary),
        const SizedBox(height: 16),
        Text('Average waste by meal (%)',
            style: t.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        for (final m in _mealNames)
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                SizedBox(width: 84, child: Text(_cap(m))),
                Expanded(
                    child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                            minHeight: 14,
                            color: _mealColor(m),
                            value: perMeal[m]![1] == 0
                                ? 0
                                : (perMeal[m]![0] / perMeal[m]![1] / 100)
                                    .clamp(0.0, 1.0)
                                    .toDouble()))),
                const SizedBox(width: 8),
                Text(perMeal[m]![1] == 0
                    ? '-'
                    : '${(perMeal[m]![0] / perMeal[m]![1]).round()}%'),
              ])),
        const SizedBox(height: 12),
        Text('${opted.round()} meal opt-outs in this period.',
            style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
      ],
    ]);
  }
}

// ---------- Incident reports (approval before sharing) ----------
class _Reports extends StatefulWidget {
  const _Reports();
  @override
  State<_Reports> createState() => _ReportsState();
}

class _ReportsState extends State<_Reports> {
  bool _pending = true;
  final _pendingS = _db
      .collection('incidents')
      .where('status', isEqualTo: 'pending')
      .snapshots();
  final _historyS = _db
      .collection('incidents')
      .where('status', whereIn: ['sent', 'dismissed', 'sending']).snapshots();

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                          value: true,
                          label: Text('To review'),
                          icon: Icon(Icons.assignment_late)),
                      ButtonSegment(
                          value: false,
                          label: Text('History'),
                          icon: Icon(Icons.history))
                    ],
                    selected: {
                      _pending
                    },
                    onSelectionChanged: (s) =>
                        setState(() => _pending = s.first)))),
        Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _pending ? _pendingS : _historyS,
          builder: (c, s) {
            if (!s.hasData)
              return const Center(child: CircularProgressIndicator());
            final now = DateTime.now().millisecondsSinceEpoch;
            int ts(QueryDocumentSnapshot<Map<String, dynamic>> d) =>
                (d.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ??
                now;
            final docs = [...s.data!.docs]
              ..sort((a, b) => ts(b).compareTo(ts(a)));
            if (docs.isEmpty)
              return _pending
                  ? _emptyState(c, Icons.verified, 'Nothing to review',
                      'A report appears here when a student\'s Waste Meter crosses the limit.')
                  : _emptyState(c, Icons.history, 'No past reports');
            return ListView.builder(
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: docs.length,
                itemBuilder: (_, i) =>
                    _IncidentCard(docs[i], key: ValueKey(docs[i].id)));
          },
        )),
      ]);
}

class _IncidentCard extends StatelessWidget {
  final QueryDocumentSnapshot<Map<String, dynamic>> doc;
  const _IncidentCard(this.doc, {super.key});

  Future<void> _photos(BuildContext c) async {
    final d = doc.data();
    final ev = (await _db.doc('evidence/${d['mealId']}').get()).data();
    final photos = (ev?['photos'] as List?)?.cast<String>() ?? [];
    if (!c.mounted) return;
    if (photos.isEmpty) {
      ScaffoldMessenger.of(c).showSnackBar(const SnackBar(
          content:
              Text('No photos available (they are deleted after 4 days).')));
      return;
    }
    _logView('${d['mealId']}', '${d['studentId']}');
    showDialog(
        context: c,
        builder: (_) => _PhotoDialog(
            photos: photos,
            info: '${d['studentName']} · ${d['wastePct']}% waste'));
  }

  Future<void> _history(BuildContext c) async {
    final snap = await _db
        .collection('meals')
        .where('studentId', isEqualTo: doc.data()['studentId'])
        .get();
    final docs = [...snap.docs]..sort(
        (a, b) => (b['date'] as Timestamp).compareTo(a['date'] as Timestamp));
    if (!c.mounted) return;
    showModalBottomSheet(
        context: c,
        showDragHandle: true,
        builder: (_) => ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  Text('Recent meals of ${doc.data()['studentName']}',
                      style: Theme.of(c).textTheme.titleMedium),
                  for (final m in docs.take(8))
                    ListTile(
                        dense: true,
                        leading: Icon(_mealIcon('${m['meal']}'),
                            color: _mealColor('${m['meal']}')),
                        title: Text(
                            '${_cap('${m['meal']}')} · ${DateFormat('EEE, d MMM').format((m['date'] as Timestamp).toDate())}'),
                        trailing: Text('${m['wastePct']}% (${m['category']})')),
                ]));
  }

  Future<void> _dismiss(BuildContext c) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
        context: c,
        builder: (_) => AlertDialog(
                title: const Text('Dismiss this report?'),
                content: TextField(
                    controller: note,
                    decoration:
                        const InputDecoration(labelText: 'Reason (required)')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Dismiss'))
                ]));
    if (ok != true || !c.mounted) return;
    if (note.text.trim().isEmpty) {
      ScaffoldMessenger.of(c)
          .showSnackBar(const SnackBar(content: Text('Please give a reason.')));
      return;
    }
    final uid = FirebaseAuth.instance.currentUser!.uid;
    await doc.reference.update({
      'status': 'dismissed',
      'note': note.text.trim(),
      'decidedBy': uid,
      'decidedAt': FieldValue.serverTimestamp()
    });
    await _db.collection('auditLog').add({
      'adminId': uid,
      'studentId': doc.data()['studentId'],
      'type': 'report_dismissed',
      'note': note.text.trim(),
      'at': FieldValue.serverTimestamp()
    });
  }

  Future<void> _send(BuildContext c) async {
    final ok = await showDialog<bool>(
        context: c,
        builder: (_) => AlertDialog(
                title: const Text('Approve and send?'),
                content: const Text(
                    'This emails the report with the plate photos to the management and caretaker, and to the student\'s family if they gave consent. The student\'s Waste Meter then resets to 0.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Send report'))
                ]));
    if (ok != true || !c.mounted) return;
    try {
      final r = await FirebaseFunctions.instance
          .httpsCallable('sendIncidentReport')
          .call({'incidentId': doc.id});
      if (c.mounted)
        ScaffoldMessenger.of(c).showSnackBar(SnackBar(
            content: Text(
                'Report sent to ${r.data['staff']} staff address(es)${r.data['family'] == true ? ' and the family contact' : ''}.')));
    } on FirebaseFunctionsException catch (e) {
      if (c.mounted)
        ScaffoldMessenger.of(c).showSnackBar(SnackBar(
            content: Text(e.message ?? 'Could not send the report.'),
            duration: const Duration(seconds: 6)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme,
        d = doc.data(),
        status = '${d['status']}';
    final name = '${d['studentName']}';
    return Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        elevation: 0,
        color: cs.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                CircleAvatar(
                    backgroundColor: cs.primaryContainer,
                    child: Text(name.isEmpty ? '?' : name[0].toUpperCase(),
                        style: TextStyle(
                            color: cs.onPrimaryContainer,
                            fontWeight: FontWeight.bold))),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(name,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(
                          '${d['rollNo']} · flagged ${_ago(d['createdAt'] as Timestamp?)}',
                          style: Theme.of(context).textTheme.bodySmall)
                    ])),
                Chip(
                    visualDensity: VisualDensity.compact,
                    side: BorderSide.none,
                    backgroundColor: Colors.red.withAlpha(40),
                    label: Text('Meter ${d['meter']}%',
                        style: const TextStyle(
                            color: Colors.red, fontWeight: FontWeight.bold))),
              ]),
              const SizedBox(height: 10),
              if (status == 'pending')
                Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                          onPressed: () => _photos(context),
                          icon: const Icon(Icons.photo_library_outlined),
                          label: const Text('Photos')),
                      OutlinedButton.icon(
                          onPressed: () => _history(context),
                          icon: const Icon(Icons.list_alt),
                          label: const Text('Meals')),
                      TextButton(
                          onPressed: () => _dismiss(context),
                          child: const Text('Dismiss')),
                      FilledButton.icon(
                          onPressed: () => _send(context),
                          icon: const Icon(Icons.send),
                          label: const Text('Approve & send')),
                    ])
              else
                Row(children: [
                  Chip(
                      avatar: Icon(
                          status == 'sent'
                              ? Icons.mark_email_read
                              : status == 'sending'
                                  ? Icons.hourglass_top
                                  : Icons.block,
                          size: 18),
                      label: Text(_cap(status))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(
                          status == 'sent'
                              ? 'Staff: ${d['sentToStaff'] ?? 0}${d['sentToFamily'] == true ? ' + family' : ''}'
                              : '${d['note'] ?? ''}',
                          overflow: TextOverflow.ellipsis)),
                ]),
            ])));
  }
}

// ---------- Audit log ----------
class _Audit extends StatefulWidget {
  const _Audit();
  @override
  State<_Audit> createState() => _AuditState();
}

class _AuditState extends State<_Audit> {
  String _f = 'all';
  final _names = _Names();
  final _stream = _db
      .collection('auditLog')
      .orderBy('at', descending: true)
      .limit(100)
      .snapshots();

  (IconData, Color, String) _describe(Map<String, dynamic> a) {
    final admin = _names.of(a['adminId']), stu = _names.of(a['studentId']);
    switch (a['type']) {
      case 'points':
        final dl = (a['delta'] ?? 0) as num;
        return (
          Icons.stars,
          Colors.amber.shade800,
          '$admin ${dl >= 0 ? 'added' : 'removed'} ${dl.abs()} points ${dl >= 0 ? 'to' : 'from'} $stu'
        );
      case 'meter':
        return (
          Icons.restart_alt,
          Colors.orange,
          '$admin reset the Waste Meter of $stu'
        );
      case 'viewed_evidence':
        return (
          Icons.visibility,
          Colors.blue,
          '$admin viewed evidence photos${a['studentId'] == null ? '' : ' of $stu'}'
        );
      case 'report_sent':
        return (
          Icons.mark_email_read,
          Colors.red,
          '$admin sent a waste report about $stu'
        );
      case 'report_dismissed':
        return (
          Icons.block,
          Colors.grey,
          '$admin dismissed a report about $stu'
        );
      case 'photo':
        return (
          Icons.face_retouching_natural,
          Colors.indigo,
          '$admin asked $stu to retake the face photo'
        );
      default:
        return (Icons.info_outline, Colors.grey, '${a['type']}');
    }
  }

  bool _match(Map<String, dynamic> a) =>
      _f == 'all' ||
      (_f == 'points' && (a['type'] == 'points' || a['type'] == 'meter')) ||
      (_f == 'evidence' && a['type'] == 'viewed_evidence') ||
      (_f == 'reports' && '${a['type']}'.startsWith('report'));

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Wrap(spacing: 8, children: [
              for (final e in const {
                'all': 'All',
                'points': 'Points & meter',
                'evidence': 'Evidence views',
                'reports': 'Reports'
              }.entries)
                ChoiceChip(
                    label: Text(e.value),
                    selected: _f == e.key,
                    onSelected: (_) => setState(() => _f = e.key)),
            ])),
        Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _stream,
          builder: (c, s) {
            if (!s.hasData)
              return const Center(child: CircularProgressIndicator());
            final all = s.data!.docs.map((d) => d.data()).toList();
            _names
                .load(all.expand((a) => [a['adminId'], a['studentId']]))
                .then((changed) {
              if (changed && mounted) setState(() {});
            });
            final rows = all.where(_match).toList();
            if (rows.isEmpty)
              return _emptyState(c, Icons.history, 'Nothing logged yet');
            return ListView.builder(
                padding: const EdgeInsets.only(top: 8, bottom: 24),
                itemCount: rows.length,
                itemBuilder: (_, i) {
                  final a = rows[i];
                  final (icon, color, text) = _describe(a);
                  final note = '${a['note'] ?? ''}';
                  return ListTile(
                      leading: CircleAvatar(
                          backgroundColor: color.withAlpha(40),
                          child: Icon(icon, color: color, size: 20)),
                      title: Text(text),
                      subtitle: Text(
                          '${note.isEmpty ? '' : '$note · '}${DateFormat('d MMM, h:mm a').format((a['at'] as Timestamp?)?.toDate() ?? DateTime.now())}'));
                });
          },
        )),
      ]);
}
