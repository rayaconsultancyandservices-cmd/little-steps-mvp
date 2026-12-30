import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/app_card.dart';
import '../widgets/page_app_bar.dart';

/// Teacher -> Syllabus tab.
///
/// Flow:
///   1) Class list    - Teacher ला Admin ने दिलेली class.
///   2) Class उघडली   - त्या class मधले Teacher ला दिलेले subjects.
///   3) Subject उघडला - वर Textbooks आणि PDF (Open बटण),
///                      खाली Chapters ची यादी (Done, Homework & note).
///
/// Data (Admin ने टाकलेला, Teacher फक्त वाचतो):
///   classes/{classId}/syllabusFiles/{id}     subject, textbookName, url
///   classes/{classId}/syllabusChapters/{id}  subject, textbookName,
///                                            chapterNumber, chapterTitle
/// Teacher लिहितो (chapter document मध्ये):
///   status ('pending' | 'in_progress' | 'completed'), startedOn, startedBy, completedOn, completedBy,
///   homework, chapterNote, noteUpdatedOn, noteUpdatedBy
class SyllabusScreen extends StatefulWidget {
  const SyllabusScreen({super.key});

  @override
  State<SyllabusScreen> createState() => _SyllabusScreenState();
}

// ---------------------------------------------------------------------
// models + helpers
// ---------------------------------------------------------------------
String _norm(String v) =>
    v.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

int _num(String v) => int.tryParse(v) ?? 0;

/// Home screen सारखाच background color.
const _homeBackground = Color(0xFFF4F7F8);

/// Syllabus च्या तिन्ही screens साठी: cream header + फिकट background.
class _PageScaffold extends StatelessWidget {
  const _PageScaffold({required this.appBar, required this.body});

  final PreferredSizeWidget appBar;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        appBarTheme: theme.appBarTheme.copyWith(
          backgroundColor: AppColors.background, // Class Learning सारखा header
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
        ),
      ),
      child: Scaffold(
        backgroundColor: _homeBackground,
        appBar: appBar,
        body: body,
      ),
    );
  }
}

/// Subject च्या ओळीत उजवीकडे दिसणारा छोटा मजकूर.
String _countLabel(int chapters, int books) {
  if (chapters > 0) return '$chapters ${chapters == 1 ? 'chapter' : 'chapters'}';
  if (books > 0) return '$books ${books == 1 ? 'textbook' : 'textbooks'}';
  return 'Not added';
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _date(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

class _Chapter {
  _Chapter({
    required this.id,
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

  final String id;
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

  factory _Chapter.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    final on = m['completedOn'];
    final start = m['startedOn'];
    return _Chapter(
      id: d.id,
      subject: (m['subject'] ?? '').toString().trim(),
      textbook: (m['textbookName'] ?? '').toString().trim(),
      number: (m['chapterNumber'] ?? '').toString().trim(),
      title: (m['chapterTitle'] ?? '').toString().trim(),
      // `status` नसेल (जुने chapters) तर pending समजायचं.
      completed: (m['status'] ?? 'pending') == 'completed',
      inProgress: m['status'] == 'in_progress',
      startedOn: start is Timestamp ? start.toDate() : null,
      completedOn: on is Timestamp ? on.toDate() : null,
      completedBy: (m['completedBy'] ?? '').toString(),
      homework: (m['homework'] ?? '').toString().trim(),
      note: (m['chapterNote'] ?? '').toString().trim(),
      fileName: (m['homeworkFileName'] ?? '').toString(),
      fileUrl: (m['homeworkFileUrl'] ?? '').toString(),
    );
  }

  String get displayTitle => title.isEmpty ? 'Chapter $number' : title;
}

class _Book {
  _Book({required this.id, required this.subject, required this.name, required this.url});

  final String id;
  final String subject;
  final String name;
  final String url;

  factory _Book.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    var name = (m['textbookName'] ?? '').toString().trim();
    // जुन्या documents मध्ये textbookName नसतं; तेव्हा fileName.
    if (name.isEmpty) name = (m['fileName'] ?? '').toString().trim();
    return _Book(
      id: d.id,
      subject: (m['subject'] ?? '').toString().trim(),
      name: name,
      url: (m['url'] ?? '').toString().trim(),
    );
  }
}

Future<void> _openPdf(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  var ok = false;
  if (uri != null) {
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not open the PDF.')),
    );
  }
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

// ---------------------------------------------------------------------
// पायरी 1: Class list
// ---------------------------------------------------------------------
class _SyllabusScreenState extends State<SyllabusScreen> {
  final AppState _s = AppState.instance;

  // classId -> className
  late final Future<Map<String, String>> _classes = _loadClasses();

  Future<Map<String, String>> _loadClasses() async {
    final db = FirebaseFirestore.instance;
    // classId आणि classIds दोन्ही Firestore मधून ताजे वाचतो. AppState मधला
    // classId login च्या वेळचा असल्यामुळे जुनी class (उदा. Nursery A) दाखवू शकतो.
    final user = await db.collection('users').doc(_s.uid).get();
    final data = user.data() ?? const <String, dynamic>{};
    final mainId = (data['classId'] ?? '').toString();
    final ids = <String>{if (mainId.isNotEmpty) mainId};
    final raw = data['classIds'];
    if (raw is Iterable) {
      ids.addAll(raw.map((e) => e.toString()).where((e) => e.isNotEmpty));
    }

    final result = <String, String>{};
    for (final id in ids) {
      var name = id == _s.classId ? _s.className : '';
      try {
        final doc = await db.collection('classes').doc(id).get();
        // delete झालेली class यादीत नको.
        if (!doc.exists) continue;
        name = (doc.data()?['className'] ?? name).toString();
      } catch (_) {
        // rules publish नसतील तर नावाऐवजी id दिसेल.
      }
      result[id] = name.isEmpty ? id : name;
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    return _PageScaffold(
      appBar: buildPageAppBar(
        title: 'Syllabus',
        subtitle: 'My classes',
        onBack: () => Navigator.of(context).pop(),
      ),
      body: FutureBuilder<Map<String, String>>(
        future: _classes,
        builder: (context, snap) {
          if (snap.hasError) {
            return _message(Icons.error_outline, 'Could not load',
                'Could not load classes. Check your internet.');
          }
          final classes = snap.data;
          if (classes == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (classes.isEmpty) {
            return _message(Icons.school_outlined, 'No class assigned',
                'Your classes will appear here once the Admin assigns them.');
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final c in classes.entries)
                _navTile(
                  icon: Icons.school_rounded,
                  title: c.value,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _ClassSubjectsScreen(
                        classId: c.key,
                        className: c.value,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

Widget _navTile({
  required IconData icon,
  required String title,
  String subtitle = '',
  required VoidCallback onTap,
}) {
  return AppCard(
    padding: EdgeInsets.zero,
    margin: const EdgeInsets.only(bottom: 10),
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, size: 22, color: AppColors.primary),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
              ),
              if (subtitle.isNotEmpty)
                Text(
                  subtitle,
                  style: const TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right_rounded,
                  size: 22, color: AppColors.muted),
            ],
          ),
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------
class _ClassSubjectsScreen extends StatefulWidget {
  const _ClassSubjectsScreen({required this.classId, required this.className});

  final String classId;
  final String className;

  @override
  State<_ClassSubjectsScreen> createState() => _ClassSubjectsScreenState();
}

class _ClassSubjectsScreenState extends State<_ClassSubjectsScreen> {
  final AppState _s = AppState.instance;

  late final DocumentReference<Map<String, dynamic>> _class =
  FirebaseFirestore.instance.collection('classes').doc(widget.classId);
  late final CollectionReference<Map<String, dynamic>> _chaptersCol =
  _class.collection('syllabusChapters');
  late final CollectionReference<Map<String, dynamic>> _filesCol =
  _class.collection('syllabusFiles');
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _chaptersStream =
  _chaptersCol.snapshots();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _filesStream =
  _filesCol.snapshots();

  // Admin ने दिलेले subjects: lowercase key -> नाव. null = load होत आहे.
  Map<String, String>? _assigned;

  @override
  void initState() {
    super.initState();
    _loadAssigned();
  }

  Future<void> _loadAssigned() async {
    final map = <String, String>{};
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(_s.uid)
          .get();
      final raw = doc.data()?['assignedSubjects'];
      if (raw is Iterable) {
        for (final e in raw) {
          final name = e.toString().trim();
          if (name.isNotEmpty) map[_norm(name)] = name;
        }
      }
    } catch (_) {
      // वाचता आलं नाही तर कुठलाही subject edit होणार नाही.
    }
    if (mounted) setState(() => _assigned = map);
  }

  @override
  Widget build(BuildContext context) {
    return _PageScaffold(
      appBar: buildPageAppBar(
        title: widget.className.isEmpty ? 'My class' : widget.className,
        subtitle: 'Subjects',
        onBack: () => Navigator.of(context).pop(),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _filesStream,
        builder: (context, fileSnap) {
          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _chaptersStream,
            builder: (context, chapSnap) {
              if (chapSnap.hasError || fileSnap.hasError) {
                return _message(Icons.error_outline, 'Could not load',
                    'Could not load the syllabus. Please contact the Admin.');
              }
              final assigned = _assigned;
              if (!chapSnap.hasData || !fileSnap.hasData || assigned == null) {
                return const Center(child: CircularProgressIndicator());
              }
              return _subjects(
                assigned,
                chapSnap.data!.docs.map(_Chapter.fromDoc).toList(),
                fileSnap.data!.docs.map(_Book.fromDoc).toList(),
              );
            },
          );
        },
      ),
    );
  }

  Widget _subjects(Map<String, String> assigned, List<_Chapter> chapters,
      List<_Book> books) {
    // Subject दिलेले नसतील तर class चे सर्व subjects (फक्त बघण्यासाठी).
    final names = <String, String>{...assigned};
    if (assigned.isEmpty) {
      for (final name in [
        ...chapters.map((c) => c.subject),
        ...books.map((b) => b.subject),
      ]) {
        if (name.isNotEmpty) names.putIfAbsent(_norm(name), () => name);
      }
    }
    if (names.isEmpty) {
      return _message(Icons.menu_book_outlined, 'No subjects yet',
          'Subjects will appear here once the Admin assigns them.');
    }
    final keys = names.keys.toList()..sort();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final key in keys)
          _navTile(
            icon: Icons.menu_book_rounded,
            title: names[key]!,
            subtitle: _countLabel(
              chapters.where((c) => _norm(c.subject) == key).length,
              books.where((b) => _norm(b.subject) == key).length,
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => _SubjectScreen(
                  subject: names[key]!,
                  chaptersCol: _chaptersCol,
                  filesCol: _filesCol,
                  canEdit: assigned.containsKey(key),
                  teacherName: _s.teacherName,
                  className: widget.className,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// पायरी 3: एका subject चे Chapters, Textbooks, Done, Homework & note
// ---------------------------------------------------------------------
class _SubjectScreen extends StatefulWidget {
  const _SubjectScreen({
    required this.subject,
    required this.chaptersCol,
    required this.filesCol,
    required this.canEdit,
    required this.teacherName,
    required this.className,
  });

  final String subject;
  final CollectionReference<Map<String, dynamic>> chaptersCol;
  final CollectionReference<Map<String, dynamic>> filesCol;
  final bool canEdit;
  final String teacherName;
  final String className;

  @override
  State<_SubjectScreen> createState() => _SubjectScreenState();
}

class _SubjectScreenState extends State<_SubjectScreen> {
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _chaptersStream =
  widget.chaptersCol.snapshots();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _filesStream =
  widget.filesCol.snapshots();

  // दोनदा tap होऊ नये म्हणून सध्या save होत असलेले chapter ids.
  final Set<String> _busy = {};

  void _snack(String text, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));
  }

  void _error(Object e) {
    if (e is FirebaseException && e.code == 'permission-denied') {
      _snack('Permission denied. Please contact the Admin.');
    } else if (e is FirebaseException) {
      _snack('Could not save: ${e.message ?? e.code}');
    } else {
      _snack('Could not save: $e');
    }
  }

  /// Teacher ने chapter शिकवायला सुरुवात केली (start = false म्हणजे Undo).
  Future<void> _setStarted(_Chapter c, bool start) async {
    if (_busy.contains(c.id)) return;
    setState(() => _busy.add(c.id));
    try {
      await widget.chaptersCol.doc(c.id).update(
        start
            ? {
          'status': 'in_progress',
          'startedOn': Timestamp.now(),
          'startedBy': widget.teacherName,
        }
            : {
          'status': 'pending',
          'startedOn': FieldValue.delete(),
          'startedBy': FieldValue.delete(),
        },
      );
      final label = c.number.isEmpty ? 'Chapter' : 'Chapter ${c.number}';
      _snack(start ? '$label is now in progress' : '$label set back to pending');
    } catch (e) {
      _error(e);
    } finally {
      if (mounted) setState(() => _busy.remove(c.id));
    }
  }

  /// Chapter पूर्ण झाल्यावर लगेच Homework / note ची sheet उघडते.
  Future<void> _complete(_Chapter c) async {
    final saved = await _setDone(c, true);
    if (saved && mounted) await _editHomework(c);
  }

  Future<bool> _setDone(_Chapter c, bool done) async {
    if (_busy.contains(c.id)) return false;
    setState(() => _busy.add(c.id));
    try {
      await widget.chaptersCol.doc(c.id).update(
        done
            ? {
          'status': 'completed',
          'completedOn': Timestamp.now(),
          'completedBy': widget.teacherName,
        }
            : {
          // सुरू केलेली तारीख असेल तर पुन्हा In progress.
          'status': c.startedOn == null ? 'pending' : 'in_progress',
          'completedOn': FieldValue.delete(),
          'completedBy': FieldValue.delete(),
        },
      );
      final label = c.number.isEmpty ? 'Chapter' : 'Chapter ${c.number}';
      _snack(done ? '$label marked as completed' : '$label reopened');
      return true;
    } catch (e) {
      _error(e);
      return false;
    } finally {
      if (mounted) setState(() => _busy.remove(c.id));
    }
  }

  Future<void> _editHomework(_Chapter c) async {
    final result = await showModalBottomSheet<_SheetResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _HomeworkSheet(
        title: c.displayTitle,
        homework: c.homework,
        note: c.note,
        fileName: c.fileName,
      ),
    );
    if (result == null) return;

    setState(() => _busy.add(c.id));
    try {
      final data = <String, Object>{
        'homework': result.homework,
        'chapterNote': result.note,
        'noteUpdatedOn': Timestamp.now(),
        'noteUpdatedBy': widget.teacherName,
      };
      // Storage शिवाय: फोटो base64 म्हणून chapter मध्येच save होतो.
      final photo = result.photo;
      if (photo != null) {
        data['homeworkFileUrl'] = 'data:image/jpeg;base64,${base64Encode(photo)}';
        data['homeworkFileName'] = 'Homework photo';
      } else if (result.removePhoto) {
        data['homeworkFileUrl'] = '';
        data['homeworkFileName'] = '';
      }
      await widget.chaptersCol.doc(c.id).update(data);
      _snack('Homework & note saved. Parents can see it now.');
    } catch (e) {
      _error(e);
    } finally {
      if (mounted) setState(() => _busy.remove(c.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return _PageScaffold(
      appBar: buildPageAppBar(
        title: widget.subject,
        subtitle: widget.className.isEmpty ? null : widget.className,
        onBack: () => Navigator.of(context).pop(),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _filesStream,
        builder: (context, fileSnap) {
          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _chaptersStream,
            builder: (context, chapSnap) {
              if (fileSnap.hasError || chapSnap.hasError) {
                return _message(Icons.error_outline, 'Could not load',
                    'Could not load the syllabus. Please contact the Admin.');
              }
              if (!fileSnap.hasData || !chapSnap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final key = _norm(widget.subject);
              final books = fileSnap.data!.docs
                  .map(_Book.fromDoc)
                  .where((b) => _norm(b.subject) == key)
                  .toList()
                ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
              final chapters = chapSnap.data!.docs
                  .map(_Chapter.fromDoc)
                  .where((c) => _norm(c.subject) == key)
                  .toList()
                ..sort((a, b) => _num(a.number).compareTo(_num(b.number)));

              if (books.isEmpty && chapters.isEmpty) {
                return _message(Icons.menu_book_outlined, 'Nothing added yet',
                    'The Admin has not added textbooks or chapters for this subject yet.');
              }

              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (!widget.canEdit)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12, left: 4, right: 4),
                      child: Text(
                        'This subject is not assigned to you, so you can only view it.',
                        style: TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    ),
                  _heading('Textbooks & PDF'),
                  if (books.isEmpty)
                    _emptyCard('No textbook added yet.'),
                  for (final b in books) _bookCard(b),
                  const SizedBox(height: 8),
                  _heading('Chapters'),
                  _chapterList(chapters),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _heading(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: AppColors.text,
        ),
      ),
    );
  }

  Widget _emptyCard(String text) {
    return AppCard(
      child: Text(
        text,
        style: const TextStyle(fontSize: 12, color: AppColors.muted),
      ),
    );
  }

  Widget _chapterList(List<_Chapter> chapters) {
    if (chapters.isEmpty) return _emptyCard('No chapters added yet.');
    // एकच textbook असेल तर प्रत्येक chapter खाली त्याचं नाव पुन्हा नको.
    final showBook = chapters.map((c) => c.textbook).toSet().length > 1;
    return Column(
      children: [
        for (final c in chapters)
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            margin: const EdgeInsets.only(bottom: 8),
            child: _chapterRow(c, showBook),
          ),
      ],
    );
  }

  Widget _bookCard(_Book b) {
    final hasPdf = b.url.isNotEmpty;
    return AppCard(
      child: Row(
        children: [
          Icon(
            hasPdf ? Icons.picture_as_pdf_rounded : Icons.menu_book_rounded,
            color: hasPdf ? Colors.red.shade400 : AppColors.muted,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              b.name,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
          ),
          if (hasPdf) ...[
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () => _openPdf(context, b.url),
              style: OutlinedButton.styleFrom(
                // theme मधली मोठी minimum size इथे लागू होऊ नये.
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              child: const Text('Open'),
            ),
          ],
        ],
      ),
    );
  }

  // Start / Complete साठी लहान button (theme मधला मोठा size इथे नको).
  static final ButtonStyle _smallButton = FilledButton.styleFrom(
    minimumSize: const Size(60, 30),
    padding: const EdgeInsets.symmetric(horizontal: 10),
    tapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
    textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
  );

  Widget _chapterRow(_Chapter c, bool showBook) {
    final busy = _busy.contains(c.id);
    final hasText = c.homework.isNotEmpty ||
        c.note.isNotEmpty ||
        c.fileName.isNotEmpty;

    final started =
    c.startedOn == null ? '' : 'Started on ${_date(c.startedOn!)}';
    var status = 'Pending';
    if (c.completed) {
      final done = c.completedOn == null
          ? 'Completed'
          : 'Completed on ${_date(c.completedOn!)}';
      status = started.isEmpty ? done : '$started\n$done';
    } else if (c.inProgress) {
      status = started.isEmpty ? 'In progress' : 'In progress\n$started';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.completed ? AppColors.primary : AppColors.orangeLight,
                border: c.inProgress
                    ? Border.all(color: Colors.orange, width: 2)
                    : null,
                shape: BoxShape.circle,
              ),
              child: c.completed
                  ? const Icon(Icons.check, size: 15, color: Colors.white)
                  : Text(
                c.number.isEmpty ? '-' : c.number,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // नाव नेहमी एका ओळीत; फार लांब असेल तर अक्षर थोडं लहान होतं.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      c.displayTitle,
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.text,
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    showBook && c.textbook.isNotEmpty
                        ? '${c.textbook} • $status'
                        : status,
                    style: TextStyle(
                      fontSize: 11,
                      color: c.completed
                          ? AppColors.primary
                          : c.inProgress
                          ? Colors.orange.shade800
                          : AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (!widget.canEdit)
              const SizedBox.shrink()
            else if (busy)
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else if (c.completed)
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, color: AppColors.muted),
                  iconSize: 20,
                  style: IconButton.styleFrom(
                    minimumSize: const Size(28, 32),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  tooltip: 'More',
                  padding: EdgeInsets.zero,
                  onSelected: (value) {
                    if (value == 'undo') {
                      _setDone(c, false);
                    } else {
                      _editHomework(c);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'homework',
                      child: Text(
                        hasText ? 'Edit homework / note' : 'Add homework / note',
                      ),
                    ),
                    const PopupMenuItem(value: 'undo', child: Text('Undo')),
                  ],
                )
              else if (c.inProgress) ...[
                  FilledButton(
                    onPressed: () => _complete(c),
                    style: _smallButton,
                    child: const Text('Complete'),
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert, color: AppColors.muted),
                    iconSize: 20,
                    style: IconButton.styleFrom(
                      minimumSize: const Size(28, 32),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    tooltip: 'More',
                    padding: EdgeInsets.zero,
                    onSelected: (_) => _setStarted(c, false),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'undo', child: Text('Undo start')),
                    ],
                  ),
                ] else
                  FilledButton.tonal(
                    onPressed: () => _setStarted(c, true),
                    style: _smallButton,
                    child: const Text('Start'),
                  ),
          ],
        ),
      ],
    );
  }
}

// Homework + note लिहिण्यासाठी bottom sheet.
class _SheetResult {
  _SheetResult(this.homework, this.note, this.photo, this.removePhoto);
  final String homework;
  final String note;
  final Uint8List? photo;
  final bool removePhoto;
}

class _HomeworkSheet extends StatefulWidget {
  const _HomeworkSheet({
    required this.title,
    required this.homework,
    required this.note,
    required this.fileName,
  });

  final String title;
  final String homework;
  final String note;
  final String fileName;

  @override
  State<_HomeworkSheet> createState() => _HomeworkSheetState();
}

class _HomeworkSheetState extends State<_HomeworkSheet> {
  late final TextEditingController _hw =
  TextEditingController(text: widget.homework);
  late final TextEditingController _note =
  TextEditingController(text: widget.note);

  // Firestore document 1 MB पेक्षा मोठा होऊ शकत नाही.
  static const _maxBytes = 600000;
  Uint8List? _photo;
  late String _fileName = widget.fileName;
  String? _fileError;

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final picked = await ImagePicker().pickImage(
          source: source, maxWidth: 1280, maxHeight: 1280, imageQuality: 60);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() {
        if (bytes.length > _maxBytes) {
          _fileError = 'This photo is too large. Please choose another.';
        } else {
          _photo = bytes;
          _fileName = 'Homework photo';
          _fileError = null;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _fileError = 'Could not add the photo.');
    }
  }

  void _save() {
    Navigator.of(context).pop(_SheetResult(
      _hw.text.trim(),
      _note.text.trim(),
      _photo,
      widget.fileName.isNotEmpty && _fileName.isEmpty,
    ));
  }

  @override
  void dispose() {
    _hw.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        16 +
            MediaQuery.of(context).viewInsets.bottom +
            // खालच्या navigation bar मागे buttons लपू नयेत.
            MediaQuery.of(context).viewPadding.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.text,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Parents will see the homework and note in the parent app.',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _hw,
              minLines: 2,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Homework for this chapter',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _pickPhoto(ImageSource.camera),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                  icon: const Icon(Icons.photo_camera_outlined, size: 18),
                  label: const Text('Camera'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _pickPhoto(ImageSource.gallery),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                  icon: const Icon(Icons.image_outlined, size: 18),
                  label: const Text('Photo'),
                ),
              ],
            ),
            if (_fileName.isNotEmpty)
              Row(
                children: [
                  const Icon(Icons.attach_file_rounded, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(_fileName,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  IconButton(
                    tooltip: 'Remove photo',
                    onPressed: () => setState(() {
                      _photo = null;
                      _fileName = '';
                    }),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                ],
              ),
            if (_fileError != null)
              Text(_fileError!,
                  style: const TextStyle(fontSize: 12, color: Colors.red)),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              minLines: 2,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Note / text for this chapter',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _save,
                    child: const Text('Save'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}