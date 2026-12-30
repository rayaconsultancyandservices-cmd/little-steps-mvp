import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter/material.dart';

import 'admin_state.dart';
import 'admin_widgets.dart';

/// PDF / अनुक्रमणिकेचा फोटो निवडा -> Gemini chapters वाचतो ->
/// Admin तपासतो -> syllabusChapters मध्ये save.

const _model = 'gemini-3.8-flash';
const _maxBytes = 14 * 1024 * 1024; // request ची मर्यादा सुमारे 20 MB

class _Row {
  _Row(String no, String name)
      : number = TextEditingController(text: no),
        title = TextEditingController(text: name);

  final TextEditingController number;
  final TextEditingController title;

  void dispose() {
    number.dispose();
    title.dispose();
  }
}

/// देवनागरी अंक (१२३) -> 123.
String _digits(String v) => v
    .trim()
    .replaceAllMapped(RegExp('[०-९]'), (m) => '${m[0]!.codeUnitAt(0) - 0x0966}');

Future<List<_Row>> _readChapters(PlatformFile file, String textbook) async {
  final ext = file.name.split('.').last.toLowerCase();
  final bytes = await file.readAsBytes();
  final mime = ext == 'pdf'
      ? 'application/pdf'
      : ext == 'png'
      ? 'image/png'
      : 'image/jpeg';

  final model = FirebaseAI.googleAI().generativeModel(
    model: _model,
    generationConfig: GenerationConfig(
      responseMimeType: 'application/json',
      responseSchema: Schema.array(
        items: Schema.object(properties: {
          'number': Schema.string(),
          'title': Schema.string(),
        }),
      ),
    ),
  );

  // उत्तर आलं नाही तर loading कायम फिरत राहू नये म्हणून timeout.
  final response = await model.generateContent([
    Content.multi([
      InlineDataPart(mime, bytes),
      TextPart(
        'This is the school textbook "$textbook" or its contents page. '
            'List every chapter in order, using the table of contents. '
            'Copy each title exactly in its original language and script. '
            'Use digits 0-9 for chapter numbers. Do not invent chapters. '
            'If you cannot find a chapter list, return an empty array.',
      ),
    ]),
  ]).timeout(const Duration(seconds: 120));

  final list = jsonDecode(response.text ?? '[]') as List;
  final rows = <_Row>[];
  for (final item in list) {
    final title = '${(item as Map)['title'] ?? ''}'.trim();
    if (title.isEmpty) continue;
    final number = _digits('${item['number'] ?? ''}');
    rows.add(_Row(number.isEmpty ? '${rows.length + 1}' : number, title));
  }
  return rows;
}

/// Firebase AI चा तांत्रिक error -> Admin ला समजेल असा message.
String _friendlyError(Object e) {
  if (e is TimeoutException) {
    return 'Reading took too long. Check the internet or upload only the '
        'contents pages.';
  }
  final text = '$e';
  final lower = text.toLowerCase();
  if (lower.contains('genai config not found')) {
    return 'AI is not set up for this Firebase project. Open Firebase Console '
        '> AI Services > AI Logic, finish "Get started" with Gemini Developer '
        'API, wait a few minutes and try again.';
  }
  if (lower.contains('app check') || lower.contains('appcheck')) {
    return 'App Check blocked the request. Register the debug token in '
        'Firebase Console > App Check.';
  }
  if (lower.contains('quota') ||
      lower.contains('resource_exhausted') ||
      lower.contains('429')) {
    return 'AI usage limit reached. Please try again later.';
  }
  return 'Could not read the file: $text';
}

/// "1. संख्याज्ञान ........ 5" सारखी प्रत्येक ओळ -> एक chapter. AI लागत नाही.
List<_Row> _parseList(String text) {
  final numbered = RegExp(
    r'^(?:(?:chapter|lesson|unit|पाठ|धडा|प्रकरण)\s*)?'
    r'([0-9०-९]{1,3})(?:\s*[.):\-–]\s*|\s+)(.+)$',
    caseSensitive: false,
  );
  // शेवटचा page number (....5 किंवा tab/जास्त space नंतरचा) काढतो.
  final pageNo = RegExp(r'(?:\s*[.…]{2,}\s*|\t+\s*|\s{2,})[0-9०-९\-–]+\s*$');
  final heading = RegExp(
    r'^(?:अनुक्रमणिका|contents|index|[0-9०-९\s.\-–]+)$',
    caseSensitive: false,
  );

  final rows = <_Row>[];
  var last = 0;
  for (final raw in text.split('\n')) {
    final line = raw.trim().replaceFirst(pageNo, '').trim();
    if (line.isEmpty || heading.hasMatch(line)) continue;
    final m = numbered.firstMatch(line);
    final number = m == null ? '${last + 1}' : _digits(m.group(1)!);
    final title = (m == null ? line : m.group(2)!).trim();
    last = int.tryParse(number) ?? last;
    rows.add(_Row(number, title));
  }
  return rows;
}

Future<List<_Row>?> _rowsFromPaste(BuildContext context) async {
  final text = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _PasteDialog(),
  );
  if (text == null || !context.mounted) return null;
  final rows = _parseList(text);
  if (rows.isEmpty) {
    adminSnack(context, 'No chapters found in the text.', error: true);
    return null;
  }
  return rows;
}

Future<List<_Row>?> _rowsFromFile(BuildContext context, String textbook) async {
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
  );
  if (file == null) return null;
  final size = (await file.readAsBytes()).length;
  if (!context.mounted) return null;
  if (size > _maxBytes) {
    adminSnack(
        context,
        'File is larger than 14 MB. Upload only the contents (अनुक्रमणिका) '
            'pages as a PDF or photo.',
        error: true);
    return null;
  }

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(mainAxisSize: MainAxisSize.min, children: [
        CircularProgressIndicator(),
        SizedBox(width: 16),
        Text('Reading chapters…'),
      ]),
    ),
  );

  List<_Row> rows = [];
  Object? failure;
  try {
    rows = await _readChapters(file, textbook);
  } catch (e) {
    debugPrint('Chapter import failed: $e'); // पूर्ण error console मध्ये
    failure = e;
  }
  if (!context.mounted) return null;
  Navigator.of(context, rootNavigator: true).pop(); // loading बंद

  if (failure != null || rows.isEmpty) {
    adminSnack(
        context,
        failure != null
            ? _friendlyError(failure)
            : 'No chapter list found. Try the contents page only.',
        error: true);
    return null;
  }

  return rows;
}

/// काही save झालं तर true.
Future<bool> importChaptersFromFile(
    BuildContext context, {
      required String classId,
      required String board,
      required String subject,
      required String textbook,
    }) async {
  final method = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      backgroundColor: Colors.white,
      title: const Text('Add all chapters'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, 'paste'),
          child: const ListTile(
            leading: Icon(Icons.content_paste_rounded),
            title: Text('Paste chapter list'),
            subtitle: Text('Free. One chapter on each line.'),
          ),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, 'file'),
          child: const ListTile(
            leading: Icon(Icons.auto_awesome_rounded),
            title: Text('Read PDF / photo with AI'),
            subtitle: Text('Needs Gemini API access.'),
          ),
        ),
      ],
    ),
  );
  if (method == null || !context.mounted) return false;

  final rows = method == 'paste'
      ? await _rowsFromPaste(context)
      : await _rowsFromFile(context, textbook);
  if (rows == null || !context.mounted) return false;

  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ReviewDialog(rows: rows),
  );

  var saved = false;
  try {
    if (ok == true) {
      final col = FirebaseFirestore.instance
          .collection('classes')
          .doc(classId)
          .collection('syllabusChapters');
      // आधीच असलेले chapter numbers पुन्हा टाकत नाही.
      final old = await col.where('textbookName', isEqualTo: textbook).get();
      final used = {
        for (final d in old.docs)
          if (d.data()['subject'] == subject) '${d.data()['chapterNumber']}',
      };
      final className = AdminState.instance.classes
          .where((c) => c.id == classId)
          .map((c) => c.className)
          .join();

      final batch = FirebaseFirestore.instance.batch();
      var added = 0;
      var skipped = 0;
      for (final r in rows) {
        final no = _digits(r.number.text);
        final title = r.title.text.trim();
        if (no.isEmpty || title.isEmpty || !used.add(no)) {
          skipped++;
          continue;
        }
        batch.set(col.doc(), {
          'board': board,
          'classId': classId,
          'className': className,
          'subject': subject,
          'textbookName': textbook,
          'chapterNumber': no,
          'chapterTitle': title,
          'description': '',
          'status': 'pending',
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedBy': AdminState.instance.adminEmail,
        });
        added++;
      }
      await batch.commit();
      saved = added > 0;
      if (context.mounted) {
        adminSnack(context, '$added chapters added, $skipped skipped.');
      }
    }
  } catch (e) {
    if (context.mounted) {
      adminSnack(context, 'Could not save chapters: $e', error: true);
    }
  }
  // dialog बंद होण्याचं animation संपल्यावर controllers dispose.
  await Future<void>.delayed(const Duration(milliseconds: 400));
  for (final r in rows) {
    r.dispose();
  }
  return saved;
}

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog({required this.rows});

  final List<_Row> rows;

  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  // काढलेल्या rows चे controllers नंतर dispose व्हावेत म्हणून मूळ list तशीच.
  final Set<_Row> _removed = {};

  @override
  Widget build(BuildContext context) {
    final visible = widget.rows.where((r) => !_removed.contains(r)).toList();
    return AlertDialog(
      backgroundColor: Colors.white,
      title: Text('Check ${visible.length} chapters'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            children: [
              for (final r in visible)
                Padding(
                  key: ObjectKey(r),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 60,
                        child: TextField(
                          controller: r.number,
                          decoration: const InputDecoration(labelText: 'No.'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: r.title,
                          decoration:
                          const InputDecoration(labelText: 'Title'),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove',
                        onPressed: () => setState(() => _removed.add(r)),
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: adminPrimaryButton(),
          onPressed: visible.isEmpty
              ? null
              : () {
            for (final r in _removed) {
              r.title.clear(); // रिकामं title = save होत नाही
            }
            Navigator.pop(context, true);
          },
          child: const Text('Save chapters'),
        ),
      ],
    );
  }
}
class _PasteDialog extends StatefulWidget {
  const _PasteDialog();

  @override
  State<_PasteDialog> createState() => _PasteDialogState();
}

class _PasteDialogState extends State<_PasteDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      title: const Text('Paste chapter list'),
      content: SizedBox(
        width: 520,
        child: TextField(
          controller: _text,
          autofocus: true,
          minLines: 10,
          maxLines: 15,
          keyboardType: TextInputType.multiline,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: '1. Roman Numerals\n2. Number Work\n'
                '3. Addition and Subtraction',
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: adminPrimaryButton(),
          onPressed: () => Navigator.pop(context, _text.text),
          child: const Text('Next'),
        ),
      ],
    );
  }
}