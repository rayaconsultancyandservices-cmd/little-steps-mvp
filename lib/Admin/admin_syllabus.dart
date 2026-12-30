import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/class_syllabus.dart';
import 'admin_chapter_import.dart';
import 'admin_classes.dart' show kStandards;
import 'admin_learning_models.dart' show kSubjects;
import 'admin_state.dart';
import 'admin_widgets.dart';

/// Admin web panel -> Syllabus tab.
///
/// Flow:
///   Board (State Board / CBSE)  ->  Standard (Nursery ... 5th Std)
///   ->  Subject  ->  Textbook (name + PDF link)  ->  Chapters.
///
/// एका standard ला एकापेक्षा जास्त division / school असतील तर चौथा dropdown
/// ("Division / School") दिसतो; एकच असेल तर तो आपोआप निवडला जातो.
///
/// PDF Google Drive (किंवा इतर कुठेही) वर ठेवून त्याची share link इथे जोडायची.
/// Firebase Storage / Blaze plan लागत नाही.
///
/// Firestore:
///   classes/{classId}.board                       'CBSE' | 'State Board'
///   classes/{classId}.syllabus                    written syllabus (text)
///   classes/{classId}/syllabusFiles/{id}          textbook: subject, textbookName,
///                                                 url, fileName, board
///   classes/{classId}/syllabusChapters/{id}       chapter: subject, textbookName,
///                                                 chapterNumber, chapterTitle,
///                                                 description, status
///
/// Chapter ->  Textbook जोडणी `subject` + `textbookName` वरून होते.
/// Teacher app आणि Parent app याच class चा data वाचतात.
class AdminSyllabusScreen extends StatefulWidget {
  const AdminSyllabusScreen({super.key});

  @override
  State<AdminSyllabusScreen> createState() => _AdminSyllabusScreenState();
}

typedef _Doc = QueryDocumentSnapshot<Map<String, dynamic>>;

class _AdminSyllabusScreenState extends State<AdminSyllabusScreen> {
  // ज्या textbooks ची chapter list उघडी आहे (सुरुवातीला सगळ्या बंद).
  final Set<String> _openBooks = {};

  static const _boards = ['CBSE', 'State Board'];

  final _db = FirebaseFirestore.instance;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _boardSub;

  /// classId -> साठवलेला board ('' = अजून ठरवलेला नाही).
  Map<String, String> _boardOf = {};

  String? _board;
  String? _standard;
  String? _pickedClassId;

  // दुसऱ्या tab वर जाऊन परत आल्यावर आधीची निवड तशीच राहावी म्हणून.
  static String? _lastBoard;
  static String? _lastStandard;
  static String? _lastClassId;
  static String? _lastSubject;

  /// वरच्या buttons मधून निवडलेला subject.
  String? _subject = _lastSubject;

  /// "Written syllabus" भाग उघडा आहे का.
  bool _showWritten = false;

  /// Classes चे boards Firestore मधून आले का.
  bool _boardsLoaded = false;

  /// SyllabusField मधून आलेला नवीन मजकूर. null = काही बदललेलं नाही.
  String? _draft;
  bool _saving = false;

  /// Save नंतर SyllabusField पुन्हा load व्हावा म्हणून key बदलतो.
  int _reload = 0;

  // निवडलेल्या class चे streams (प्रत्येक rebuild ला पुन्हा subscribe होऊ नये म्हणून).
  String? _streamFor;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _filesStream;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _chaptersStream;

  @override
  void initState() {
    super.initState();
    _board = _lastBoard;
    _standard = _lastStandard;
    _pickedClassId = _lastClassId;
    AdminState.instance.addListener(_onAdminData);
    _boardSub = _db.collection('classes').snapshots().listen(
          (snap) {
        if (!mounted) return;
        setState(() {
          _boardsLoaded = true;
          _boardOf = {
            for (final d in snap.docs)
              d.id: (d.data()['board'] ?? '').toString(),
          };
        });
      },
      onError: (_) {
        if (mounted) setState(() => _boardsLoaded = true);
      },
    );
  }

  void _onAdminData() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AdminState.instance.removeListener(_onAdminData);
    _boardSub?.cancel();
    super.dispose();
  }

  // -------------------------------------------------------------------
  // helpers
  // -------------------------------------------------------------------
  static String _subjectKey(String subject) =>
      subject.trim().replaceAll(RegExp(r'[/\\\s&]+'), '_');

  static String _idKey(String v) =>
      v.trim().replaceAll(RegExp(r'[/\\\s&.#\[\]?]+'), '_');

  static String _norm(String v) =>
      v.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Textbook चं नाव. जुन्या documents मध्ये `textbookName` नसतं, तेव्हा `fileName`.
  static String _bookName(Map<String, dynamic> d) {
    final n = (d['textbookName'] ?? '').toString().trim();
    if (n.isNotEmpty) return n;
    return (d['fileName'] ?? '').toString().trim();
  }

  static bool _isDone(Map<String, dynamic> d) =>
      (d['status'] ?? 'pending') == 'completed';

  bool _boardUnset(String classId) => !_boards.contains(_boardOf[classId] ?? '');

  bool _isStandard(AdminClass c, String standard) {
    final n = _norm(c.className);
    final s = _norm(standard);
    return n == s || n.startsWith('$s ');
  }

  /// Screen पहिल्यांदा उघडल्यावर Board आणि Standard आपोआप निवडतो.
  void _applyDefaults() {
    if (_board != null && _standard != null) return;
    final all = AdminState.instance.classes;
    if (!_boardsLoaded || all.isEmpty) return;

    String? standardOf(AdminClass c) {
      for (final s in kStandards) {
        if (_isStandard(c, s)) return s;
      }
      return null;
    }

    final usable = [
      for (final c in all)
        if (standardOf(c) != null &&
            (_board == null || _boardUnset(c.id) || _boardOf[c.id] == _board))
          c,
    ];
    if (usable.isEmpty) {
      _board ??= 'State Board';
      return;
    }
    // ज्या class चा board आधीच ठरलेला आहे तो आधी.
    final chosen = usable.firstWhere(
          (c) => !_boardUnset(c.id),
      orElse: () => usable.first,
    );
    _board ??= _boardUnset(chosen.id) ? 'State Board' : _boardOf[chosen.id];
    _standard = standardOf(chosen);
    _pickedClassId = chosen.id;
  }

  /// निवडलेला Board + Standard असलेले वर्ग (board न ठरवलेले वर्ग पण येतात).
  List<AdminClass> _matchingClasses() {
    final b = _board;
    final st = _standard;
    if (b == null || st == null) return const [];
    return [
      for (final c in AdminState.instance.classes)
        if ((_boardUnset(c.id) || _boardOf[c.id] == b) && _isStandard(c, st)) c,
    ];
  }

  /// सध्या काम चालू असलेला class. एकच जुळला तर आपोआप; एकापेक्षा जास्त असतील
  /// तर Admin ने निवडलेला.
  String? get _classId {
    final list = _matchingClasses();
    if (list.isEmpty) return null;
    final picked = _pickedClassId;
    if (picked != null && list.any((c) => c.id == picked)) return picked;
    if (list.length == 1) return list.first.id;
    return null;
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

  CollectionReference<Map<String, dynamic>> _chapters(String classId) =>
      _db.collection('classes').doc(classId).collection('syllabusChapters');

  void _useStreams(String classId) {
    if (_streamFor == classId) return;
    _streamFor = classId;
    _filesStream = _files(classId).snapshots();
    _chaptersStream = _chapters(classId).snapshots();
  }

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
  // Textbook (name + PDF file): add / change / view / delete
  // -------------------------------------------------------------------
  static const _maxPdfBytes = 50 * 1024 * 1024;

  /// PDF Storage मध्ये upload करून download link देतो.
  Future<String> _uploadPdf(String classId, PlatformFile file) async {
    final ref = FirebaseStorage.instance.ref(
        'syllabus/$classId/${DateTime.now().millisecondsSinceEpoch}.pdf');
    await ref.putData(
        await file.readAsBytes(),
        SettableMetadata(contentType: 'application/pdf'));
    return ref.getDownloadURL();
  }

  /// आपण Storage मध्ये टाकलेली जुनी PDF काढतो. Drive सारखी बाहेरची link तशीच.
  Future<void> _deletePdf(String url) async {
    if (!url.contains('firebasestorage.googleapis.com')) return;
    try {
      await FirebaseStorage.instance.refFromURL(url).delete();
    } catch (_) {
      // फाइल आधीच नसेल तर काही हरकत नाही.
    }
  }

  Future<void> _editTextbook(
      String classId,
      String subject, {
        _Doc? existing,
      }) async {
    final board = _board;
    if (board == null) return;

    final old = existing?.data();
    final formKey = GlobalKey<FormState>();
    final name = TextEditingController(text: old == null ? '' : _bookName(old));
    final oldUrl = (old?['url'] ?? '').toString();
    PlatformFile? pdf;
    var pdfSize = 0;
    String? pdfError;
    // Storage मधली link दाखवायची नाही; Drive सारखी बाहेरची link field मध्ये दिसेल.
    final oldIsUpload = oldUrl.contains('firebasestorage.googleapis.com');
    final linkField = TextEditingController(text: oldIsUpload ? '' : oldUrl);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          title: Text(
            existing == null ? '$subject – add textbook' : '$subject – edit textbook',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
          ),
          content: SizedBox(
            width: 460,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFormField(
                    controller: name,
                    decoration: const InputDecoration(
                      labelText: 'Textbook name',
                      hintText: 'e.g. Balbharati Marathi Std 5',
                    ),
                    validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: linkField,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Google Drive link',
                      hintText: 'https://drive.google.com/file/d/...',
                      helperText:
                      'Drive sharing: "Anyone with the link" (Viewer)',
                    ),
                    validator: (v) {
                      final text = (v ?? '').trim();
                      if (text.isEmpty) return null;
                      final uri = Uri.tryParse(text);
                      return uri != null &&
                          uri.scheme == 'https' &&
                          uri.host.isNotEmpty
                          ? null
                          : 'Paste a full link starting with https://';
                    },
                  ),
                  const SizedBox(height: 12),
                  const Text('or',
                      style:
                      TextStyle(fontSize: 12, color: AdminColors.muted)),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final file = await FilePicker.pickFile(
                        type: FileType.custom,
                        allowedExtensions: ['pdf'],
                      );
                      if (file == null) return;
                      final size = (await file.readAsBytes()).length;
                      if (!ctx.mounted) return;
                      setD(() {
                        if (size > _maxPdfBytes) {
                          pdfError = 'Choose a PDF smaller than 50 MB.';
                        } else {
                          pdf = file;
                          pdfSize = size;
                          pdfError = null;
                        }
                      });
                    },
                    icon: const Icon(Icons.attach_file_rounded, size: 18),
                    label: Text(pdf == null && !oldIsUpload
                        ? 'Attach PDF'
                        : 'Change PDF'),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    pdfError ??
                        (pdf != null
                            ? '${pdf!.name} (${(pdfSize / 1048576).toStringAsFixed(1)} MB)'
                            : oldUrl.isEmpty
                            ? 'No file selected.'
                            : oldIsUpload
                            ? 'Current PDF will be kept unless you add a link.'
                            : 'No file selected.'),
                    style: TextStyle(
                      fontSize: 12,
                      color:
                      pdfError == null ? AdminColors.muted : AdminColors.red,
                    ),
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
                if (!formKey.currentState!.validate()) return;
                if (pdf == null &&
                    linkField.text.trim().isEmpty &&
                    !oldIsUpload) {
                  setD(() => pdfError = 'Paste a Drive link or attach a PDF.');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Save textbook'),
            ),
          ],
        ),
      ),
    );

    final newName = name.text.trim();
    final newLink = linkField.text.trim();
    // dialog बंद होण्याचं animation संपल्यावरच dispose करायचं.
    Future<void>.delayed(const Duration(seconds: 1), () {
      name.dispose();
      linkField.dispose();
    });
    if (ok != true || !mounted) return;

    try {
      var link = oldUrl;
      final file = pdf;
      if (file != null) {
        adminSnack(context, 'Uploading PDF… please keep this page open.');
        link = await _uploadPdf(classId, file);
      } else if (newLink.isNotEmpty) {
        link = newLink;
      }
      // Textbook चं नाव बदललं तर त्याचे chapters नवीन नावाशी जोडलेले राहावेत.
      final oldName = old == null ? '' : _bookName(old);
      if (existing != null &&
          oldName.isNotEmpty &&
          _norm(oldName) != _norm(newName)) {
        final snap = await _chapters(classId)
            .where('subject', isEqualTo: subject)
            .get();
        final batch = _db.batch();
        var n = 0;
        for (final d in snap.docs) {
          final tb = (d.data()['textbookName'] ?? '').toString();
          if (_norm(tb) == _norm(oldName)) {
            batch.update(d.reference, {'textbookName': newName});
            n++;
          }
        }
        if (n > 0) await batch.commit();
      }

      final id = existing?.id ?? '${_subjectKey(subject)}__${_idKey(newName)}';
      await _files(classId).doc(id).set({
        'subject': subject,
        'board': board,
        'classId': classId,
        'textbookName': newName,
        'fileName': newName,
        'url': link,
        'uploadedAt': FieldValue.serverTimestamp(),
        'uploadedBy': AdminState.instance.adminEmail,
      }, SetOptions(merge: true));
      if (link != oldUrl) await _deletePdf(oldUrl);
      await _ensureBoard(classId);
      if (mounted) adminSnack(context, 'Textbook saved.');
    } catch (e) {
      if (mounted) adminSnack(context, 'Could not save the textbook: $e', error: true);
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

  Future<void> _deleteTextbook(String classId, _Doc file) async {
    final name = _bookName(file.data());
    final ok = await adminConfirm(
      context,
      title: 'Remove textbook "$name"?',
      message: 'The PDF will no longer be visible to the teacher and parents. '
          'Its chapters stay and can be deleted separately.',
      confirmText: 'Remove',
    );
    if (!ok) return;
    try {
      await file.reference.delete();
      await _deletePdf((file.data()['url'] ?? '').toString());
      if (mounted) adminSnack(context, 'Textbook removed.');
    } catch (e) {
      if (mounted) adminSnack(context, 'Could not remove: $e', error: true);
    }
  }

  // -------------------------------------------------------------------
  // Chapters (प्रत्येक class document = स्वतःचा division, म्हणून
  // 5th Std A आणि 5th Std B ची प्रगती वेगवेगळी राहते).
  // -------------------------------------------------------------------
  Future<void> _editChapter(
      String classId,
      String subject,
      String textbook, {
        _Doc? existing,
      }) async {
    final board = _board;
    if (board == null) return;

    final old = existing?.data();
    final formKey = GlobalKey<FormState>();
    final number =
    TextEditingController(text: (old?['chapterNumber'] ?? '').toString());
    final title =
    TextEditingController(text: (old?['chapterTitle'] ?? '').toString());
    final description =
    TextEditingController(text: (old?['description'] ?? '').toString());

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text(
          existing == null ? 'Add chapter' : 'Edit chapter',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$subject${textbook.isEmpty ? '' : ' · $textbook'}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AdminColors.muted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: number,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Chapter number'),
                    validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: title,
                    decoration: const InputDecoration(labelText: 'Chapter title'),
                    validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Required' : null,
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
    );

    final no = number.text.trim();
    final ti = title.text.trim();
    final de = description.text.trim();
    Future<void>.delayed(const Duration(seconds: 1), () {
      number.dispose();
      title.dispose();
      description.dispose();
    });
    if (ok != true) return;

    try {
      AdminClass? classInfo;
      for (final item in AdminState.instance.classes) {
        if (item.id == classId) {
          classInfo = item;
          break;
        }
      }
      final ref = existing == null
          ? _chapters(classId).doc()
          : _chapters(classId).doc(existing.id);
      await ref.set({
        'board': board,
        'classId': classId,
        'className': classInfo?.className ?? '',
        'subject': subject,
        'textbookName': textbook,
        'chapterNumber': no,
        'chapterTitle': ti,
        'description': de,
        if (existing == null) 'status': 'pending',
        if (existing == null) 'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': AdminState.instance.adminEmail,
      }, SetOptions(merge: true));
      await _ensureBoard(classId);
      if (mounted) adminSnack(context, 'Chapter saved successfully.');
    } catch (e) {
      if (mounted) adminSnack(context, 'Could not save chapter: $e', error: true);
    }
  }

  Future<void> _importChapters(
      String classId, String subject, String textbook) async {
    final board = _board;
    if (board == null) {
      adminSnack(context, 'Select a board first.', error: true);
      return;
    }
    final saved = await importChaptersFromFile(
      context,
      classId: classId,
      board: board,
      subject: subject,
      textbook: textbook,
    );
    if (saved) await _ensureBoard(classId);
  }

  Future<void> _deleteChapter(_Doc chapter) async {
    final ok = await adminConfirm(
      context,
      title: 'Delete this chapter?',
      message: 'This chapter will be removed from the selected class syllabus.',
      confirmText: 'Delete',
    );
    if (!ok) return;
    try {
      await chapter.reference.delete();
      if (mounted) adminSnack(context, 'Chapter deleted.');
    } catch (e) {
      if (mounted) adminSnack(context, 'Could not delete chapter: $e', error: true);
    }
  }

  // -------------------------------------------------------------------
  // UI
  // -------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    _applyDefaults();
    final classes = _matchingClasses();
    final activeId = _classId;
    _lastBoard = _board;
    _lastStandard = _standard;
    _lastClassId = activeId;

    return AdminPage(
      title: 'Syllabus',
      subtitle: 'Pick a subject, then add its textbook and chapters.',
      actions: [
        AdminDropdown<String>(
          label: 'Board',
          width: 190,
          value: _board,
          items: [
            for (final b in _boards) DropdownMenuItem(value: b, child: Text(b)),
          ],
          onChanged: (v) => setState(() {
            _board = v;
            _pickedClassId = null;
            _draft = null;
            _reload++;
          }),
        ),
        AdminDropdown<String>(
          label: 'Class / Standard',
          width: 200,
          value: _standard,
          items: [
            if (_board != null)
              for (final s in kStandards)
                DropdownMenuItem(value: s, child: Text(s)),
          ],
          onChanged: (v) => setState(() {
            _standard = v;
            _pickedClassId = null;
            _draft = null;
            _reload++;
          }),
        ),
        if (classes.length > 1)
          AdminDropdown<String>(
            label: 'Division / School',
            width: 300,
            value: activeId,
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
              _pickedClassId = v;
              _draft = null;
              _reload++;
            }),
          ),
      ],
      child: _body(classes, activeId),
    );
  }

  Widget _body(List<AdminClass> classes, String? id) {
    if (AdminState.instance.classes.isEmpty) {
      return const AdminCard(
        child: EmptyState(
          'No classes yet. Create a class first.',
          icon: Icons.class_rounded,
        ),
      );
    }
    if (!_boardsLoaded) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_board == null) {
      return const AdminCard(
        child: EmptyState(
          'Select a board (State Board or CBSE) to begin.',
          icon: Icons.account_balance_rounded,
        ),
      );
    }
    if (_standard == null) {
      return const AdminCard(
        child: EmptyState(
          'Select a class / standard (Nursery to 5th Std).',
          icon: Icons.class_rounded,
        ),
      );
    }
    if (classes.isEmpty) {
      return AdminCard(
        child: EmptyState(
          'No $_standard class found for $_board. '
              'Create it first from the Classes tab.',
          icon: Icons.class_rounded,
        ),
      );
    }
    if (id == null) {
      return const AdminCard(
        child: EmptyState(
          'More than one class matches. Select the division / school.',
          icon: Icons.groups_rounded,
        ),
      );
    }

    _useStreams(id);

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _filesStream,
      builder: (context, fileSnap) {
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _chaptersStream,
          builder: (context, chapSnap) {
            if (fileSnap.hasError || chapSnap.hasError) {
              return const AdminCard(
                child: Text(
                  'Could not load the syllabus. Check Firestore rules.',
                  style: TextStyle(color: AdminColors.red),
                ),
              );
            }
            if (!fileSnap.hasData || !chapSnap.hasData) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final files = fileSnap.data!.docs;
            final chapters = chapSnap.data!.docs;

            bool has(_Doc d, String s) =>
                _norm((d.data()['subject'] ?? '').toString()) == _norm(s);
            // काहीच निवडलं नसेल तर textbook असलेला पहिला subject.
            final subject = _subject ??
                kSubjects.firstWhere(
                      (s) => files.any((f) => has(f, s)),
                  orElse: () => kSubjects.first,
                );
            // board ठरलेला नसेल किंवा save न केलेला मजकूर असेल तर उघडाच ठेवतो.
            final showWritten =
                _showWritten || _draft != null || _boardUnset(id);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in kSubjects)
                      ChoiceChip(
                        label: Text(
                          chapters.any((c) => has(c, s))
                              ? '$s (${chapters.where((c) => has(c, s)).length})'
                              : s,
                        ),
                        selected: s == subject,
                        selectedColor: AdminColors.primary.withOpacity(.18),
                        backgroundColor: Colors.white,
                        onSelected: (_) => setState(() {
                          _subject = s;
                          _lastSubject = s;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                _subjectCard(id, subject, files, chapters),
                TextButton.icon(
                  onPressed: () => setState(() => _showWritten = !_showWritten),
                  icon: Icon(showWritten
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded),
                  label: const Text('Written syllabus & preview (optional)'),
                ),
                if (showWritten) ...[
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
              ],
            );
          },
        );
      },
    );
  }

  // एका subject चा card: त्याचे textbooks (PDF) आणि प्रत्येक textbook चे chapters.
  Widget _subjectCard(
      String classId,
      String subject,
      List<_Doc> allFiles,
      List<_Doc> allChapters,
      ) {
    final books = [
      for (final f in allFiles)
        if (_norm((f.data()['subject'] ?? '').toString()) == _norm(subject)) f,
    ]..sort((a, b) =>
        _bookName(a.data()).toLowerCase().compareTo(_bookName(b.data()).toLowerCase()));

    final subjectChapters = [
      for (final c in allChapters)
        if (_norm((c.data()['subject'] ?? '').toString()) == _norm(subject)) c,
    ];

    int chapterNo(_Doc d) =>
        int.tryParse((d.data()['chapterNumber'] ?? '').toString()) ?? 0;
    subjectChapters.sort((a, b) => chapterNo(a).compareTo(chapterNo(b)));

    final bookNames = {for (final b in books) _norm(_bookName(b.data()))};
    final orphans = [
      for (final c in subjectChapters)
        if (!bookNames.contains(_norm((c.data()['textbookName'] ?? '').toString()))) c,
    ];

    return AdminCard(
      title: subject,
      trailing: OutlinedButton.icon(
        onPressed: () => _editTextbook(classId, subject),
        icon: const Icon(Icons.add_rounded, size: 18),
        label: const Text('Add textbook'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (books.isEmpty && orphans.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Text(
                'No textbook added yet.',
                style: TextStyle(fontSize: 12.5, color: AdminColors.muted),
              ),
            ),
          for (final b in books)
            _bookBlock(
              classId,
              subject,
              b,
              [
                for (final c in subjectChapters)
                  if (_norm((c.data()['textbookName'] ?? '').toString()) ==
                      _norm(_bookName(b.data())))
                    c,
              ],
            ),
          if (orphans.isNotEmpty)
            _orphanBlock(classId, subject, orphans),
        ],
      ),
    );
  }

  Widget _blockBox({required Widget child}) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AdminColors.primary.withOpacity(.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AdminColors.primary.withOpacity(.18)),
      ),
      child: child,
    );
  }

  Widget _bookBlock(
      String classId,
      String subject,
      _Doc file,
      List<_Doc> chapters,
      ) {
    final data = file.data();
    final name = _bookName(data);
    final url = (data['url'] ?? '').toString();
    final host = Uri.tryParse(url)?.host ?? '';
    final done = chapters.where((c) => _isDone(c.data())).length;
    final open = _openBooks.contains(file.id);
    void toggle() => setState(() {
      if (!_openBooks.remove(file.id)) _openBooks.add(file.id);
    });

    return _blockBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                url.isEmpty ? Icons.menu_book_rounded : Icons.picture_as_pdf_rounded,
                color: url.isEmpty ? AdminColors.muted : AdminColors.red,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? 'Textbook' : name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AdminColors.dark,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${host.isEmpty ? 'No PDF' : 'PDF attached'} · '
                          '$done/${chapters.length} chapters done',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AdminColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (url.isNotEmpty)
                IconButton(
                  tooltip: 'Open PDF',
                  onPressed: () => _view(url),
                  icon: const Icon(Icons.visibility_rounded, size: 20),
                ),
              IconButton(
                tooltip: 'Edit textbook / change PDF',
                onPressed: () => _editTextbook(classId, subject, existing: file),
                icon: const Icon(Icons.edit_outlined, size: 20),
              ),
              IconButton(
                tooltip: 'Remove textbook',
                onPressed: () => _deleteTextbook(classId, file),
                icon: const Icon(Icons.delete_outline_rounded,
                    size: 20, color: AdminColors.red),
              ),
              IconButton(
                tooltip: open ? 'Hide chapters' : 'Show chapters',
                onPressed: toggle,
                icon: Icon(
                  open
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 26,
                ),
              ),
            ],
          ),
          const Divider(height: 18),
          if (chapters.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text(
                'No chapters yet.',
                style: TextStyle(fontSize: 12.5, color: AdminColors.muted),
              ),
            ),
          if (open)
            for (var i = 0; i < chapters.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              _chapterRow(classId, subject, name, chapters[i]),
            ],
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: () => _editChapter(classId, subject, name),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add chapter'),
              ),
              TextButton.icon(
                onPressed: () => _importChapters(classId, subject, name),
                icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                label: const Text('Import from PDF'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // Textbook शी जोडलेले नसलेले chapters (उदा. textbook काढून टाकला असेल तर).
  Widget _orphanBlock(String classId, String subject, List<_Doc> chapters) {
    return _blockBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Chapters without a textbook',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: AdminColors.dark,
            ),
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < chapters.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            _chapterRow(
              classId,
              subject,
              (chapters[i].data()['textbookName'] ?? '').toString(),
              chapters[i],
            ),
          ],
        ],
      ),
    );
  }

  Widget _chapterRow(String classId, String subject, String textbook, _Doc d) {
    final x = d.data();
    final no = (x['chapterNumber'] ?? '').toString();
    final title = (x['chapterTitle'] ?? '').toString();
    final done = _isDone(x);
    final by = (x['completedBy'] ?? '').toString().trim();
    final hasHw = (x['homework'] ?? '').toString().trim().isNotEmpty;
    final hasNote = (x['chapterNote'] ?? '').toString().trim().isNotEmpty;

    final parts = <String>[
      done ? 'Completed${by.isEmpty ? '' : ' by $by'}' : 'Pending',
      if (hasHw) 'Homework added',
      if (hasNote) 'Note added',
    ];

    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        radius: 16,
        backgroundColor:
        done ? AdminColors.primary : AdminColors.primary.withOpacity(.10),
        child: done
            ? const Icon(Icons.check_rounded, size: 18, color: Colors.white)
            : Text(
          no,
          style: const TextStyle(
            color: AdminColors.primary,
            fontWeight: FontWeight.w800,
            fontSize: 12,
          ),
        ),
      ),
      title: Text(
        title.isEmpty ? 'Chapter $no' : title,
        style: const TextStyle(
          color: AdminColors.dark,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(parts.join(' · ')),
      trailing: Wrap(
        children: [
          IconButton(
            tooltip: 'Edit chapter',
            onPressed: () => _editChapter(classId, subject, textbook, existing: d),
            icon: const Icon(Icons.edit_outlined, size: 20),
          ),
          IconButton(
            tooltip: 'Delete chapter',
            onPressed: () => _deleteChapter(d),
            icon: const Icon(Icons.delete_outline_rounded,
                size: 20, color: AdminColors.red),
          ),
        ],
      ),
    );
  }
}