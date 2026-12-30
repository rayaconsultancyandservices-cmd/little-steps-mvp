import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../widgets/page_app_bar.dart';

/// classes/{classId}/leaves  (Parent app इथेच leave save करतो).
CollectionReference<Map<String, dynamic>> teacherLeavesRef() =>
    FirebaseFirestore.instance
        .collection('classes')
        .doc(AppState.instance.classId)
        .collection('leaves');

/// Teacher: स्वतःच्या class चे leave applications पाहून Approve / Reject करणे.
class LeaveRequestsScreen extends StatefulWidget {
  const LeaveRequestsScreen({super.key});

  @override
  State<LeaveRequestsScreen> createState() => _LeaveRequestsScreenState();
}

class _LeaveRequestsScreenState extends State<LeaveRequestsScreen> {
  static const Color _primary = Color(0xFF168C80);
  static const Color _dark = Color(0xFF24313D);
  static const Color _muted = Color(0xFF7B8794);
  static const Color _danger = Color(0xFFE5484D);
  static const Color _amber = Color(0xFFD18B37);

  static const Map<String, String> _tabs = {
    '': 'All',
    'pending': 'Pending',
    'approved': 'Approved',
    'declined': 'Rejected',
  };

  final _stream = teacherLeavesRef().snapshots();
  String _filter = ''; // सुरुवातीला All

  DateTime _date(dynamic v) => v is Timestamp ? v.toDate() : DateTime.now();

  @override
  void initState() {
    super.initState();
    _markOldApprovals();
  }

  /// Leave च्या प्रत्येक दिवशी (रविवार सोडून) विद्यार्थ्याची Absent नोंद.
  void _addAbsentDays(
      WriteBatch batch,
      Map<String, dynamic> leave, {
        DateTime? notBefore,
      }) {
    final studentId = (leave['studentId'] ?? '') as String;
    final from = leave['from'];
    if (studentId.isEmpty || from is! Timestamp) return;

    final first = DateUtils.dateOnly(from.toDate());
    final last = DateUtils.dateOnly(
      leave['to'] is Timestamp ? _date(leave['to']) : from.toDate(),
    );
    final reason = '${leave['reason'] ?? ''}'.trim();

    for (var day = first;
    !day.isAfter(last);
    day = DateTime(day.year, day.month, day.day + 1)) {
      if (day.weekday == DateTime.sunday) continue;
      if (notBefore != null && day.isBefore(notBefore)) continue;
      final key = AppState.dayKey(day);
      batch.set(
        FirebaseFirestore.instance
            .collection('attendance')
            .doc('${key}_$studentId'),
        {
          'classId': AppState.instance.classId,
          'studentId': studentId,
          'day': key,
          'week': AppState.weekKey(day),
          'status': 'A',
          'reason': reason.isEmpty ? 'On leave' : 'On leave: $reason',
          'source': 'leave',
          'savedBy': AppState.instance.uid,
          'savedAt': Timestamp.now(),
        },
      );
    }
  }

  /// हा बदल होण्याआधी approve झालेल्या, अजून न संपलेल्या leaves.
  Future<void> _markOldApprovals() async {
    try {
      final today = DateUtils.dateOnly(DateTime.now());
      final approved = await teacherLeavesRef()
          .where('status', isEqualTo: 'approved')
          .get();
      for (final doc in approved.docs) {
        final leave = doc.data();
        if (leave['attendanceMarked'] == true) continue;
        if (_date(leave['to']).isBefore(today)) continue;
        final batch = FirebaseFirestore.instance.batch();
        _addAbsentDays(batch, leave, notBefore: today);
        batch.update(doc.reference, {'attendanceMarked': true});
        await batch.commit();
      }
    } catch (e) {
      debugPrint('Could not mark old leaves: $e');
    }
  }

  Future<void> _decide(
      QueryDocumentSnapshot<Map<String, dynamic>> doc, String status) async {
    final name = '${doc.data()['studentName'] ?? 'this student'}';
    final action = status == 'approved' ? 'Approve' : 'Reject';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$action leave?'),
        content: Text('$action the leave application of $name?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      // Approve आणि Absent नोंदी एकाच वेळी save होतात (सर्व किंवा काहीच नाही).
      final batch = FirebaseFirestore.instance.batch();
      batch.update(doc.reference, {
        'status': status,
        'reviewedBy': AppState.instance.uid,
        // Parent app मध्ये "Approved by ..." दाखवण्यासाठी.
        'reviewedByName': AppState.instance.teacherName,
        'reviewedAt': Timestamp.now(),
        if (status == 'approved') 'attendanceMarked': true,
      });
      if (status == 'approved') _addAbsentDays(batch, doc.data());
      await batch.commit();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not save: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (context, snap) {
        final all = [...?snap.data?.docs]
          ..sort((a, b) => _date(b.data()['createdAt'])
              .compareTo(_date(a.data()['createdAt'])));
        int count(String key) => all
            .where((d) => key.isEmpty || d.data()['status'] == key)
            .length;

        return Scaffold(
          backgroundColor: const Color(0xFFF4F7F8),
          // My Students screen सारखाच header.
          appBar: buildPageAppBar(
            title: 'Leave Requests',
            subtitle: AppState.instance.className,
            onBack: () => Navigator.of(context).pop(),
            actions: [
              if (count('pending') > 0)
                Center(
                  child: Container(
                    margin: const EdgeInsets.only(right: 16),
                    child: _pill('${count('pending')} pending', _amber),
                  ),
                ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: snap.hasError
                ? Center(child: Text('Could not load: ${snap.error}'))
                : !snap.hasData
                ? const Center(child: CircularProgressIndicator())
                : _list(all, count),
          ),
        );
      },
    );
  }

  Widget _list(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> all,
      int Function(String) count,
      ) {
    final list = all
        .where((d) => _filter.isEmpty || d.data()['status'] == _filter)
        .toList();

    return Column(
      children: [
        Container(
          color: Colors.white,
          child: Row(
            children: [
              for (final t in _tabs.entries)
                Expanded(child: _tab(t.key, t.value, count(t.key))),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
            children: [
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 60),
                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: 36,
                        backgroundColor: _primary.withValues(alpha: 0.1),
                        child: const Icon(Icons.event_available_rounded,
                            size: 34, color: _primary),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        _filter == 'pending'
                            ? 'All caught up!'
                            : 'No leave requests here.',
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: _dark),
                      ),
                      const SizedBox(height: 4),
                      const Text('Requests from parents will show here.',
                          style: TextStyle(fontSize: 12, color: _muted)),
                    ],
                  ),
                ),
              for (final d in list) _card(d),
            ],
          ),
        ),
      ],
    );
  }

  BoxDecoration _box({double radius = 18}) => BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(radius),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.04),
        blurRadius: 14,
        offset: const Offset(0, 4),
      ),
    ],
  );

  /// साधा tab: नाव + संख्या, निवडलेल्याखाली रेघ.
  Widget _tab(String key, String label, int count) {
    final selected = _filter == key;
    return InkWell(
      onTap: () => setState(() => _filter = key),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 4),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? _primary : const Color(0xFFE5ECE9),
              width: selected ? 2.5 : 1,
            ),
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '$label ($count)',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected ? _primary : _muted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _pill(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(text,
        style: TextStyle(
            fontSize: 11, fontWeight: FontWeight.w800, color: color)),
  );

  Widget _card(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();
    final status = '${d['status'] ?? 'pending'}';
    final name = '${d['studentName'] ?? 'Student'}';
    final from = _date(d['from']);
    final to = d['to'] is Timestamp ? _date(d['to']) : from;
    final days = DateUtils.dateOnly(to)
        .difference(DateUtils.dateOnly(from))
        .inDays +
        1;
    final range = days <= 1
        ? AppState.dateLabel(from)
        : '${AppState.shortDate(from)} – ${AppState.shortDate(to)}';
    final reason = '${d['reason'] ?? d['type'] ?? ''}'.trim();
    final color = status == 'approved'
        ? _primary
        : status == 'declined'
        ? _danger
        : _amber;
    final initials = name
        .split(' ')
        .where((p) => p.isNotEmpty)
        .map((p) => p[0])
        .take(2)
        .join()
        .toUpperCase();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: _box(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: color.withValues(alpha: 0.12),
                child: Text(initials,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        color: color)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: _dark)),
                    if (d['createdAt'] is Timestamp) ...[
                      const SizedBox(height: 2),
                      Text(
                          'Applied on ${AppState.shortDate(_date(d['createdAt']))}',
                          style:
                          const TextStyle(fontSize: 11, color: _muted)),
                    ],
                  ],
                ),
              ),
              _pill(_tabs[status] ?? status, color),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: const Color(0xFFF4F7F8),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.calendar_month_rounded,
                        size: 17, color: _primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(range,
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: _dark)),
                    ),
                    Text(days <= 1 ? '1 day' : '$days days',
                        style: const TextStyle(fontSize: 11, color: _muted)),
                  ],
                ),
                if (reason.isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Text(reason,
                      style: const TextStyle(fontSize: 12, color: _muted)),
                ],
              ],
            ),
          ),
          if (status == 'pending') ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _danger,
                      side: const BorderSide(color: _danger),
                    ),
                    onPressed: () => _decide(doc, 'declined'),
                    icon: const Icon(Icons.close_rounded, size: 18),
                    label: const Text('Reject'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: _primary),
                    onPressed: () => _decide(doc, 'approved'),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Approve'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}