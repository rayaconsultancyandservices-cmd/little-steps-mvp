import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../theme/app_colors.dart';
import 'page_app_bar.dart';

/// Surprise Test: Teacher आणि Parent दोघांसाठी common भाग.
/// students/{studentId}/surpriseTests/{testId}  +  .../files/{fileId}
const surpriseBg = Color(0xFFF4F7F8);

CollectionReference<Map<String, dynamic>> surpriseRef(String studentId) =>
    FirebaseFirestore.instance
        .collection('students')
        .doc(studentId)
        .collection('surpriseTests');

String _marks(dynamic v) {
  final n = v is num ? v : 0;
  return n == n.roundToDouble() ? '${n.round()}' : '$n';
}

String _day(dynamic v) {
  if (v is! Timestamp) return '';
  final d = v.toDate();
  return '${d.day}/${d.month}/${d.year}';
}

BoxDecoration _box() => BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(16),
  border: Border.all(color: const Color(0xFFE5E9EC)),
);

/// एका विद्यार्थ्याच्या सर्व surprise tests. onAdd दिला तर Teacher mode.
class SurpriseTestListPage extends StatelessWidget {
  const SurpriseTestListPage({
    super.key,
    required this.studentId,
    required this.studentName,
    this.onAdd,
  });

  final String studentId;
  final String studentName;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: surpriseBg,
      appBar: buildPageAppBar(
        title: 'Surprise Tests',
        subtitle: studentName,
        onBack: () => Navigator.pop(context),
      ),
      floatingActionButton: onAdd == null
          ? null
          : FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        onPressed: onAdd,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add test'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: surpriseRef(studentId)
            .orderBy('date', descending: true)
            .snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return const Center(child: Text('Could not load tests.'));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final docs = snap.data!.docs;
          if (docs.isEmpty) {
            return const Center(child: Text('No surprise tests yet.'));
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
            children: [
              for (final d in docs)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: _box(),
                  child: ListTile(
                    title: Text('${d.data()['subject']} · ${d.data()['title']}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(_day(d.data()['date'])),
                    trailing: Text(
                      '${_marks(d.data()['marks'])}/${_marks(d.data()['maxMarks'])}',
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary),
                    ),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => _SurpriseDetail(
                          doc: d.reference,
                          data: d.data(),
                          canDelete: onAdd != null,
                        ),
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

class _SurpriseDetail extends StatefulWidget {
  const _SurpriseDetail(
      {required this.doc, required this.data, required this.canDelete});

  final DocumentReference<Map<String, dynamic>> doc;
  final Map<String, dynamic> data;
  final bool canDelete;

  @override
  State<_SurpriseDetail> createState() => _SurpriseDetailState();
}

class _SurpriseDetailState extends State<_SurpriseDetail> {
  late final _files = widget.doc.collection('files').get();

  void _say(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  Future<void> _openPdf(String name, Uint8List bytes) async {
    try {
      final dir = await getTemporaryDirectory();
      final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final file = await File('${dir.path}/$safe').writeAsBytes(bytes);
      final result = await OpenFilex.open(file.path);
      if (result.type != ResultType.done && mounted) {
        _say('PDF उघडण्यासाठी PDF viewer app लागेल.');
      }
    } catch (e) {
      if (mounted) _say('Could not open PDF: $e');
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this test?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final files = await widget.doc.collection('files').get();
      final batch = FirebaseFirestore.instance.batch();
      for (final f in files.docs) {
        batch.delete(f.reference);
      }
      batch.delete(widget.doc);
      await batch.commit();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) _say('Could not delete: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final x = widget.data;
    final note = (x['note'] ?? '').toString();
    return Scaffold(
      backgroundColor: surpriseBg,
      appBar: buildPageAppBar(
        title: '${x['subject']}',
        subtitle: '${x['title']} · ${_day(x['date'])}',
        onBack: () => Navigator.pop(context),
        actions: [
          if (widget.canDelete)
            IconButton(
                onPressed: _delete,
                icon: const Icon(Icons.delete_outline_rounded)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: _box(),
            child: Column(children: [
              Text('${_marks(x['marks'])} / ${_marks(x['maxMarks'])}',
                  style: const TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary)),
              Text('Marks · ${x['teacherName'] ?? ''}'),
            ]),
          ),
          if (note.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: _box(),
              child: Text('Teacher note\n$note',
                  style: const TextStyle(fontSize: 15, height: 1.5)),
            ),
          ],
          FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
            future: _files,
            builder: (context, snap) {
              if (snap.hasError) return const Text('Could not load files.');
              if (!snap.hasData) return const LinearProgressIndicator();
              return Column(children: [
                for (final f in snap.data!.docs)
                  _file(f.data()['name'] as String, f.data()['pdf'] == true,
                      (f.data()['data'] as Blob).bytes),
              ]);
            },
          ),
        ],
      ),
    );
  }

  Widget _file(String name, bool pdf, Uint8List bytes) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: pdf
          ? Container(
        decoration: _box(),
        child: ListTile(
          leading: const Icon(Icons.picture_as_pdf_rounded,
              color: Colors.red),
          title: Text(name),
          trailing: const Text('Open'),
          onTap: () => _openPdf(name, bytes),
        ),
      )
          : GestureDetector(
        onTap: () => showDialog<void>(
          context: context,
          builder: (_) => Dialog(
              child: InteractiveViewer(child: Image.memory(bytes))),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.memory(bytes),
        ),
      ),
    );
  }
}