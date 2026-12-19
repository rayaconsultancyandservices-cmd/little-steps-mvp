import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/class_syllabus.dart';
import 'admin_learning_models.dart' show kSubjects;
import 'admin_state.dart';
import 'admin_widgets.dart';

/// Admin web panel -> Syllabus tab.
///
/// Flow:  Board (CBSE / State Board)  ->  Class  ->  Subject PDF link
///        + (optional) written syllabus.
///
/// PDF Google Drive (किंवा इतर कुठेही) वर ठेवून त्याची share link इथे जोडायची.
/// Firebase Storage / Blaze plan लागत नाही.
///
/// Firestore:
///   classes/{classId}.board                      'CBSE' | 'State Board'
///   classes/{classId}.syllabus                   written syllabus (text)
///   classes/{classId}/syllabusFiles/{subjectKey} subject, board, url, fileName
class AdminSyllabusScreen extends StatefulWidget {
  const AdminSyllabusScreen({super.key});

  @override
  State<AdminSyllabusScreen> createState() => _AdminSyllabusScreenState();
}

class _AdminSyllabusScreenState extends State<AdminSyllabusScreen> {
  static const _boards = ['CBSE', 'State Board'];

  final _db = FirebaseFirestore.instance;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _boardSub;

  /// classId -> साठवलेला board ('' = अजून ठरवलेला नाही).
  Map<String, String> _boardOf = {};

  String? _board;
  String? _classId;

  /// SyllabusField मधून आलेला नवीन मजकूर. null = काही बदललेलं नाही.
  String? _draft;
  bool _saving = false;

  /// Save नंतर SyllabusField पुन्हा load व्हावा म्हणून key बदलतो.
  int _reload = 0;

  @override
  void initState() {
    super.initState();
    _boardSub = _db.collection('classes').snapshots().listen(
          (snap) {
        if (!mounted) return;
        setState(() {
          _boardOf = {
            for (final d in snap.docs)
              d.id: (d.data()['board'] ?? '').toString(),
          };
        });
      },
      onError: (_) {},
    );
  }

  @override
  void dispose() {
    _boardSub?.cancel();
    super.dispose();
  }

  // -------------------------------------------------------------------
  // helpers
  // -------------------------------------------------------------------
  static String _subjectKey(String subject) =>
      subject.trim().replaceAll(RegExp(r'[/\\\s&]+'), '_');

  bool _boardUnset(String classId) => !_boards.contains(_boardOf[classId] ?? '');

  /// निवडलेल्या Board ला दिसणारे वर्ग: त्या board चे + board न ठरवलेले.
  List<AdminClass> _visibleClasses() {
    final b = _board;
    if (b == null) return const [];
    return [
      for (final c in AdminState.instance.classes)
        if (_boardUnset(c.id) || _boardOf[c.id] == b) c,
    ];
  }

  /// वर्गावर निवडलेला board साठवतो (आधी नसेल किंवा वेगळा असेल तर).
  Future<void> _ensureBoard(String classId) async {
    final b = _board;
    if (b == null || _boardOf[classId] == b) return;
    await _db
        .collection('classes')
        .doc(classId)
        .set({'board': b}, SetOptions(merge: true));
  }

  CollectionReference<Map<String, dynamic>> _files(String classId) =>
      _db.collection('classes').doc(classId).collection('syllabusFiles');

  // -------------------------------------------------------------------
  // written syllabus
  // -------------------------------------------------------------------
  bool get _canSave {
    final id = _classId;
    if (id == null || _saving) return false;
    return _draft != null || _boardUnset(id);
  }

  Future<void> _saveText() async {
    final id = _classId;
    if (id == null || !_canSave) return;
    final text = _draft;
    setState(() => _saving = true);
    try {
      if (text != null) await saveClassSyllabus(id, text);
      await _ensureBoard(id);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _draft = null;
        _reload++;
      });
      adminSnack(context, 'Syllabus saved.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      adminSnack(context, 'Could not save the syllabus: $e', error: true);
    }
  }

  // -------------------------------------------------------------------
  // PDF link add / change / view / delete
  // -------------------------------------------------------------------
  static String? _validateLink(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Required';
    final u = Uri.tryParse(t);
    if (u == null ||
        !(u.scheme == 'https' || u.scheme == 'http') ||
        u.host.isEmpty) {
      return 'Enter a full link starting with https://';
    }
    return null;
  }

  Future<void> _addLink(String subject, Map<String, dynamic>? existing) async {
    final id = _classId;
    final board = _board;
    if (id == null || board == null) return;

    final formKey = GlobalKey<FormState>();
    final url = TextEditingController(text: (existing?['url'] ?? '').toString());
    final title =
    TextEditingController(text: (existing?['fileName'] ?? '').toString());

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text('$subject syllabus PDF link',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        content: SizedBox(
          width: 460,
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: url,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'PDF link',
                    hintText: 'https://drive.google.com/file/d/…',
                  ),
                  validator: _validateLink,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: title,
                  decoration: const InputDecoration(
                    labelText: 'Title (optional)',
                    hintText: 'e.g. Maths Std 5 syllabus',
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Tip: upload the PDF to Google Drive, then Share → '
                      '"Anyone with the link" → Viewer, and paste the link here.',
                  style: TextStyle(fontSize: 12, color: AdminColors.muted),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: const Text('Save link'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final link = url.text.trim();
    final name = title.text.trim();
    try {
      await _files(id).doc(_subjectKey(subject)).set({
        'subject': subject,
        'board': board,
        'classId': id,
        'url': link,
        'fileName': name.isEmpty ? '$subject syllabus' : name,
        'uploadedAt': FieldValue.serverTimestamp(),
        'uploadedBy': AdminState.instance.adminEmail,
      });
      await _ensureBoard(id);
      if (mounted) adminSnack(context, '$subject PDF link saved.');
    } catch (e) {
      if (mounted) adminSnack(context, 'Could not save the link: $e', error: true);
    }
  }

  Future<void> _view(String url) async {
    final uri = Uri.tryParse(url);
    var ok = false;
    if (uri != null) {
      try {
        ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
    if (!ok && mounted) {
      adminSnack(context, 'Could not open the link.', error: true);
    }
  }

  Future<void> _delete(String subject) async {
    final id = _classId;
    if (id == null) return;
    final ok = await adminConfirm(
      context,
      title: 'Remove $subject PDF link?',
      message: 'Parents and the teacher will no longer see this PDF.',
      confirmText: 'Remove',
    );
    if (!ok) return;
    try {
      await _files(id).doc(_subjectKey(subject)).delete();
      if (mounted) adminSnack(context, '$subject PDF link removed.');
    } catch (e) {
      if (mounted) adminSnack(context, 'Could not remove: $e', error: true);
    }
  }

  // -------------------------------------------------------------------
  // Textbook + chapter-wise syllabus
  // Each class document represents its own division, so progress remains
  // independent for (for example) Standard 5-A and Standard 5-B.
  // -------------------------------------------------------------------
  CollectionReference<Map<String, dynamic>> _chapters(String classId) =>
      _db.collection('classes').doc(classId).collection('syllabusChapters');

  Future<void> _editChapter({
    String? documentId,
    Map<String, dynamic>? existing,
  }) async {
    final classId = _classId;
    final board = _board;
    if (classId == null || board == null) return;

    final formKey = GlobalKey<FormState>();
    final textbook = TextEditingController(
      text: (existing?['textbookName'] ?? '').toString(),
    );
    final number = TextEditingController(
      text: (existing?['chapterNumber'] ?? '').toString(),
    );
    final title = TextEditingController(
      text: (existing?['chapterTitle'] ?? '').toString(),
    );
    final description = TextEditingController(
      text: (existing?['description'] ?? '').toString(),
    );
    String subject = (existing?['subject'] ?? kSubjects.first).toString();
    if (!kSubjects.contains(subject)) subject = kSubjects.first;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          title: Text(
            documentId == null ? 'Add textbook chapter' : 'Edit textbook chapter',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      value: subject,
                      decoration: const InputDecoration(labelText: 'Subject'),
                      items: [
                        for (final item in kSubjects)
                          DropdownMenuItem(value: item, child: Text(item)),
                      ],
                      onChanged: (value) {
                        if (value != null) setDialogState(() => subject = value);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: textbook,
                      decoration: const InputDecoration(labelText: 'Textbook name'),
                      validator: (v) => (v ?? '').trim().isEmpty ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: number,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Chapter number'),
                      validator: (v) => (v ?? '').trim().isEmpty ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: title,
                      decoration: const InputDecoration(labelText: 'Chapter title'),
                      validator: (v) => (v ?? '').trim().isEmpty ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: description,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Chapter description (optional)',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) Navigator.pop(ctx, true);
              },
              child: const Text('Save chapter'),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      try {
        AdminClass? classInfo;
        for (final item in AdminState.instance.classes) {
          if (item.id == classId) {
            classInfo = item;
            break;
          }
        }
        final ref = documentId == null
            ? _chapters(classId).doc()
            : _chapters(classId).doc(documentId);
        await ref.set({
          'board': board,
          'classId': classId,
          'className': classInfo?.className ?? '',
          'subject': subject,
          'textbookName': textbook.text.trim(),
          'chapterNumber': number.text.trim(),
          'chapterTitle': title.text.trim(),
          'description': description.text.trim(),
          if (documentId == null) 'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedBy': AdminState.instance.adminEmail,
        }, SetOptions(merge: true));
        if (mounted) adminSnack(context, 'Chapter saved successfully.');
      } catch (e) {
        if (mounted) adminSnack(context, 'Could not save chapter: $e', error: true);
      }
    }

    textbook.dispose();
    number.dispose();
    title.dispose();
    description.dispose();
  }

  Future<void> _deleteChapter(String classId, String documentId) async {
    final ok = await adminConfirm(
      context,
      title: 'Delete this chapter?',
      message: 'This chapter will be removed from the selected class syllabus.',
      confirmText: 'Delete',
    );
    if (!ok) return;
    try {
      await _chapters(classId).doc(documentId).delete();
      if (mounted) adminSnack(context, 'Chapter deleted.');
    } catch (e) {
      if (mounted) adminSnack(context, 'Could not delete chapter: $e', error: true);
    }
  }

  Widget _chapterSyllabusCard(String classId) {
    return AdminCard(
      title: 'Textbooks & chapter-wise syllabus',
      trailing: FilledButton.icon(
        onPressed: () => _editChapter(),
        icon: const Icon(Icons.add_rounded, size: 18),
        label: const Text('Add chapter'),
      ),
      child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _chapters(classId).snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return const Text(
              'Could not load chapters. Check Firestore rules.',
              style: TextStyle(color: AdminColors.red),
            );
          }
          if (snap.connectionState == ConnectionState.waiting) {
            return const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          final docs = [...?snap.data?.docs];
          docs.sort((a, b) {
            final an = int.tryParse((a.data()['chapterNumber'] ?? '').toString()) ?? 0;
            final bn = int.tryParse((b.data()['chapterNumber'] ?? '').toString()) ?? 0;
            return an.compareTo(bn);
          });
          if (docs.isEmpty) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: EmptyState(
                'No chapters added yet. Add textbook name and chapter details.',
                icon: Icons.menu_book_rounded,
              ),
            );
          }
          return Column(
            children: [
              for (var i = 0; i < docs.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                Builder(builder: (context) {
                  final data = docs[i].data();
                  final subject = (data['subject'] ?? '').toString();
                  final chapterNo = (data['chapterNumber'] ?? '').toString();
                  final chapterTitle = (data['chapterTitle'] ?? '').toString();
                  final book = (data['textbookName'] ?? '').toString();
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: AdminColors.primary.withOpacity(.10),
                      child: Text(chapterNo, style: const TextStyle(
                        color: AdminColors.primary, fontWeight: FontWeight.w800,
                      )),
                    ),
                    title: Text(chapterTitle, style: const TextStyle(
                      color: AdminColors.dark, fontWeight: FontWeight.w800,
                    )),
                    subtitle: Text('$subject · $book'),
                    trailing: Wrap(
                      spacing: 0,
                      children: [
                        IconButton(
                          tooltip: 'Edit chapter',
                          onPressed: () => _editChapter(
                            documentId: docs[i].id,
                            existing: data,
                          ),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        IconButton(
                          tooltip: 'Delete chapter',
                          onPressed: () => _deleteChapter(classId, docs[i].id),
                          icon: const Icon(Icons.delete_outline_rounded,
                              color: AdminColors.red),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ],
          );
        },
      ),
    );
  }

  // -------------------------------------------------------------------
  // UI
  // -------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final classes = _visibleClasses();

    // निवडलेला वर्ग यादीतून गेला असेल तर निवड काढतो.
    if (_classId != null && !classes.any((c) => c.id == _classId)) {
      _classId = null;
      _draft = null;
    }

    return AdminPage(
      title: 'Syllabus',
      subtitle:
      'Choose a board, pick a class, then add subject-wise syllabus PDF links.',
      actions: [
        AdminDropdown<String>(
          label: 'Board',
          width: 200,
          value: _board,
          items: [
            for (final b in _boards) DropdownMenuItem(value: b, child: Text(b)),
          ],
          onChanged: (v) => setState(() {
            _board = v;
            _classId = null;
            _draft = null;
            _reload++;
          }),
        ),
        AdminDropdown<String>(
          label: 'Class',
          width: 300,
          value: _classId,
          items: [
            for (final c in classes)
              DropdownMenuItem(
                value: c.id,
                child: Text(
                  '${c.className}'
                      '${c.schoolName.isEmpty ? '' : ' · ${c.schoolName}'}'
                      '${_boardUnset(c.id) ? ' (board not set)' : ''}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) => setState(() {
            _classId = v;
            _draft = null;
            _reload++;
          }),
        ),
      ],
      child: _body(classes),
    );
  }

  Widget _body(List<AdminClass> classes) {
    if (AdminState.instance.classes.isEmpty) {
      return const AdminCard(
        child: EmptyState(
          'No classes yet. Create a class first.',
          icon: Icons.class_rounded,
        ),
      );
    }
    if (_board == null) {
      return const AdminCard(
        child: EmptyState(
          'Select a board (CBSE or State Board) to begin.',
          icon: Icons.account_balance_rounded,
        ),
      );
    }
    if (classes.isEmpty) {
      return AdminCard(
        child: EmptyState(
          'No classes found for $_board.',
          icon: Icons.class_rounded,
        ),
      );
    }
    final id = _classId;
    if (id == null) {
      return const AdminCard(
        child: EmptyState(
          'Select a class to add or edit its syllabus.',
          icon: Icons.menu_book_rounded,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AdminCard(
          title: 'Syllabus PDFs (subject-wise links)',
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _files(id).snapshots(),
            builder: (context, snap) {
              final docs = snap.data?.docs ??
                  <QueryDocumentSnapshot<Map<String, dynamic>>>[];
              final byKey = <String, Map<String, dynamic>>{
                for (final d in docs) d.id: d.data(),
              };
              return Column(
                children: [
                  if (snap.hasError)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: Text(
                        'Could not load PDF links. Check Firestore rules.',
                        style: TextStyle(color: AdminColors.red),
                      ),
                    ),
                  for (var i = 0; i < kSubjects.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    _fileRow(kSubjects[i], byKey[_subjectKey(kSubjects[i])]),
                  ],
                ],
              );
            },
          ),
        ),
        _chapterSyllabusCard(id),
        AdminCard(
          title: 'Written syllabus (optional)',
          trailing: FilledButton.icon(
            onPressed: _canSave ? _saveText : null,
            icon: _saving
                ? const SizedBox(
              height: 16,
              width: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
                : const Icon(Icons.save_rounded, size: 18),
            label: Text(_draft == null && _boardUnset(id)
                ? 'Save board'
                : 'Save syllabus'),
          ),
          child: SyllabusField(
            key: ValueKey('$id-$_reload'),
            classId: id,
            onChanged: (t) => setState(() => _draft = t),
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            'Preview (what parents and the teacher see)',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AdminColors.muted,
            ),
          ),
        ),
        SyllabusCard(classId: id),
      ],
    );
  }

  Widget _fileRow(String subject, Map<String, dynamic>? data) {
    final has = data != null;
    final name = (data?['fileName'] ?? '').toString();
    final host = Uri.tryParse((data?['url'] ?? '').toString())?.host ?? '';
    final info = has
        ? '$name${host.isEmpty ? '' : ' · $host'}'
        : 'No PDF link added';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Icon(
            has ? Icons.picture_as_pdf_rounded : Icons.link_rounded,
            color: has ? AdminColors.red : AdminColors.muted,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  subject,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AdminColors.dark,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  info,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                  const TextStyle(fontSize: 12, color: AdminColors.muted),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (has)
                IconButton(
                  tooltip: 'Open PDF',
                  onPressed: () => _view((data!['url'] ?? '').toString()),
                  icon: const Icon(Icons.visibility_rounded, size: 20),
                ),
              if (has)
                IconButton(
                  tooltip: 'Remove link',
                  onPressed: () => _delete(subject),
                  icon: const Icon(Icons.delete_outline_rounded,
                      size: 20, color: AdminColors.red),
                ),
              OutlinedButton.icon(
                onPressed: () => _addLink(subject, data),
                icon: Icon(has ? Icons.edit_rounded : Icons.add_link_rounded,
                    size: 18),
                label: Text(has ? 'Change link' : 'Add PDF link'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}