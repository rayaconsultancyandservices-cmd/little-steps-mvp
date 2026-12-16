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
      status = '${d['status'] ?? 'pending'}';

  final DateTime from, to, applied;
  final String type, reason, status;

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

IconData _reasonIcon(String reason) {
  switch (reason) {
    case 'Fever / not well':
      return Icons.thermostat_rounded;
    case 'Doctor visit':
      return Icons.medical_services_rounded;
    case 'Family function':
      return Icons.celebration_rounded;
    case 'Out of station':
      return Icons.flight_takeoff_rounded;
    default:
      return Icons.edit_note_rounded;
  }
}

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
  String type = '';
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
    if (type.isEmpty) return message('Please select a reason type.');
    setState(() => sending = true);
    try {
      await leavesRef().add({
        'studentId': app.child.id,
        'studentName': app.child.name,
        'classId': app.child.classId,
        'from': Timestamp.fromDate(from),
        'to': Timestamp.fromDate(to),
        'type': type,
        'reason': note.text.trim(),
        'status': 'pending',
        'createdAt': Timestamp.now(),
      });
      if (!mounted) return;
      note.clear();
      setState(() => type = '');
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
      heading('Reason type'),
      Wrap(
        spacing: 8,
        children: [
          for (final t in [
            'Fever / not well',
            'Doctor visit',
            'Family function',
            'Out of station',
            'Other',
          ])
            ChoiceChip(
              avatar: Icon(
                _reasonIcon(t),
                size: 16,
                color: type == t ? Colors.white : ParentColors.primary,
              ),
              label: Text(t),
              selected: type == t,
              showCheckmark: false,
              selectedColor: ParentColors.dark,
              backgroundColor: ParentColors.tint,
              labelStyle: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: type == t ? Colors.white : ParentColors.dark,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(
                  color: type == t ? ParentColors.dark : ParentColors.border,
                ),
              ),
              onSelected: (_) => setState(() => type = t),
            ),
        ],
      ),
      heading('Dates'),
      Wrap(
        spacing: 8,
        children: [
          for (final e in const {
            'Today': [0, 0],
            'Tomorrow': [1, 1],
            'Next 2 days': [0, 1],
            'Next 3 days': [0, 2],
          }.entries)
            ActionChip(
              label: Text(e.key),
              onPressed: () => setState(() {
                from = DateTime(
                  today.year,
                  today.month,
                  today.day + e.value[0],
                );
                to = DateTime(today.year, today.month, today.day + e.value[1]);
              }),
            ),
        ],
      ),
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
              Wrap(
                spacing: 8,
                children: [
                  for (final f in ['', 'pending', 'approved', 'declined'])
                    ChoiceChip(
                      label: Text(
                        '${f.isEmpty ? 'All' : '${f[0].toUpperCase()}${f.substring(1)}'} · '
                        '${all.where((l) => f.isEmpty || l.status == f).length}',
                      ),
                      selected: filter == f,
                      onSelected: (_) => setState(() => filter = f),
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
  );
}
