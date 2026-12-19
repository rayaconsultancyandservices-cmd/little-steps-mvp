
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

class AdminLearningContentScreen extends StatefulWidget {
  const AdminLearningContentScreen({super.key});

  @override
  State<AdminLearningContentScreen> createState() =>
      _AdminLearningContentScreenState();
}

class _AdminLearningContentScreenState
    extends State<AdminLearningContentScreen> {
  static const Color primary = Color(0xFF168C80);
  static const Color dark = Color(0xFF173B45);
  static const Color muted = Color(0xFF71858B);
  static const Color background = Color(0xFFF4F8F8);
  static const Color border = Color(0xFFE4ECEC);

  final _db = FirebaseFirestore.instance;
  final _formKey = GlobalKey<FormState>();

  final _title = TextEditingController();
  final _subject = TextEditingController();
  final _bookName = TextEditingController();
  final _chapterNo = TextEditingController();
  final _summary = TextEditingController();
  final _content = TextEditingController();
  final _audioUrl = TextEditingController();

  String? _selectedClassId;
  String? _editingId;
  bool _active = true;
  bool _saving = false;

  CollectionReference<Map<String, dynamic>> get _lessons =>
      _db.collection('lessons');

  @override
  void dispose() {
    _title.dispose();
    _subject.dispose();
    _bookName.dispose();
    _chapterNo.dispose();
    _summary.dispose();
    _content.dispose();
    _audioUrl.dispose();
    super.dispose();
  }

  String _makeCode(String classId, String subject, String chapter) {
    String clean(String value) => value
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');

    final classCode = clean(classId);
    final subjectCode = clean(subject);
    final chapterCode = clean(chapter);

    return 'ls:${classCode.isEmpty ? 'class' : classCode}-'
        '${subjectCode.isEmpty ? 'lesson' : subjectCode}-'
        '${chapterCode.isEmpty ? '01' : chapterCode}';
  }

  void _clearForm() {
    _formKey.currentState?.reset();
    _title.clear();
    _subject.clear();
    _bookName.clear();
    _chapterNo.clear();
    _summary.clear();
    _content.clear();
    _audioUrl.clear();

    setState(() {
      _editingId = null;
      _selectedClassId = null;
      _active = true;
    });
  }

  void _editLesson(
      String id,
      Map<String, dynamic> data,
      ) {
    _title.text = (data['title'] ?? '').toString();
    _subject.text = (data['subject'] ?? '').toString();
    _bookName.text = (data['bookName'] ?? '').toString();
    _chapterNo.text = (data['chapterNo'] ?? '').toString();
    _summary.text = (data['summary'] ?? '').toString();
    _content.text = (data['content'] ?? '').toString();
    _audioUrl.text = (data['audioUrl'] ?? '').toString();

    setState(() {
      _editingId = id;
      _selectedClassId = (data['classId'] ?? '').toString();
      _active = data['active'] != false;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Editing lesson details')),
    );
  }

  Future<void> _saveLesson() async {
    if (!_formKey.currentState!.validate()) return;

    if (_selectedClassId == null || _selectedClassId!.isEmpty) {
      _message('Please select a class.');
      return;
    }

    setState(() => _saving = true);

    try {
      final code = _makeCode(
        _selectedClassId!,
        _subject.text,
        _chapterNo.text,
      );

      final duplicate = await _lessons
          .where('code', isEqualTo: code)
          .limit(2)
          .get();

      final duplicateExists = duplicate.docs.any(
            (doc) => doc.id != _editingId,
      );

      if (duplicateExists) {
        _message(
          'This chapter code already exists. Change the subject or chapter number.',
        );
        return;
      }

      final data = <String, dynamic>{
        'code': code,
        'title': _title.text.trim(),
        'subject': _subject.text.trim(),
        'bookName': _bookName.text.trim(),
        'chapterNo': _chapterNo.text.trim(),
        'classId': _selectedClassId!,
        'summary': _summary.text.trim(),
        'content': _content.text.trim(),
        'audioUrl': _audioUrl.text.trim(),
        'active': _active,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      // Admin QR/learning library keeps its existing top-level lesson record.
      // Mirror the same lesson under the selected class so Teacher and Parent
      // learning streams (classes/{classId}/lessons) receive the same content.
      final lessonRef = _editingId == null
          ? _lessons.doc()
          : _lessons.doc(_editingId);
      final classLessonRef = _db
          .collection('classes')
          .doc(_selectedClassId!)
          .collection('lessons')
          .doc(lessonRef.id);

      if (_editingId == null) {
        data['createdAt'] = FieldValue.serverTimestamp();
      }

      final batch = _db.batch();
      batch.set(lessonRef, data, SetOptions(merge: true));
      batch.set(classLessonRef, data, SetOptions(merge: true));
      await batch.commit();

      _message(_editingId == null
          ? 'Lesson created successfully.'
          : 'Lesson updated successfully.');

      if (mounted) _clearForm();
    } on FirebaseException catch (e) {
      _message('Firebase error: ${e.message ?? e.code}');
    } catch (e) {
      _message('Could not save lesson: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteLesson(String id) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete lesson?'),
        content: const Text(
          'This lesson and its QR code will no longer be available.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final lessonRef = _lessons.doc(id);
      final lesson = await lessonRef.get();
      final classId = (lesson.data()?['classId'] ?? '').toString();

      final batch = _db.batch();
      batch.delete(lessonRef);
      if (classId.isNotEmpty) {
        batch.delete(_db
            .collection('classes')
            .doc(classId)
            .collection('lessons')
            .doc(id));
      }
      await batch.commit();
      _message('Lesson deleted.');
    } on FirebaseException catch (e) {
      _message('Delete failed: ${e.message ?? e.code}');
    }
  }

  void _showQr(
      String code,
      String title,
      ) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.qr_code_2_rounded,
                color: primary,
                size: 36,
              ),
              const SizedBox(height: 12),
              const Text(
                'Chapter QR Code',
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
                  color: dark,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(color: muted),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: border),
                ),
                child: QrImageView(
                  data: code,
                  version: QrVersions.auto,
                  size: 230,
                  backgroundColor: Colors.white,
                  errorCorrectionLevel: QrErrorCorrectLevel.H,
                ),
              ),
              const SizedBox(height: 14),
              SelectableText(
                code,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: code),
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Lesson code copied.'),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.copy_rounded),
                      label: const Text('Copy code'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: primary,
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Done'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(value)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 1050;

            return SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1400),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _header(),
                      const SizedBox(height: 24),
                      if (wide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 5, child: _formCard()),
                            const SizedBox(width: 22),
                            Expanded(flex: 6, child: _lessonList()),
                          ],
                        )
                      else ...[
                        _formCard(),
                        const SizedBox(height: 22),
                        _lessonList(),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _header() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          colors: [Color(0xFF116D67), Color(0xFF25A18E)],
        ),
        boxShadow: [
          BoxShadow(
            color: primary.withValues(alpha: 0.16),
            blurRadius: 22,
            offset: const Offset(0, 9),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            height: 54,
            width: 54,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.17),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(
              Icons.menu_book_rounded,
              color: Colors.white,
              size: 30,
            ),
          ),
          const SizedBox(width: 16),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Learning Content',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 23,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                SizedBox(height: 5),
                Text(
                  'Create chapters and generate QR codes for parents.',
                  style: TextStyle(
                    color: Color(0xFFE0F6F2),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Add new lesson',
            onPressed: _clearForm,
            icon: const Icon(
              Icons.add_circle_outline_rounded,
              color: Colors.white,
              size: 30,
            ),
          ),
        ],
      ),
    );
  }

  Widget _formCard() {
    return _card(
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Lesson Details',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                      color: dark,
                    ),
                  ),
                ),
                if (_editingId != null)
                  TextButton(
                    onPressed: _clearForm,
                    child: const Text('Cancel edit'),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            _label('Select Class *'),
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _db.collection('classes').snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return _errorText('Could not load classes.');
                }

                if (!snapshot.hasData) {
                  return const Padding(
                    padding: EdgeInsets.all(12),
                    child: LinearProgressIndicator(),
                  );
                }

                final docs = snapshot.data!.docs;

                if (docs.isEmpty) {
                  return _errorText(
                    'No classes found. Create a class first.',
                  );
                }

                final validIds = docs.map((d) => d.id).toSet();
                final selected = validIds.contains(_selectedClassId)
                    ? _selectedClassId
                    : null;

                return DropdownButtonFormField<String>(
                  value: selected,
                  isExpanded: true,
                  decoration: _inputDecoration('Choose class'),
                  items: docs.map((doc) {
                    final name =
                    (doc.data()['className'] ?? doc.id).toString();
                    return DropdownMenuItem(
                      value: doc.id,
                      child: Text(name),
                    );
                  }).toList(),
                  onChanged: (value) {
                    setState(() => _selectedClassId = value);
                  },
                  validator: (value) =>
                  value == null ? 'Please select a class.' : null,
                );
              },
            ),
            const SizedBox(height: 15),
            _label('Chapter Title *'),
            _textField(
              _title,
              'e.g. The Little Bird',
              required: true,
            ),
            const SizedBox(height: 15),
            _label('Subject *'),
            _textField(
              _subject,
              'e.g. English',
              required: true,
            ),
            const SizedBox(height: 15),
            _label('Book Name'),
            _textField(_bookName, 'e.g. English Reader'),
            const SizedBox(height: 15),
            _label('Chapter Number *'),
            _textField(
              _chapterNo,
              'e.g. 01',
              required: true,
            ),
            const SizedBox(height: 15),
            _label('Short Summary'),
            _textField(
              _summary,
              'Enter a short chapter summary',
              maxLines: 2,
            ),
            const SizedBox(height: 15),
            _label('Chapter Paragraph / Reading Content *'),
            _textField(
              _content,
              'Enter the complete chapter paragraph here...',
              maxLines: 6,
              required: true,
            ),
            const SizedBox(height: 15),
            _label('Audio URL (optional)'),
            _textField(
              _audioUrl,
              'https://example.com/audio.mp3',
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeColor: primary,
              title: const Text(
                'Make lesson available',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: dark,
                ),
              ),
              subtitle: const Text(
                'Parents can open this chapter when enabled.',
                style: TextStyle(fontSize: 11, color: muted),
              ),
              value: _active,
              onChanged: (value) => setState(() => _active = value),
            ),
            const SizedBox(height: 15),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                onPressed: _saving ? null : _saveLesson,
                icon: _saving
                    ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
                    : const Icon(Icons.save_rounded),
                label: Text(
                  _saving
                      ? 'Saving...'
                      : _editingId == null
                      ? 'Save Lesson'
                      : 'Update Lesson',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _lessonList() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Saved Chapters',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w900,
              color: dark,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Generate or manage QR codes for saved chapters.',
            style: TextStyle(fontSize: 12, color: muted),
          ),
          const SizedBox(height: 18),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _lessons.orderBy('createdAt', descending: true).snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return _errorText(
                  'Could not load lessons. Check Firestore permissions.',
                );
              }

              if (!snapshot.hasData) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(25),
                    child: CircularProgressIndicator(color: primary),
                  ),
                );
              }

              final docs = snapshot.data!.docs;

              if (docs.isEmpty) {
                return _emptyState();
              }

              return Column(
                children: docs.map((doc) {
                  final data = doc.data();
                  final title =
                  (data['title'] ?? 'Untitled lesson').toString();
                  final subject = (data['subject'] ?? '').toString();
                  final code = (data['code'] ?? '').toString();
                  final classId = (data['classId'] ?? '').toString();
                  final active = data['active'] != false;

                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(15),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAFCFC),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              height: 42,
                              width: 42,
                              decoration: BoxDecoration(
                                color: const Color(0xFFE6F5F2),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.menu_book_rounded,
                                color: primary,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: dark,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '$subject • Class: $classId',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            _status(active),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: border),
                          ),
                          child: SelectableText(
                            code.isEmpty ? 'No QR code' : code,
                            style: const TextStyle(
                              fontSize: 11,
                              color: primary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: code.isEmpty
                                  ? null
                                  : () => _showQr(code, title),
                              icon: const Icon(Icons.qr_code_2_rounded),
                              label: const Text('View QR'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _editLesson(doc.id, data),
                              icon: const Icon(Icons.edit_outlined),
                              label: const Text('Edit'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _deleteLesson(doc.id),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.red,
                              ),
                              icon: const Icon(Icons.delete_outline),
                              label: const Text('Delete'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x08000000),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _label(String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Text(
        value,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: dark,
        ),
      ),
    );
  }

  Widget _textField(
      TextEditingController controller,
      String hint, {
        bool required = false,
        int maxLines = 1,
      }) {
    return TextFormField(
      controller: controller,
      maxLines: maxLines,
      textCapitalization: TextCapitalization.sentences,
      decoration: _inputDecoration(hint),
      validator: required
          ? (value) => value == null || value.trim().isEmpty
          ? 'This field is required.'
          : null
          : null,
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(
        fontSize: 12,
        color: Color(0xFF9AA9AC),
      ),
      filled: true,
      fillColor: const Color(0xFFFAFCFC),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 14,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: primary, width: 1.5),
      ),
    );
  }

  Widget _status(bool active) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: active
            ? const Color(0xFFE7F6EF)
            : const Color(0xFFFFF0E8),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        active ? 'Active' : 'Inactive',
        style: TextStyle(
          color: active ? const Color(0xFF218653) : Colors.deepOrange,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _emptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Column(
        children: [
          Icon(
            Icons.library_books_outlined,
            size: 42,
            color: muted,
          ),
          SizedBox(height: 12),
          Text(
            'No chapters added yet',
            style: TextStyle(
              color: dark,
              fontWeight: FontWeight.w800,
            ),
          ),
          SizedBox(height: 5),
          Text(
            'Add your first lesson using the form.',
            style: TextStyle(color: muted, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _errorText(String value) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1EF),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        value,
        style: const TextStyle(
          color: Colors.red,
          fontSize: 12,
        ),
      ),
    );
  }
}
