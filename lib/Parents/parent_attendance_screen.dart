import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'parent_home_screen.dart' show ParentColors, ParentPageBackground;
import 'parent_leave_screen.dart';

const green = Color(0xFF22A06B);
const amber = Color(0xFFE6A100);
const violet = Color(0xFF7E62C9);

Widget _monthArrow(IconData icon, VoidCallback? onTap) => Container(
  width: 38, height: 38,
  decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle,
      border: Border.all(color: ParentColors.border)),
  child: IconButton(onPressed: onTap, icon: Icon(icon, size: 20), color: ParentColors.dark),
);

Widget _summaryPill(String text, Color dot) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
  decoration: BoxDecoration(color: Colors.white.withOpacity(.18), borderRadius: BorderRadius.circular(20)),
  child: Row(mainAxisSize: MainAxisSize.min, children: [
    Container(width: 7, height: 7, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
    const SizedBox(width: 5),
    Text(text, style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700)),
  ]),
);

BoxDecoration box([Color color = Colors.white]) => BoxDecoration(
    color: color,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: ParentColors.border));

/// Back button + title असलेला सामान्य page (तिन्ही screens साठी).
Widget parentPage(BuildContext context, String title, String sub, List<Widget> children) =>
    ParentPageBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
              child: Row(children: [
                Material(
                  color: Colors.white,
                  shape: const CircleBorder(),
                  child: IconButton(
                    tooltip: 'Back',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.chevron_left, color: ParentColors.dark, size: 27),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontSize: 20, height: 1.1,
                      fontWeight: FontWeight.w900, color: ParentColors.dark)),
                  const SizedBox(height: 4),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: ParentColors.muted)),
                ])),
              ]),
            ),
            Expanded(child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
              children: children,
            )),
          ]),
        ),
      ),
    );

class ParentAttendanceScreen extends StatefulWidget {
  const ParentAttendanceScreen({super.key});
  @override
  State<ParentAttendanceScreen> createState() => _State();
}

class _State extends State<ParentAttendanceScreen> {
  final child = AppState.instance.child;
  late final records = FirebaseFirestore.instance
      .collection('attendance')
      .where('studentId', isEqualTo: child.id)
      .snapshots();
  late final leaves = leaveStream(child.id);
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  String filter = '';

  static const names = {'P': 'Present', 'L': 'Late', 'A': 'Absent'};
  static const colors = {'P': green, 'L': amber, 'A': ParentColors.danger};

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: records,
    builder: (context, att) => StreamBuilder(
      stream: leaves,
      builder: (context, lv) => parentPage(
          context,
          'Attendance',
          '${child.name} · ${child.className}',
          // Attendance न आला तरच पूर्ण error दाखवतो (खरं कारण खाली छापतो).
          // फक्त 'leaves' वाचता आले नाहीत तर attendance तरी दाखवतो.
          att.hasError
              ? [
            const Text('Could not load attendance. Check internet / Firestore rules.'),
            const SizedBox(height: 8),
            Text('${att.error}',
                style: const TextStyle(fontSize: 11, color: ParentColors.muted)),
          ]
              : !att.hasData || (!lv.hasData && !lv.hasError)
              ? [const Center(child: CircularProgressIndicator())]
              : [
            if (lv.hasError)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                    'Leave records could not be loaded (check Firestore rules for "leaves").',
                    style: const TextStyle(fontSize: 11, color: ParentColors.muted)),
              ),
            ...body(att.data!, lv.hasError ? <Leave>[] : leaveList(lv.data!)),
          ]),
    ),
  );

  List<Widget> body(QuerySnapshot<Map<String, dynamic>> snap, List<Leave> allLeaves) {
    final all = {
      for (final d in snap.docs) '${d.data()['day']}': '${d.data()['status']}'
    };
    final prefix = AppState.dayKey(month).substring(0, 7);
    final days = all.keys.where((k) => k.startsWith(prefix)).toList()
      ..sort((a, b) => b.compareTo(a));
    int count(String s) => days.where((d) => all[d] == s).length;
    int pct(Iterable<String> v) =>
        v.isEmpty ? 0 : (v.where((s) => s != 'A').length * 100 / v.length).round();
    final sorted = all.keys.toList()..sort((a, b) => b.compareTo(a));
    final streak = sorted.takeWhile((d) => all[d] != 'A').length;
    final monthPct = pct(days.map((d) => all[d]!));

    final holidays = AppState.instance.events
        .where((e) => e.category == 'Holiday')
        .map((e) => AppState.dayKey(e.date))
        .toSet();
    final approved = allLeaves.where((l) => l.status == 'approved').toList();
    final monthLeaves = allLeaves
        .where((l) => l.from.year == month.year && l.from.month == month.month)
        .toList();
    final now = DateTime.now();
    final length = DateTime(month.year, month.month + 1, 0).day;

    Widget cell(int n) {
      final date = DateTime(month.year, month.month, n);
      final k = AppState.dayKey(date);
      // Tab निवडला असेल (Present / Late / Absent) तर calendar वर फक्त तेच दिवस रंगतात.
      final leave = filter.isEmpty && approved.any((l) => l.covers(date));
      final fill = filter.isNotEmpty
          ? (all[k] == filter ? colors[filter] : null)
          : holidays.contains(k)
          ? violet
          : leave
          ? const Color(0xFFDCEEFC)
          : colors[all[k]];
      return Container(
        margin: const EdgeInsets.all(3),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: k == AppState.dayKey(now) ? ParentColors.dark : ParentColors.border,
              width: k == AppState.dayKey(now) ? 2 : 1),
        ),
        child: Text('$n',
            style: TextStyle(
                fontWeight: FontWeight.w800,
                color: fill != null && !leave
                    ? Colors.white
                    : date.isAfter(now) || date.weekday > 5
                    ? ParentColors.muted
                    : ParentColors.dark)),
      );
    }

    Widget stat(String value, String label, IconData icon) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16),
            border: Border.all(color: ParentColors.border)),
        child: Row(children: [
          Container(width: 38, height: 38, decoration: BoxDecoration(
              color: ParentColors.tint, borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: ParentColors.primary, size: 20)),
          const SizedBox(width: 8),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: ParentColors.dark)),
            Text(label, maxLines: 2, style: const TextStyle(fontSize: 9, color: ParentColors.muted)),
          ])),
        ]),
      ),
    );

    void shift(int by) => setState(() => month = DateTime(month.year, month.month + by));

    return [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        _monthArrow(Icons.chevron_left, () => shift(-1)),
        Text('${AppState.monthName(month.month)} ${month.year}',
            style: const TextStyle(fontSize: 14, color: ParentColors.dark, fontWeight: FontWeight.w900)),
        _monthArrow(Icons.chevron_right,
            month.isBefore(DateTime(now.year, now.month)) ? () => shift(1) : null),
      ]),
      Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF258FD5), Color(0xFF55B8E9)]),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [BoxShadow(color: ParentColors.primary.withOpacity(.15), blurRadius: 14, offset: const Offset(0, 6))],
        ),
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Container(width: 66, height: 66, padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
              child: Center(child: Text('$monthPct%', style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13)))),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('This month · ${days.length} school day${days.length == 1 ? '' : 's'}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(height: 9),
            Wrap(spacing: 6, runSpacing: 6, children: [
              _summaryPill('${count('P')} Present', green),
              _summaryPill('${count('L')} Late', amber),
              _summaryPill('${count('A')} Absent', ParentColors.danger),
            ]),
          ])),
        ]),
      ),
      const SizedBox(height: 10),
      Row(children: [
        stat('${pct(all.values)}%', 'Overall attendance', Icons.insights),
        const SizedBox(width: 10),
        stat('$streak days', 'Attendance streak', Icons.local_fire_department),
      ]),
      const SizedBox(height: 10),
      Container(
        decoration: box(),
        padding: const EdgeInsets.all(8),
        child: GridView.count(
          crossAxisCount: 7,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final d in ['M', 'T', 'W', 'T', 'F', 'S', 'S']) Center(child: Text(d)),
            for (var i = 1; i < month.weekday; i++) const SizedBox(),
            for (var n = 1; n <= length; n++) cell(n),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 14, children: [
        for (final e in const {
          'Present': green,
          'Late': amber,
          'Absent': ParentColors.danger,
          'Holiday': violet,
          'Leave': Color(0xFFBFDFF7),
        }.entries)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.square_rounded, size: 14, color: e.value),
            Text(' ${e.key}', style: const TextStyle(fontSize: 11)),
          ]),
      ]),
      if (monthLeaves.isNotEmpty) ...[
        const Padding(
            padding: EdgeInsets.only(top: 16, bottom: 8),
            child: Text('Leave this month', style: TextStyle(fontWeight: FontWeight.w900))),
        for (final l in monthLeaves) leaveCard(l),
      ],
      const Padding(
          padding: EdgeInsets.only(top: 16, bottom: 8),
          child: Text('Daily record', style: TextStyle(fontWeight: FontWeight.w900))),
      // चारही tabs एका ओळीत.
      Row(children: [
        for (final f in ['', 'P', 'L', 'A'])
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: f == 'A' ? 0 : 6),
              child: ChoiceChip(
                showCheckmark: false,
                padding: const EdgeInsets.symmetric(horizontal: 2),
                labelPadding: EdgeInsets.zero,
                label: SizedBox(
                  width: double.infinity,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(f.isEmpty ? 'All · ${days.length}' : '${names[f]} · ${count(f)}'),
                  ),
                ),
                selected: filter == f,
                onSelected: (_) => setState(() => filter = f),
              ),
            ),
          ),
      ]),
      const SizedBox(height: 12),
      Container(
        decoration: box(ParentColors.tint),
        child: ListTile(
          leading: const Icon(Icons.event_busy, color: ParentColors.primary),
          title: const Text('Apply for leave'),
          subtitle: const Text('Child will be absent? Let the teacher know in advance.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(
              context, MaterialPageRoute(builder: (_) => const ParentLeaveScreen())),
        ),
      ),
    ];
  }
}