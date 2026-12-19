import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../widgets/class_syllabus.dart' show SyllabusCard;
import 'parent_home_screen.dart' show ParentColors;
import 'parent_homework_screen.dart';
import 'parent_learning_state.dart';
import 'parent_learning_widgets.dart';
import 'parent_tests_screen.dart';

/// Parent: मुलाच्या class चा Syllabus (Admin ने टाकलेला) subject-wise दिसतो.
/// Teacher ने chapter "Done" केला की इथे आपोआप "Completed ✓" दिसतो
/// (तारीख + Teacher चं नाव सह). Parent इथे फक्त वाचतो.
///
/// NEW: प्रत्येक chapter खाली त्याची Test आणि Homework (स्थितीसह) दिसते.
/// जुळवणी: subject + chapter (नंबर किंवा नाव) - Test च्या `chapter` आणि
/// Homework च्या `chapter` field वरून.
///
/// Data: classes/{classId}/syllabusChapters/{id}
///   subject, textbookName, chapterNumber, chapterTitle,
///   status ('pending' | 'completed'), completedOn, completedBy
class ParentSyllabusScreen extends StatefulWidget {
  const ParentSyllabusScreen({super.key});

  @override
  State<ParentSyllabusScreen> createState() => _ParentSyllabusScreenState();
}

class _Chapter {
  _Chapter({
    required this.subject,
    required this.textbook,
    required this.number,
    required this.title,
    required this.completed,
    this.completedOn,
    this.completedBy = '',
  });

  final String subject;
  final String textbook;
  final String number;
  final String title;
  final bool completed;
  final DateTime? completedOn;
  final String completedBy;

  factory _Chapter.fromMap(Map<String, dynamic> m) {
    final on = m['completedOn'];
    return _Chapter(
      subject: (m['subject'] ?? '').toString().trim(),
      textbook: (m['textbookName'] ?? '').toString().trim(),
      number: (m['chapterNumber'] ?? '').toString().trim(),
      title: (m['chapterTitle'] ?? '').toString().trim(),
      // `status` नसेल (जुने chapters) तर pending.
      completed: (m['status'] ?? 'pending') == 'completed',
      completedOn: on is Timestamp ? on.toDate() : null,
      completedBy: (m['completedBy'] ?? '').toString().trim(),
    );
  }

  String get displayTitle => title.isEmpty ? 'Chapter $number' : title;
}

class _ParentSyllabusScreenState extends State<ParentSyllabusScreen> {
  Stream<QuerySnapshot<Map<String, dynamic>>>? _stream;

  @override
  void initState() {
    super.initState();
    final classId = AppState.instance.classId;
    if (classId.isNotEmpty) {
      _stream = FirebaseFirestore.instance
          .collection('classes')
          .doc(classId)
          .collection('syllabusChapters')
          .snapshots();
    }
  }

  int _num(String v) => int.tryParse(v) ?? 0;

  String _norm(String v) =>
      v.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

  // "3", "Chapter 3", "ch 3" -> 3 (नाहीतर null).
  int? _numKey(String v) {
    final m = RegExp(r'^\s*(?:chapter|ch|lesson)?\s*\.?\s*(\d+)\s*$',
        caseSensitive: false)
        .firstMatch(v);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  // Test / Homework चा subject + chapter या chapter शी जुळतो का?
  bool _matches(String subject, String chapterText, _Chapter c) {
    if (_norm(subject) != _norm(c.subject)) return false;
    final t = _norm(chapterText);
    if (t.isEmpty) return false;
    if (c.title.isNotEmpty && t == _norm(c.title)) return true;
    final a = _numKey(chapterText);
    final b = _numKey(c.number);
    return a != null && b != null && a == b;
  }

  void _open(Widget page) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => page));

  // या chapter ची Test / Homework ची छोटी chips (दाबल्यावर संबंधित screen).
  List<Widget> _linkedChips(_Chapter c) {
    final l = ParentLearning.instance;
    final chips = <Widget>[];

    for (final t in l.tests) {
      if (!_matches(t.subject, t.chapter, c)) continue;
      final r = l.results[t.id];
      chips.add(InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _open(const ParentTestsScreen()),
        child: r == null
            ? const LearnChip('Test to take',
            fg: kLearnOrange, bg: kLearnOrangeBg)
            : LearnChip('Test ${r.score}/${r.total}',
            fg: kLearnGreen, bg: kLearnGreenBg),
      ));
    }

    for (final h in l.homework) {
      if (!_matches(h.subject, h.chapter, c)) continue;
      final done = l.homeworkDone(h);
      chips.add(InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _open(const ParentHomeworkScreen()),
        child: done
            ? const LearnChip('Homework done ✓',
            fg: kLearnGreen, bg: kLearnGreenBg)
            : const LearnChip('Homework pending',
            fg: kLearnOrange, bg: kLearnOrangeBg),
      ));
    }
    return chips;
  }

  bool _isToday(DateTime? d) {
    if (d == null) return false;
    final n = DateTime.now();
    return d.year == n.year && d.month == n.month && d.day == n.day;
  }

  @override
  Widget build(BuildContext context) {
    final child = AppState.instance.child;
    final name = child.firstName.isEmpty ? 'Your child' : child.firstName;
    final subtitle = '$name’s syllabus · ${AppState.instance.className}';

    final stream = _stream;
    if (stream == null) {
      return LearnPage(
        title: 'Syllabus',
        subtitle: subtitle,
        children: const [
          LearnEmpty(Icons.menu_book_outlined, 'Class अजून जोडलेली नाही.'),
        ],
      );
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snap) {
        if (snap.hasError) {
          return LearnPage(
            title: 'Syllabus',
            subtitle: subtitle,
            children: const [
              LearnError('Syllabus वाचता आला नाही. नंतर पुन्हा प्रयत्न करा.'),
            ],
          );
        }
        if (!snap.hasData) {
          return LearnPage(
            title: 'Syllabus',
            subtitle: subtitle,
            children: const [
              Padding(
                padding: EdgeInsets.only(top: 40),
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
          );
        }

        final all =
        snap.data!.docs.map((d) => _Chapter.fromMap(d.data())).toList();
        // Test / Homework बदलले की (ParentLearning) screen पुन्हा बनते.
        return AnimatedBuilder(
          animation: ParentLearning.instance,
          builder: (context, _) => LearnPage(
            title: 'Syllabus',
            subtitle: subtitle,
            children: all.isEmpty
                ? [
              const LearnEmpty(Icons.menu_book_outlined,
                  'School ने अजून chapter-wise syllabus टाकलेला नाही.'),
              // NEW: chapters नसले तरी Admin ने टाकलेला लिहिलेला syllabus /
              // PDF links (असतील तर) इथे दिसतात.
              const LearnSectionTitle('Class syllabus'),
              SyllabusCard(classId: AppState.instance.classId),
            ]
                : _body(all),
          ),
        );
      },
    );
  }

  List<Widget> _body(List<_Chapter> all) {
    // Subject-wise गट; प्रत्येक subject मध्ये chapter number नुसार क्रम.
    final bySubject = <String, List<_Chapter>>{};
    for (final c in all) {
      bySubject
          .putIfAbsent(c.subject.isEmpty ? 'Other' : c.subject, () => [])
          .add(c);
    }
    final subjects = bySubject.keys.toList()..sort();
    for (final list in bySubject.values) {
      list.sort((a, b) => _num(a.number).compareTo(_num(b.number)));
    }

    final done = all.where((c) => c.completed).length;
    final pct = all.isEmpty ? 0 : done * 100 ~/ all.length;

    // अलीकडे पूर्ण झालेले (जास्तीत जास्त 3).
    final recent = all
        .where((c) => c.completed && c.completedOn != null)
        .toList()
      ..sort((a, b) => b.completedOn!.compareTo(a.completedOn!));

    return [
      LearnCard(
        padding: const EdgeInsets.all(16),
        child: LearnBar(
          label: 'Chapters completed',
          pct: pct,
          detail: '$done/${all.length}',
        ),
      ),
      if (recent.isNotEmpty) ...[
        const LearnSectionTitle('Recently completed'),
        for (final c in recent.take(3)) _recentCard(c),
      ],
      for (final subject in subjects) ...[
        LearnSectionTitle(subject),
        _subjectCard(bySubject[subject]!),
      ],
    ];
  }

  Widget _recentCard(_Chapter c) {
    final today = _isToday(c.completedOn);
    final by = c.completedBy.isEmpty ? '' : ' · ${c.completedBy}';
    return LearnCard(
      color: const Color(0xFFF6FBF9),
      child: Row(
        children: [
          const LearnIconBox(Icons.check_circle_rounded,
              fg: kLearnGreen, bg: kLearnGreenBg),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.displayTitle,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: ParentColors.dark,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${c.subject}${c.number.isEmpty ? '' : ' · Chapter ${c.number}'}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: ParentColors.muted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${today ? 'Completed today' : 'Completed ${learnShortDate(c.completedOn)}'}$by',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: kLearnGreen,
                  ),
                ),
              ],
            ),
          ),
          if (today) const LearnChip('Today', fg: kLearnGreen, bg: kLearnGreenBg),
        ],
      ),
    );
  }

  Widget _subjectCard(List<_Chapter> chapters) {
    final textbook = chapters
        .map((c) => c.textbook)
        .firstWhere((t) => t.isNotEmpty, orElse: () => '');
    final done = chapters.where((c) => c.completed).length;

    return LearnCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  textbook.isEmpty ? 'Textbook' : textbook,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: ParentColors.muted,
                  ),
                ),
              ),
              LearnChip('$done/${chapters.length} done',
                  fg: kLearnGreen, bg: kLearnGreenBg),
            ],
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < chapters.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: ParentColors.border),
            _chapterRow(chapters[i]),
          ],
        ],
      ),
    );
  }

  Widget _chapterRow(_Chapter c) {
    final chips = _linkedChips(c);
    String? note;
    if (c.completed) {
      final when = c.completedOn == null
          ? 'Completed'
          : 'Completed ${learnShortDate(c.completedOn)}';
      note = c.completedBy.isEmpty ? when : '$when · ${c.completedBy}';
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.completed ? kLearnGreen : ParentColors.tint,
              shape: BoxShape.circle,
            ),
            child: c.completed
                ? const Icon(Icons.check_rounded, size: 17, color: Colors.white)
                : Text(
              c.number.isEmpty ? '-' : c.number,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: ParentColors.dark,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.displayTitle,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: ParentColors.dark,
                  ),
                ),
                if (note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      note,
                      style: const TextStyle(
                        fontSize: 11,
                        color: kLearnGreen,
                      ),
                    ),
                  ),
                if (chips.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(spacing: 6, runSpacing: 6, children: chips),
                  ),
              ],
            ),
          ),
          if (!c.completed)
            const LearnChip('Pending', fg: kLearnOrange, bg: kLearnOrangeBg),
        ],
      ),
    );
  }
}