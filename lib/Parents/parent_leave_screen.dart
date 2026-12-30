import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'parent_attendance_screen.dart' show box, green, amber, parentPage;
import 'parent_home_screen.dart' show ParentColors;

/// Firestore path: classes/{classId}/leaves  (Firestore rules नुसार).
const leaveCollection = 'leaves';

CollectionReference<Map<String, dynamic>> leavesRef() => FirebaseFirestore
    .instance
    .collection('classes')
    .doc(AppState.instance.child.classId)
    .collection(leaveCollection);

// Firestore मधील जुने/अपूर्ण leave documents हाताळण्यासाठी सुरक्षित date parser.
// Field Timestamp, DateTime किंवा date String असू शकतो; null असल्यास null परत करतो.
DateTime? _leaveDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String && value.trim().isNotEmpty) {
    return DateTime.tryParse(value.trim());
  }
  return null;
}

class Leave {
  Leave(Map<String, dynamic> d)
      : from =
      _leaveDate(d['from']) ??
          _leaveDate(d['date']) ??
          _leaveDate(d['createdAt']) ??
          DateTime.now(),
        to =
            _leaveDate(d['to']) ??
                _leaveDate(d['endDate']) ??
                _leaveDate(d['from']) ??
                _leaveDate(d['date']) ??
                _leaveDate(d['createdAt']) ??
                DateTime.now(),
        applied = _leaveDate(d['createdAt']) ?? DateTime.now(),
        type = '${d['type'] ?? ''}',
        reason = '${d['reason'] ?? ''}',
        status = '${d['status'] ?? 'pending'}',
        reviewedByName = '${d['reviewedByName'] ?? ''}'.trim(),
        reviewedAt = _leaveDate(d['reviewedAt']);

  final DateTime from, to, applied;
  final String type, reason, status, reviewedByName;
  final DateTime? reviewedAt;

  /// "Approved by Sneha Teacher on 30 Dec". Pending असेल तर रिकामं.
  String get reviewedText {
    if (status != 'approved' && status != 'declined') return '';
    final action = status == 'approved' ? 'Approved' : 'Rejected';
    // जुन्या नोंदींमध्ये नाव save झालेलं नाही.
    final who = reviewedByName.isEmpty ? 'class teacher' : reviewedByName;
    final when =
    reviewedAt == null ? '' : ' on ${AppState.shortDate(reviewedAt!)}';
    return '$action by $who$when';
  }

  int get days => to.difference(from).inDays + 1;

  bool covers(DateTime d) => !d.isBefore(from) && !d.isAfter(to);
}

Stream<QuerySnapshot<Map<String, dynamic>>> leaveStream(String studentId) =>
    leavesRef().where('studentId', isEqualTo: studentId).snapshots();

List<Leave> leaveList(QuerySnapshot<Map<String, dynamic>> s) =>
    [for (final d in s.docs) Leave(d.data())]
      ..sort((a, b) => b.from.compareTo(a.from));

Widget leaveCard(Leave l) {
  final color = l.status == 'approved'
      ? green
      : l.status == 'declined'
      ? ParentColors.danger
      : amber;
  final range = l.days == 1
      ? AppState.dateLabel(l.from)
      : '${AppState.shortDate(l.from)} – ${AppState.shortDate(l.to)}';
  return Container(
    margin: const EdgeInsets.only(bottom: 9),
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: ParentColors.border),
    ),
    child: Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: color.withOpacity(.11),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(Icons.event_available_rounded, color: color, size: 20),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${AppState.dateLabel(l.from)} · ${l.days} day${l.days == 1 ? '' : 's'}',
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  color: ParentColors.dark,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                l.reason.isEmpty ? l.type : l.reason,
                style: const TextStyle(fontSize: 11, color: ParentColors.muted),
              ),
              if (l.reviewedText.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      l.status == 'approved'
                          ? Icons.verified_rounded
                          : Icons.cancel_rounded,
                      size: 14,
                      color: color,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        l.reviewedText,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        _statusPill(l.status, color),
      ],
    ),
  );
}

Widget _statusPill(String status, Color color) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
  decoration: BoxDecoration(
    color: color.withOpacity(.11),
    borderRadius: BorderRadius.circular(20),
  ),
  child: Text(
    '${status[0].toUpperCase()}${status.substring(1)}',
    style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 10),
  ),
);

Widget _dateBox(String label, DateTime date, VoidCallback onTap) => InkWell(
  onTap: onTap,
  borderRadius: BorderRadius.circular(14),
  child: Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
    decoration: BoxDecoration(
      color: ParentColors.pageBg,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: ParentColors.border),
    ),
    child: Row(
      children: [
        const Icon(
          Icons.calendar_month_rounded,
          color: ParentColors.primary,
          size: 19,
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(fontSize: 9, color: ParentColors.muted),
              ),
              const SizedBox(height: 3),
              Text(
                AppState.dateLabel(date),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10,
                  color: ParentColors.dark,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  ),
);

class ParentLeaveScreen extends StatefulWidget {
  const ParentLeaveScreen({super.key});

  @override
  State<ParentLeaveScreen> createState() => _State();
}

class _State extends State<ParentLeaveScreen> {
  final app = AppState.instance;
  late final stream = leaveStream(app.child.id);
  final note = TextEditingController();
  late DateTime from = today, to = today;
  String filter = '';
  bool sending = false;

  DateTime get today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  void message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> pick(bool start) async {
    final d = await showDatePicker(
      context: context,
      initialDate: start ? from : to,
      firstDate: start ? today : from,
      lastDate: today.add(const Duration(days: 180)),
    );
    if (d == null) return;
    setState(() {
      if (start) {
        from = d;
        if (to.isBefore(d)) to = d;
      } else {
        to = d;
      }
    });
  }

  Future<void> send() async {
    if (note.text.trim().isEmpty) return message('Please write the reason.');
    setState(() => sending = true);
    try {
      await leavesRef().add({
        'studentId': app.child.id,
        'studentName': app.child.name,
        'classId': app.child.classId,
        'from': Timestamp.fromDate(from),
        'to': Timestamp.fromDate(to),
        'reason': note.text.trim(),
        'status': 'pending',
        'createdAt': Timestamp.now(),
      });
      if (!mounted) return;
      note.clear();
      message('Leave application sent.');
    } catch (e) {
      if (mounted) message('Could not send: $e');
    }
    if (mounted) setState(() => sending = false);
  }

  Widget heading(String t) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 9),
    child: Text(
      t,
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w900,
        color: ParentColors.dark,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => parentPage(
    context,
    'Leave Application',
    'Tell the teacher your child will be absent',
    [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF258FD5), Color(0xFF55B8E9)],
          ),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: ParentColors.primary.withOpacity(.14),
              blurRadius: 12,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 23,
              backgroundColor: Colors.white,
              child: Text(
                app.child.firstName.characters.take(1).toString(),
                style: const TextStyle(
                  color: ParentColors.primary,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Leave for ${app.child.name}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${app.child.className} · ${app.teacherName} will be notified',
                    style: const TextStyle(color: Colors.white, fontSize: 10),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      // Dates, Reason आणि Send एका पांढऱ्या card मध्ये.
      Container(
        decoration: box(),
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading('Dates'),
            Row(
              children: [
                Expanded(child: _dateBox('From', from, () => pick(true))),
                const SizedBox(width: 9),
                Expanded(child: _dateBox('To', to, () => pick(false))),
              ],
            ),
            heading('Reason'),
            TextField(
              controller: note,
              maxLength: 300,
              maxLines: 3,
              style: const TextStyle(fontSize: 12, color: ParentColors.dark),
              decoration: InputDecoration(
                hintText: 'Write a short note for the teacher',
                hintStyle: const TextStyle(fontSize: 12, color: ParentColors.muted),
                filled: true,
                fillColor: ParentColors.pageBg,
                contentPadding: const EdgeInsets.all(15),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: ParentColors.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(
                    color: ParentColors.primary,
                    width: 1.5,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 5),
            SizedBox(
              height: 50,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: ParentColors.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: sending ? null : send,
                icon: const Icon(Icons.send_rounded, size: 19),
                label: Text(
                  sending ? 'Sending...' : 'Send to teacher',
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      // Tabs आणि applications ची list सुद्धा पांढऱ्या card मध्ये.
      Container(
        decoration: box(),
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading('My applications'),
            StreamBuilder(
              stream: stream,
              builder: (context, snap) {
                if (snap.hasError)
                  return const Text('Could not load. Check Firestore rules.');
                if (!snap.hasData)
                  return const Center(child: CircularProgressIndicator());
                final all = leaveList(snap.data!);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // चारही tabs एका ओळीत.
                    Row(
                      children: [
                        for (final f in ['', 'pending', 'approved', 'declined'])
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(right: f == 'declined' ? 0 : 5),
                              child: ChoiceChip(
                                showCheckmark: false,
                                padding: const EdgeInsets.symmetric(horizontal: 2),
                                labelPadding: EdgeInsets.zero,
                                label: SizedBox(
                                  width: double.infinity,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      '${f.isEmpty ? 'All' : '${f[0].toUpperCase()}${f.substring(1)}'} · '
                                          '${all.where((l) => f.isEmpty || l.status == f).length}',
                                    ),
                                  ),
                                ),
                                selected: filter == f,
                                onSelected: (_) => setState(() => filter = f),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final l in all.where(
                          (l) => filter.isEmpty || l.status == filter,
                    ))
                      leaveCard(l),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    ],
  );
}