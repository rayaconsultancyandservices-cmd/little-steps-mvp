
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/page_app_bar.dart';
import '../widgets/surprise_test_widgets.dart';

/// Teacher: विद्यार्थी निवडा -> surprise test चे marks, photo/PDF, note टाका.
class SurpriseTestScreen extends StatelessWidget {
  const SurpriseTestScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: surpriseBg,
      appBar: buildPageAppBar(
        title: 'Surprise Tests',
        subtitle: 'Select a student',
        onBack: () => Navigator.pop(context),
      ),
      body: AnimatedBuilder(
        animation: AppState.instance,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(14),
          children: [
            for (final s in AppState.instance.students)
              Card(
                color: Colors.white,
                elevation: 0,
                child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.person)),
                  title: Text(s.name),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (ctx) => SurpriseTestListPage(
                        studentId: s.id,
                        studentName: s.name,
                        onAdd: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => _AddTestPage(
                                studentId: s.id, studentName: s.name),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Attachment {
  _Attachment(this.name, this.bytes, this.pdf);
  final String name;
  final Uint8List bytes;
  final bool pdf;
}

class _AddTestPage extends StatefulWidget {
  const _AddTestPage({required this.studentId, required this.studentName});
  final String studentId;
  final String studentName;

  @override
  State<_AddTestPage> createState() => _AddTestPageState();
}

class _AddTestPageState extends State<_AddTestPage> {
  // Firestore document 1 MB पेक्षा मोठा होऊ शकत नाही.
  static const _maxBytes = 700 * 1024;
  static const _maxFiles = 4;

  final _subject = TextEditingController();
  final _title = TextEditingController();
  final _score = TextEditingController();
  final _max = TextEditingController();
  final _note = TextEditingController();
  final List<_Attachment> _items = [];
  DateTime _date = DateTime.now();
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_subject, _title, _score, _max, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  void _say(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  void _add(String name, Uint8List bytes, bool pdf) {
    if (!mounted) return;
    if (_items.length >= _maxFiles) return _say('Maximum $_maxFiles files.');
    if (bytes.length > _maxBytes) return _say('File 700 KB पेक्षा लहान हवी.');
    setState(() => _items.add(_Attachment(name, bytes, pdf)));
  }

  Future<void> _photo(ImageSource source) async {
    try {
      final x = await ImagePicker().pickImage(
          source: source, maxWidth: 1280, maxHeight: 1280, imageQuality: 60);
      if (x != null) _add(x.name, await x.readAsBytes(), false);
    } catch (e) {
      if (mounted) _say('Could not add photo: $e');
    }
  }

  Future<void> _pdf() async {
    try {
      final f = await FilePicker.pickFile(
          type: FileType.custom, allowedExtensions: ['pdf']);
      if (f != null) _add(f.name, await f.readAsBytes(), true);
    } catch (e) {
      if (mounted) _say('Could not add PDF: $e');
    }
  }

  Future<void> _save() async {
    final score = double.tryParse(_score.text.trim());
    final max = double.tryParse(_max.text.trim());
    if (_subject.text.trim().isEmpty || _title.text.trim().isEmpty) {
      return _say('Subject आणि test चे नाव लिहा.');
    }
    if (score == null || max == null || max <= 0 || score < 0 || score > max) {
      return _say('Marks तपासा (0 ते total marks).');
    }
    setState(() => _saving = true);
    try {
      final app = AppState.instance;
      final doc = surpriseRef(widget.studentId).doc();
      final batch = FirebaseFirestore.instance.batch();
      batch.set(doc, {
        'studentId': widget.studentId,
        'classId': app.classId,
        'subject': _subject.text.trim(),
        'title': _title.text.trim(),
        'marks': score,
        'maxMarks': max,
        'note': _note.text.trim(),
        'date': Timestamp.fromDate(_date),
        'teacherName': app.teacherName,
        'createdBy': app.uid,
      });
      for (final a in _items) {
        batch.set(doc.collection('files').doc(),
            {'name': a.name, 'pdf': a.pdf, 'data': Blob(a.bytes)});
      }
      await batch.commit();
      if (!mounted) return;
      _say('Saved. Parent ला आता दिसेल.');
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _say('Could not save: $e');
    }
  }

  Widget _field(TextEditingController c, String label,
      {bool number = false, int lines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          maxLines: lines,
          keyboardType: number
              ? const TextInputType.numberWithOptions(decimal: true)
              : null,
          decoration: InputDecoration(labelText: label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: surpriseBg,
      appBar: buildPageAppBar(
        title: 'Add Surprise Test',
        subtitle: widget.studentName,
        onBack: () => Navigator.pop(context),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _field(_subject, 'Subject'),
          _field(_title, 'Test name / topic'),
          Row(children: [
            Expanded(child: _field(_score, 'Marks obtained', number: true)),
            const SizedBox(width: 10),
            Expanded(child: _field(_max, 'Total marks', number: true)),
          ]),
          OutlinedButton.icon(
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _date,
                firstDate: DateTime(2025),
                lastDate: DateTime.now(),
              );
              if (d != null && mounted) setState(() => _date = d);
            },
            icon: const Icon(Icons.event_rounded),
            label: Text('Date: ${_date.day}/${_date.month}/${_date.year}'),
          ),
          const SizedBox(height: 10),
          _field(_note, 'Note for parent', lines: 4),
          Wrap(spacing: 8, children: [
            ActionChip(
                avatar: const Icon(Icons.photo_camera_rounded),
                label: const Text('Camera'),
                onPressed: () => _photo(ImageSource.camera)),
            ActionChip(
                avatar: const Icon(Icons.photo_library_rounded),
                label: const Text('Gallery'),
                onPressed: () => _photo(ImageSource.gallery)),
            ActionChip(
                avatar: const Icon(Icons.picture_as_pdf_rounded),
                label: const Text('PDF'),
                onPressed: _pdf),
          ]),
          for (final a in _items)
            ListTile(
              leading: a.pdf
                  ? const Icon(Icons.picture_as_pdf_rounded)
                  : Image.memory(a.bytes, width: 44, height: 44, fit: BoxFit.cover),
              title: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => setState(() => _items.remove(a)),
              ),
            ),
          const SizedBox(height: 10),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                minimumSize: const Size.fromHeight(48)),
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving...' : 'Save & send to parent'),
          ),
        ],
      ),
    );
  }
}