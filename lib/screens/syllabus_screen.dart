import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/app_card.dart';
import '../widgets/page_app_bar.dart';

/// Teacher: आपल्या class चे Syllabus chapters (Admin ने टाकलेले) subject-wise दिसतात.
/// शिकवून झाल्यावर Teacher "Done" दाबतो -> chapter "completed" होतो आणि
/// Parent app मध्येही तसाच दिसतो.
///
/// Data: classes/{classId}/syllabusChapters/{id}
///   Admin लिहितो : subject, textbookName, chapterNumber, chapterTitle
///   Teacher लिहितो: status ('pending' | 'completed'), completedOn, completedBy
class SyllabusScreen extends StatefulWidget {
  const SyllabusScreen({super.key});

  @override
  State<SyllabusScreen> createState() => _SyllabusScreenState();
}

class _Chapter {
  _Chapter({
    required this.id,
    required this.subject,
    required this.textbook,
    required this.number,
    required this.title,
    required this.completed,
    this.completedOn,
    this.completedBy = '',
  });

  final String id;
  final String subject;
  final String textbook;
  final String number;
  final String title;
  final bool completed;
  final DateTime? completedOn;
  final String completedBy;

  factory _Chapter.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    final on = m['completedOn'];
    return _Chapter(
      id: d.id,
      subject: (m['subject'] ?? '').toString().trim(),
      textbook: (m['textbookName'] ?? '').toString().trim(),
      number: (m['chapterNumber'] ?? '').toString().trim(),
      title: (m['chapterTitle'] ?? '').toString().trim(),
      // `status` नसेल (जुने chapters) तर pending समजायचं.
      completed: (m['status'] ?? 'pending') == 'completed',
      completedOn: on is Timestamp ? on.toDate() : null,
      completedBy: (m['completedBy'] ?? '').toString(),
    );
  }
}

class _SyllabusScreenState extends State<SyllabusScreen> {
  final AppState _s = AppState.instance;

  CollectionReference<Map<String, dynamic>>? _col;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _stream;

  // दोनदा tap होऊ नये म्हणून सध्या save होत असलेले chapter ids.
  final Set<String> _busy = {};

  // Admin ने या Teacher ला दिलेले subjects (users/{uid}.assignedSubjects),
  // lowercase मध्ये. null = अजून load होत आहे.
  Set<String>? _assigned;

  @override
  void initState() {
    super.initState();
    if (_s.classId.isNotEmpty) {
      _col = FirebaseFirestore.instance
          .collection('classes')
          .doc(_s.classId)
          .collection('syllabusChapters');
      _stream = _col!.snapshots();
      _loadAssigned();
    }
  }

  Future<void> _loadAssigned() async {
    var set = <String>{};
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(_s.uid)
          .get();
      final raw = doc.data()?['assignedSubjects'];
      if (raw is Iterable) {
        set = raw.map((e) => e.toString().trim().toLowerCase()).toSet();
      }
    } catch (_) {
      // वाचता आलं नाही तर कुठलाही subject edit होणार नाही.
    }
    if (mounted) setState(() => _assigned = set);
  }

  // Teacher फक्त Admin ने दिलेल्या subjects चे chapters "Done" करू शकतो.
  bool _canEdit(String subject) =>
      _assigned != null && _assigned!.contains(subject.trim().toLowerCase());

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  String _date(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

  int _num(String v) => int.tryParse(v) ?? 0;

  Future<void> _setDone(_Chapter c, bool done) async {
    final col = _col;
    if (col == null || _busy.contains(c.id)) return;
    setState(() => _busy.add(c.id));

    try {
      await col.doc(c.id).update(
        done
            ? {
          'status': 'completed',
          'completedOn': Timestamp.now(),
          'completedBy': _s.teacherName,
        }
            : {
          'status': 'pending',
          'completedOn': FieldValue.delete(),
          'completedBy': FieldValue.delete(),
        },
      );
      if (!mounted) return;
      final label = c.number.isEmpty ? 'Chapter' : 'Chapter ${c.number}';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(done
                ? '$label marked as completed'
                : '$label set back to pending'),
            action: done
                ? SnackBarAction(
              label: 'Undo',
              onPressed: () => _setDone(c, false),
            )
                : null,
          ),
        );
    } on FirebaseException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.code == 'permission-denied'
              ? 'Permission denied. Firestore rules update करा.'
              : 'Could not save: ${e.message ?? e.code}'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy.remove(c.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: buildPageAppBar(
        title: 'Syllabus',
        subtitle: _s.className.isEmpty ? null : _s.className,
        onBack: () => Navigator.of(context).pop(),
      ),
      body: _stream == null
          ? _message(Icons.school_outlined, 'No class assigned',
          'Admin ने तुम्हाला class दिल्यावर syllabus इथे दिसेल.')
          : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) {
            return _message(Icons.error_outline, 'Could not load',
                'Syllabus वाचता आला नाही. Firestore rules तपासा.');
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final all = snap.data!.docs.map(_Chapter.fromDoc).toList();
          if (all.isEmpty) {
            return _message(Icons.menu_book_outlined, 'No chapters yet',
                'Admin ने अजून या class चे chapters टाकलेले नाहीत.');
          }
          return _content(all);
        },
      ),
    );
  }

  Widget _content(List<_Chapter> all) {
    // Subject-wise गट; प्रत्येक subject मध्ये chapter number नुसार क्रम.
    final bySubject = <String, List<_Chapter>>{};
    for (final c in all) {
      final key = c.subject.isEmpty ? 'Other' : c.subject;
      bySubject.putIfAbsent(key, () => []).add(c);
    }
    final subjects = bySubject.keys.toList()..sort();
    for (final list in bySubject.values) {
      list.sort((a, b) => _num(a.number).compareTo(_num(b.number)));
    }

    final done = all.where((c) => c.completed).length;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _summary(done, all.length),
        if (_assigned != null && _assigned!.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 12, left: 4, right: 4),
            child: Text(
              'तुम्हाला अजून कोणताही subject दिलेला नाही. Chapter "Done" '
                  'करण्यासाठी Admin ला सांगा.',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ),
        for (final subject in subjects)
          _subjectCard(subject, bySubject[subject]!),
      ],
    );
  }

  Widget _summary(int done, int total) {
    final value = total == 0 ? 0.0 : done / total;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Syllabus progress',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
              ),
              Text(
                '$done / $total done',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 8,
              backgroundColor: AppColors.primaryLight,
              color: AppColors.primary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _subjectCard(String subject, List<_Chapter> chapters) {
    final textbook = chapters
        .map((c) => c.textbook)
        .firstWhere((t) => t.isNotEmpty, orElse: () => '');
    final done = chapters.where((c) => c.completed).length;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      subject,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.text,
                      ),
                    ),
                    if (textbook.isNotEmpty)
                      Text(
                        textbook,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.muted,
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                padding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$done/${chapters.length}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < chapters.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: AppColors.border),
            _chapterRow(chapters[i]),
          ],
        ],
      ),
    );
  }

  Widget _chapterRow(_Chapter c) {
    final busy = _busy.contains(c.id);

    String? sub;
    if (c.completed) {
      final when = c.completedOn == null ? '' : _date(c.completedOn!);
      sub = [
        if (when.isNotEmpty) 'Completed on $when',
        if (c.completedBy.isNotEmpty) 'by ${c.completedBy}',
      ].join(' ');
      if (sub.isEmpty) sub = 'Completed';
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.completed ? AppColors.primary : AppColors.orangeLight,
              shape: BoxShape.circle,
            ),
            child: c.completed
                ? const Icon(Icons.check, size: 18, color: Colors.white)
                : Text(
              c.number.isEmpty ? '-' : c.number,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.title.isEmpty ? 'Chapter ${c.number}' : c.title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text,
                  ),
                ),
                if (sub != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      sub,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (!_canEdit(c.subject))
            const SizedBox.shrink()
          else if (busy)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else if (c.completed)
              TextButton(
                onPressed: () => _setDone(c, false),
                child: const Text('Undo'),
              )
            else
              FilledButton.tonal(
                onPressed: () => _setDone(c, true),
                child: const Text('Done'),
              ),
        ],
      ),
    );
  }

  Widget _message(IconData icon, String title, String body) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: AppColors.muted),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              body,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}