import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// वर्गाचा syllabus: classes/{classId} मधल्या `syllabus` field मध्ये राहतो.
/// त्यामुळे त्या वर्गातील सर्व students आणि teacher ला तोच दिसतो.
DocumentReference<Map<String, dynamic>> _classDoc(String classId) =>
    FirebaseFirestore.instance.collection('classes').doc(classId);

Future<void> saveClassSyllabus(String classId, String text) => _classDoc(classId)
    .set({'syllabus': text.trim()}, SetOptions(merge: true));

const String _other = 'Other';

/// वर्गाच्या नावावरून विषय ठरतात. विषय बदलायचे असतील तर फक्त इथे बदला.
List<String> _subjectsFor(String className) {
  final n = className.toLowerCase();
  if (n.startsWith('nursery') || n.startsWith('lkg') || n.startsWith('ukg')) {
    return const ['English', 'Maths', 'मराठी', 'Rhymes & Stories', 'Drawing'];
  }
  if (n.startsWith('1') || n.startsWith('2')) {
    return const ['English', 'मराठी', 'Maths', 'EVS', 'Drawing'];
  }
  return const ['English', 'मराठी', 'Hindi', 'Maths', 'EVS', 'Computer'];
}

/// "विषय: धडे" अशा ओळी वेगळ्या करतो. ओळखीचा विषय नसेल तो मजकूर
/// Other मध्ये राहतो, म्हणजे जुना syllabus पुसला जात नाही.
Map<String, String> _parse(String text, List<String> subjects) {
  final out = <String, String>{};
  var current = _other;
  for (final raw in text.split('\n')) {
    var line = raw.trim();
    if (line.isEmpty) continue;
    final colon = line.indexOf(':');
    if (colon > 0) {
      final key = line.substring(0, colon).trim().toLowerCase();
      var matched = false;
      for (final s in [...subjects, _other]) {
        if (s.toLowerCase() == key) {
          current = s;
          line = line.substring(colon + 1).trim();
          matched = true;
          break;
        }
      }
      if (!matched) current = _other;
    }
    if (line.isEmpty) continue;
    out[current] = out.containsKey(current) ? '${out[current]}\n$line' : line;
  }
  return out;
}

/// Admin dialog मधले विषयानुसार syllabus boxes. आधीचा syllabus आपोआप भरतो.
/// वर्ग बदलल्यावर नवीन data येण्यासाठी `key: ValueKey(classId)` द्या.
class SyllabusField extends StatefulWidget {
  const SyllabusField({
    super.key,
    required this.classId,
    required this.onChanged,
  });

  final String classId;
  final ValueChanged<String> onChanged;

  @override
  State<SyllabusField> createState() => _SyllabusFieldState();
}

class _SyllabusFieldState extends State<SyllabusField> {
  final Map<String, TextEditingController> _boxes = {};
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await _classDoc(widget.classId).get();
      if (!mounted) return;
      final subjects =
      _subjectsFor((d.data()?['className'] ?? '').toString().trim());
      final saved =
      _parse((d.data()?['syllabus'] ?? '').toString(), subjects);
      for (final s in [...subjects, _other]) {
        _boxes[s] = TextEditingController(text: saved[s] ?? '');
      }
      setState(() => _loading = false);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// सगळे boxes एकत्र करून एकच text बनवतो.
  void _changed(String _) {
    final lines = <String>[];
    _boxes.forEach((subject, box) {
      var value = box.text.trim();
      if (value.isEmpty) return;
      if (subject != _other) value = value.replaceAll('\n', ', ');
      lines.add('$subject: $value');
    });
    widget.onChanged(lines.join('\n'));
  }

  @override
  void dispose() {
    for (final box in _boxes.values) {
      box.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return const Text('Could not load the syllabus.');
    if (_loading) return const Text('Loading syllabus…');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text(
            'Class syllabus (applies to everyone in this class)',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        for (final entry in _boxes.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextField(
              controller: entry.value,
              minLines: 1,
              maxLines: 4,
              onChanged: _changed,
              decoration: InputDecoration(labelText: entry.key),
            ),
          ),
      ],
    );
  }
}

/// Parent आणि Teacher app मध्ये syllabus दाखवणारा card (live).
/// Board, लिहिलेला syllabus आणि Admin ने upload केलेले विषयानुसार PDFs दाखवतो.
class SyllabusCard extends StatelessWidget {
  const SyllabusCard({super.key, required this.classId});

  final String classId;

  /// विषयाचं नाव ठळक दाखवतो.
  Widget _line(String line) {
    final colon = line.indexOf(':');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text.rich(
        TextSpan(
          children: [
            if (colon > 0)
              TextSpan(
                text: line.substring(0, colon + 1),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            TextSpan(text: colon > 0 ? line.substring(colon + 1) : line),
          ],
        ),
        style: const TextStyle(fontSize: 13.5, height: 1.5),
      ),
    );
  }

  Future<void> _open(BuildContext context, String url) async {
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

  Widget _pdfRow(BuildContext context, Map<String, dynamic> f) {
    final subject = (f['subject'] ?? '').toString();
    final name = (f['fileName'] ?? '').toString();
    final url = (f['url'] ?? '').toString();
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: url.isEmpty ? null : () => _open(context, url),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            const Icon(Icons.picture_as_pdf_rounded,
                size: 22, color: Color(0xFFE36B61)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    subject,
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w800),
                  ),
                  if (name.isNotEmpty)
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 11.5, color: Color(0x99000000)),
                    ),
                ],
              ),
            ),
            const Text(
              'Open',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
            ),
            const Icon(Icons.open_in_new_rounded, size: 16),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (classId.isEmpty) return const SizedBox.shrink();
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _classDoc(classId).snapshots(),
      builder: (context, snap) {
        final data = snap.data?.data();
        final text = (data?['syllabus'] ?? '').toString().trim();
        final board = (data?['board'] ?? '').toString().trim();

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _classDoc(classId).collection('syllabusFiles').snapshots(),
          builder: (context, fsnap) {
            // PDF list न मिळाल्यास (उदा. rules) फक्त लिहिलेला syllabus दाखवतो.
            final docs = fsnap.data?.docs ??
                <QueryDocumentSnapshot<Map<String, dynamic>>>[];
            final files = [for (final d in docs) d.data()]
              ..sort((a, b) => (a['subject'] ?? '')
                  .toString()
                  .compareTo((b['subject'] ?? '').toString()));

            return Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0x1F000000)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.menu_book_rounded, size: 18),
                      const SizedBox(width: 8),
                      const Text(
                        'Syllabus',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w900),
                      ),
                      if (board.isNotEmpty) ...[
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0x14000000),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            board,
                            style: const TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (snap.hasError)
                    const Text('Could not load the syllabus.')
                  else if (!snap.hasData)
                    const Text('Loading…')
                  else if (text.isEmpty && files.isEmpty)
                      const Text('Syllabus has not been added yet.')
                    else ...[
                        for (final line in text.split('\n'))
                          if (line.trim().isNotEmpty) _line(line),
                        if (files.isNotEmpty) ...[
                          if (text.isNotEmpty) const Divider(height: 18),
                          for (final f in files) _pdfRow(context, f),
                        ],
                      ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}