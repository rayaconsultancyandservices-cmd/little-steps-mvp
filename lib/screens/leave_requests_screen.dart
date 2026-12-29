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
    'pending': 'Pending',
    'approved': 'Approved',
    'declined': 'Rejected',
    '': 'All',
  };

  final _stream = teacherLeavesRef().snapshots();
  String _filter = 'pending';

  DateTime _date(dynamic v) => v is Timestamp ? v.toDate() : DateTime.now();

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
      await doc.reference.update({
        'status': status,
        'reviewedBy': AppState.instance.uid,
        'reviewedAt': Timestamp.now(),
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not save: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: buildPageAppBar(
        title: 'Leave Requests',
        subtitle: AppState.instance.className,
        onBack: () => Navigator.of(context).pop(),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text('Could not load: ${snap.error}'));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final all = snap.data!.docs.toList()
            ..sort((a, b) => _date(b.data()['createdAt'])
                .compareTo(_date(a.data()['createdAt'])));
          final list = all
              .where((d) => _filter.isEmpty || d.data()['status'] == _filter)
              .toList();

          return ListView(
            padding: const EdgeInsets.all(14),
            children: [
              // चारही tabs एका ओळीत.
              Row(
                children: [
                  for (final t in _tabs.entries)
                    Expanded(
                      child: Padding(
                        padding:
                        EdgeInsets.only(right: t.key.isEmpty ? 0 : 5),
                        child: ChoiceChip(
                          showCheckmark: false,
                          padding:
                          const EdgeInsets.symmetric(horizontal: 2),
                          labelPadding: EdgeInsets.zero,
                          label: SizedBox(
                            width: double.infinity,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${t.value} · ${all.where((d) => t.key.isEmpty || d.data()['status'] == t.key).length}',
                              ),
                            ),
                          ),
                          selected: _filter == t.key,
                          onSelected: (_) => setState(() => _filter = t.key),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (list.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: Center(
                    child: Text('No leave requests here.',
                        style: TextStyle(color: _muted)),
                  ),
                ),
              for (final d in list) _card(d),
            ],
          );
        },
      ),
    );
  }

  Widget _card(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();
    final status = '${d['status'] ?? 'pending'}';
    final from = _date(d['from']);
    final to = _date(d['to']);
    final days = to.difference(from).inDays + 1;
    final range = days <= 1
        ? AppState.dateLabel(from)
        : '${AppState.shortDate(from)} – ${AppState.shortDate(to)} · $days days';
    final color = status == 'approved'
        ? _primary
        : status == 'declined'
        ? _danger
        : _amber;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5E9EC)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${d['studentName'] ?? 'Student'}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: _dark,
                  ),
                ),
              ),
              Text(
                _tabs[status] ?? status,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(range, style: const TextStyle(fontSize: 12, color: _muted)),
          const SizedBox(height: 6),
          Text(
            '${d['reason'] ?? d['type'] ?? ''}',
            style: const TextStyle(fontSize: 12, color: _dark),
          ),
          if (status == 'pending') ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style:
                    OutlinedButton.styleFrom(foregroundColor: _danger),
                    onPressed: () => _decide(doc, 'declined'),
                    child: const Text('Reject'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: _primary),
                    onPressed: () => _decide(doc, 'approved'),
                    child: const Text('Approve'),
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