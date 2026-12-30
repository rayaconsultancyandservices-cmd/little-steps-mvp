import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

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
///
/// NEW: Subject -> Textbook (PDF उघडता येतो) -> Chapters अशी मांडणी.
/// Teacher ने chapter पूर्ण केल्यावर लिहिलेला Homework आणि Note इथे दिसतो.
///
/// Data:
///   classes/{classId}/syllabusFiles/{id}     subject, textbookName, url
///   classes/{classId}/syllabusChapters/{id}
///     subject, textbookName, chapterNumber, chapterTitle,
///     status ('pending' | 'in_progress' | 'completed'), startedOn, startedBy, completedOn, completedBy,
///     homework, chapterNote
class ParentSyllabusScreen extends StatefulWidget {
  const ParentSyllabusScreen({super.key, this.subject});

  /// null असेल तर subjects ची यादी; नाहीतर त्या subject चं पान.
  final String? subject;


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
    required this.inProgress,
    this.startedOn,
    this.completedOn,
    this.completedBy = '',
    this.homework = '',
    this.note = '',
    this.fileName = '',
    this.fileUrl = '',
  });

  final String subject;
  final String textbook;
  final String number;
  final String title;
  final bool completed;
  final bool inProgress;
  final DateTime? startedOn;
  final DateTime? completedOn;
  final String completedBy;
  final String homework;
  final String note;
  final String fileName;
  final String fileUrl;

  factory _Chapter.fromMap(Map<String, dynamic> m) {
    final on = m['completedOn'];
    final start = m['startedOn'];
    return _Chapter(
      subject: (m['subject'] ?? '').toString().trim(),
      textbook: (m['textbookName'] ?? '').toString().trim(),
      number: (m['chapterNumber'] ?? '').toString().trim(),
      title: (m['chapterTitle'] ?? '').toString().trim(),
      // `status` नसेल (जुने chapters) तर pending.
      completed: (m['status'] ?? 'pending') == 'completed',
      inProgress: m['status'] == 'in_progress',
      startedOn: start is Timestamp ? start.toDate() : null,
      completedOn: on is Timestamp ? on.toDate() : null,
      completedBy: (m['completedBy'] ?? '').toString().trim(),
      homework: (m['homework'] ?? '').toString().trim(),
      note: (m['chapterNote'] ?? '').toString().trim(),
      fileName: (m['homeworkFileName'] ?? '').toString(),
      fileUrl: (m['homeworkFileUrl'] ?? '').toString(),
    );
  }

  String get displayTitle => title.isEmpty ? 'Chapter $number' : title;
}

/// Admin ने टाकलेलं Textbook (नाव + PDF link).
class _Book {
  _Book({required this.subject, required this.name, required this.url});

  final String subject;
  final String name;
  final String url;

  factory _Book.fromMap(Map<String, dynamic> m) {
    var name = (m['textbookName'] ?? '').toString().trim();
    // जुन्या documents मध्ये textbookName नसतं; तेव्हा fileName.
    if (name.isEmpty) name = (m['fileName'] ?? '').toString().trim();
    return _Book(
      subject: (m['subject'] ?? '').toString().trim(),
      name: name,
      url: (m['url'] ?? '').toString().trim(),
    );
  }
}

class _ParentSyllabusScreenState extends State<ParentSyllabusScreen> {
  Stream<QuerySnapshot<Map<String, dynamic>>>? _stream;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _filesStream;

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
      _filesStream = FirebaseFirestore.instance
          .collection('classes')
          .doc(classId)
          .collection('syllabusFiles')
          .snapshots();
    }
  }

  Future<void> _openPdf(String url) async {
    final uri = Uri.tryParse(url);
    var ok = false;
    if (uri != null) {
      try {
        ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('PDF उघडता आला नाही.')),
      );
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

  @override
  Widget build(BuildContext context) {
    final child = AppState.instance.child;
    final name = child.firstName.isEmpty ? 'Your child' : child.firstName;
    final subtitle = '$name’s syllabus · ${AppState.instance.className}';

    final stream = _stream;
    if (stream == null) {
      return LearnPage(
        title: widget.subject ?? 'Syllabus',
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
            title: widget.subject ?? 'Syllabus',
            subtitle: subtitle,
            children: const [
              LearnError('Syllabus वाचता आला नाही. नंतर पुन्हा प्रयत्न करा.'),
            ],
          );
        }
        if (!snap.hasData) {
          return LearnPage(
            title: widget.subject ?? 'Syllabus',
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
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _filesStream,
          builder: (context, fileSnap) {
            final books = fileSnap.hasData
                ? fileSnap.data!.docs
                .map((d) => _Book.fromMap(d.data()))
                .toList()
                : <_Book>[];
            // Test / Homework बदलले की (ParentLearning) screen पुन्हा बनते.
            return AnimatedBuilder(
              animation: ParentLearning.instance,
              builder: (context, _) => LearnPage(
                title: widget.subject ?? 'Syllabus',
                subtitle: subtitle,
                children: [
                  ..._body(all, books),
                  // textbook/chapters नसतील तेव्हा Admin चा लिहिलेला syllabus.
                  if (widget.subject == null &&
                      all.isEmpty &&
                      books.isEmpty) ...[
                    const LearnSectionTitle('Class syllabus'),
                    SyllabusCard(classId: AppState.instance.classId),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  List<Widget> _body(List<_Chapter> all, List<_Book> books) {
    // Subject-wise गट (chapters + textbooks दोन्हीतून).
    final names = <String, String>{}; // normalized -> display name
    for (final c in all) {
      final n = c.subject.isEmpty ? 'Other' : c.subject;
      names.putIfAbsent(_norm(n), () => n);
    }
    for (final b in books) {
      if (b.subject.isEmpty) continue;
      names.putIfAbsent(_norm(b.subject), () => b.subject);
    }
    // Class चे सर्व subjects, textbook/chapters अजून नसले तरी.
    for (final n in _classSubjects(AppState.instance.className)) {
      names.putIfAbsent(_norm(n), () => n);
    }
    final keys = names.keys.toList()..sort();

    final selected = widget.subject;

    // पहिलं पान: फक्त subjects ची यादी.
    if (selected == null) {
      return [
        const LearnSectionTitle('Subjects'),
        for (final key in keys) _subjectTile(names[key]!, _chaptersOf(all, key)),
      ];
    }

    // Subject चं पान: textbook PDF आणि chapters.
    final key = _norm(selected);
    final chapters = _chaptersOf(all, key);

    return [
      if (chapters.isNotEmpty) _progressCard(chapters),
      const LearnSectionTitle('Textbook & chapters'),
      _subjectCard(
          books.where((b) => _norm(b.subject) == key).toList(), chapters),
    ];
  }

  // नावं Admin panel मधल्या subject buttons प्रमाणेच (म्हणजे data जुळतो).
  List<String> _classSubjects(String className) {
    final n = className.toLowerCase().trim();
    if (n.startsWith('nursery') || n.startsWith('lkg') || n.startsWith('ukg')) {
      return const ['English', 'Maths', 'Marathi', 'Rhymes', 'Art & Craft'];
    }
    final std = int.tryParse(RegExp(r'\d+').stringMatch(n) ?? '');
    if (std == null) return const [];
    if (std <= 2) {
      return const ['English', 'Maths', 'Marathi', 'EVS', 'Art & Craft'];
    }
    return const ['English', 'Maths', 'Marathi', 'Hindi', 'EVS'];
  }

  List<_Chapter> _chaptersOf(List<_Chapter> all, String key) => all
      .where((c) => _norm(c.subject.isEmpty ? 'Other' : c.subject) == key)
      .toList()
    ..sort((a, b) => _num(a.number).compareTo(_num(b.number)));

  Widget _progressCard(List<_Chapter> chapters) {
    final done = chapters.where((c) => c.completed).length;
    return LearnCard(
      padding: const EdgeInsets.all(16),
      child: LearnBar(
        label: 'Chapters completed',
        pct: chapters.isEmpty ? 0 : done * 100 ~/ chapters.length,
        detail: '$done/${chapters.length}',
      ),
    );
  }

  Widget _subjectTile(String name, List<_Chapter> chapters) {
    final done = chapters.where((c) => c.completed).length;
    return LearnCard(
      onTap: () => _open(ParentSyllabusScreen(subject: name)),
      child: Row(
        children: [
          const LearnIconBox(Icons.menu_book_rounded,
              fg: ParentColors.primary, bg: ParentColors.tint),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: ParentColors.dark,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  chapters.isEmpty
                      ? 'Not added yet'
                      : '$done/${chapters.length} chapters completed',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: ParentColors.muted,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: ParentColors.muted),
        ],
      ),
    );
  }

  // एका subject चा card: प्रत्येक Textbook (PDF button सह) आणि त्याचे chapters.
  Widget _subjectCard(List<_Book> books, List<_Chapter> chapters) {
    final bookKeys = {for (final b in books) _norm(b.name)};

    // Textbook document नसलेले chapters textbook नावानुसार गटात.
    final orphanGroups = <String, List<_Chapter>>{};
    for (final c in chapters) {
      if (bookKeys.contains(_norm(c.textbook))) continue;
      orphanGroups.putIfAbsent(c.textbook, () => []).add(c);
    }

    final blocks = <Widget>[
      for (final b in books)
        _bookBlock(
          b.name.isEmpty ? 'Textbook' : b.name,
          b.url,
          chapters.where((c) => _norm(c.textbook) == _norm(b.name)).toList(),
        ),
      for (final e in orphanGroups.entries)
        _bookBlock(e.key.isEmpty ? 'Textbook' : e.key, '', e.value),
    ];

    return LearnCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (blocks.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'School ने अजून textbook टाकलेलं नाही.',
                style: TextStyle(fontSize: 12, color: ParentColors.muted),
              ),
            ),
          ...blocks,
        ],
      ),
    );
  }

  Widget _bookBlock(String name, String url, List<_Chapter> chapters) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                url.isEmpty
                    ? Icons.menu_book_rounded
                    : Icons.picture_as_pdf_rounded,
                size: 20,
                color: url.isEmpty ? ParentColors.muted : Colors.red.shade400,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  name,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: ParentColors.dark,
                  ),
                ),
              ),
              if (url.isNotEmpty)
                TextButton(
                  onPressed: () => _openPdf(url),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('Open'),
                ),
            ],
          ),
          const SizedBox(height: 4),
          // textbook आणि पहिल्या chapter मधली रेघ.
          if (chapters.isNotEmpty)
            const Divider(height: 1, color: ParentColors.border),
          for (var i = 0; i < chapters.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: ParentColors.border),
            _chapterRow(chapters[i]),
          ],
        ],
      ),
    );
  }

  // Teacher चा homework फोटो app मध्येच उघडतो; इतर link बाहेर उघडते.
  void _openFile(String url) {
    if (!url.startsWith('data:image')) {
      _openPdf(url);
      return;
    }
    final bytes = base64Decode(url.substring(url.indexOf(',') + 1));
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: InteractiveViewer(child: Image.memory(bytes))),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chapterRow(_Chapter c) {
    final chips = _linkedChips(c);
    String? note;
    final started =
    c.startedOn == null ? '' : 'Started ${learnShortDate(c.startedOn)}';
    if (c.completed) {
      var when = c.completedOn == null
          ? 'Completed'
          : 'Completed ${learnShortDate(c.completedOn)}';
      if (c.completedBy.isNotEmpty) when = '$when · ${c.completedBy}';
      note = started.isEmpty ? when : '$started\n$when';
    } else if (c.inProgress) {
      note = started.isEmpty ? 'In progress' : 'In progress · $started';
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
              border: c.inProgress
                  ? Border.all(color: Colors.orange, width: 2)
                  : null,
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
                      style: TextStyle(
                        fontSize: 11,
                        color: c.completed
                            ? kLearnGreen
                            : Colors.orange.shade800,
                      ),
                    ),
                  ),
                if (chips.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(spacing: 6, runSpacing: 6, children: chips),
                  ),
                // Teacher ने chapter पूर्ण केल्यावर लिहिलेला Homework / Note.
                if (c.completed &&
                    (c.homework.isNotEmpty ||
                        c.note.isNotEmpty ||
                        c.fileUrl.isNotEmpty))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: ParentColors.tint,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (c.homework.isNotEmpty)
                            Text(
                              'Homework: ${c.homework}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: ParentColors.dark,
                              ),
                            ),
                          if (c.homework.isNotEmpty && c.note.isNotEmpty)
                            const SizedBox(height: 6),
                          if (c.note.isNotEmpty)
                            Text(
                              'Note: ${c.note}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: ParentColors.dark,
                              ),
                            ),
                          if (c.fileUrl.isNotEmpty)
                            TextButton.icon(
                              onPressed: () => _openFile(c.fileUrl),
                              icon: const Icon(Icons.attach_file_rounded, size: 18),
                              label: Text(c.fileName.isEmpty ? 'Open file' : c.fileName,
                                  overflow: TextOverflow.ellipsis),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (!c.completed)
            LearnChip(c.inProgress ? 'In progress' : 'Pending',
                fg: kLearnOrange, bg: kLearnOrangeBg),
        ],
      ),
    );
  }
}