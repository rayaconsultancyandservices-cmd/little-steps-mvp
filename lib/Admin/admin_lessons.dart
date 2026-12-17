import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'admin_learning_widgets.dart';
import 'admin_state.dart';
import 'admin_widgets.dart';

/// Video lessons & animations: add a lesson link (YouTube, Drive, Vimeo,
/// any https URL) for one or more classes. Parents/students open it from
/// the app; `viewedBy` tracks who watched it.
class AdminLessonsScreen extends StatefulWidget {
  const AdminLessonsScreen({super.key});

  @override
  State<AdminLessonsScreen> createState() => _AdminLessonsScreenState();
}

class _AdminLessonsScreenState extends State<AdminLessonsScreen> {
  static const _types = ['Video', 'Animation'];

  String? _classId;
  String? _subject;
  String? _type;

  Future<void> _add() async {
    final s = AdminState.instance;
    if (s.classes.isEmpty) {
      adminSnack(context, 'Create a class first.', error: true);
      return;
    }
    final formKey = GlobalKey<FormState>();
    final title = TextEditingController();
    final chapter = TextEditingController();
    final url = TextEditingController();
    final desc = TextEditingController();
    final mins = TextEditingController();
    var subject = kSubjects.first;
    var type = _types.first;
    final target = ClassTargetController();
    if (_classId != null) {
      target
        ..all = false
        ..chosen.add(_classId!);
    }

    final ok = await learningDialog(
      context,
      title: 'Add video lesson / animation',
      submitText: 'Add lesson',
      onSubmit: (_) =>
          formKey.currentState!.validate() && target.selectedIds(s).isNotEmpty,
      body: (ctx, setD) => Form(
        key: formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            dialogField(title, 'Lesson title', required: true),
            Row(
              children: [
                Expanded(child: subjectField(subject, (v) => setD(() => subject = v))),
                const SizedBox(width: 12),
                Expanded(
                  child: AdminDropdown<String>(
                    label: 'Type',
                    width: double.infinity,
                    value: type,
                    items: [
                      for (final t in _types)
                        DropdownMenuItem(value: t, child: Text(t)),
                    ],
                    onChanged: (v) => setD(() => type = v ?? type),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            dialogField(chapter, 'Chapter', required: true, hint: 'e.g. Ch 3 · Shapes'),
            dialogField(
              url,
              'Video / animation link',
              hint: 'https://…',
              keyboard: TextInputType.url,
              validator: (v) {
                final t = (v ?? '').trim();
                final u = Uri.tryParse(t);
                if (t.isEmpty) return 'Required';
                if (u == null || !(u.scheme == 'https' || u.scheme == 'http') ||
                    u.host.isEmpty) {
                  return 'Enter a full link starting with https://';
                }
                return null;
              },
            ),
            dialogField(mins, 'Duration in minutes (optional)',
                keyboard: TextInputType.number,
                validator: (v) => (v ?? '').trim().isEmpty ||
                        int.tryParse(v!.trim()) != null
                    ? null
                    : 'Numbers only'),
            dialogField(desc, 'Description (optional)', maxLines: 2),
            ClassTargetPicker(controller: target, onChanged: () => setD(() {})),
          ],
        ),
      ),
    );

    if (ok != true) return;
    try {
      final ids = target.selectedIds(s);
      await s.addLesson(
        classIds: ids,
        subject: subject,
        chapter: chapter.text,
        title: title.text,
        type: type,
        url: url.text,
        description: desc.text,
        durationMin: int.tryParse(mins.text.trim()) ?? 0,
      );
      if (mounted) adminSnack(context, 'Lesson added to ${ids.length} class(es)');
    } catch (e) {
      if (mounted) adminSnack(context, '$e', error: true);
    }
  }

  Future<void> _delete(AdminLesson l) async {
    final ok = await adminConfirm(
      context,
      title: 'Delete lesson?',
      message:
          '"${l.title}" will be removed for ${AdminState.instance.classNameOf(l.classId)}.',
    );
    if (!ok) return;
    try {
      await AdminState.instance.deleteLesson(l);
    } catch (e) {
      if (mounted) adminSnack(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AdminState.instance,
      builder: (context, _) {
        final s = AdminState.instance;
        final list = s.lessons
            .where((l) =>
                (_classId == null || l.classId == _classId) &&
                (_subject == null || l.subject == _subject) &&
                (_type == null || l.type == _type))
            .toList();
        final videos = s.lessons.where((l) => l.type == 'Video').length;

        return AdminPage(
          title: 'Video Lessons & Animations',
          subtitle: 'Share chapter-wise videos and animations with each class',
          actions: [
            FilledButton.icon(
              style: adminPrimaryButton(),
              onPressed: _add,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add lesson'),
            ),
          ],
          child: Column(
            children: [
              ErrorBanner(s.lastError),
              Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  StatCard(
                    icon: Icons.ondemand_video_rounded,
                    label: 'Videos',
                    value: '$videos',
                    color: AdminColors.blue,
                  ),
                  StatCard(
                    icon: Icons.animation_rounded,
                    label: 'Animations',
                    value: '${s.lessons.length - videos}',
                    color: AdminColors.purple,
                  ),
                  StatCard(
                    icon: Icons.visibility_rounded,
                    label: 'Total views',
                    value:
                        '${s.lessons.fold<int>(0, (a, l) => a + l.viewedBy.length)}',
                    color: AdminColors.green,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              AdminCard(
                title: 'Lessons (${list.length})',
                trailing: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    classFilter(s, _classId, (v) => setState(() => _classId = v),
                        width: 170),
                    subjectFilter(_subject, (v) => setState(() => _subject = v),
                        width: 160),
                    AdminDropdown<String?>(
                      label: 'Type',
                      width: 140,
                      value: _type,
                      items: [
                        const DropdownMenuItem<String?>(
                            value: null, child: Text('All')),
                        for (final t in _types)
                          DropdownMenuItem<String?>(value: t, child: Text(t)),
                      ],
                      onChanged: (v) => setState(() => _type = v),
                    ),
                  ],
                ),
                child: AdminTable(
                  emptyText: s.lessons.isEmpty
                      ? 'No lessons yet. Use "Add lesson" to share a video.'
                      : 'No lessons match these filters.',
                  columns: const [
                    'Title',
                    'Type',
                    'Subject',
                    'Chapter',
                    'Class',
                    'Viewed',
                    'Added',
                    '',
                  ],
                  rows: [
                    for (final l in list)
                      DataRow(cells: [
                        cellText(l.title, bold: true),
                        DataCell(StatusChip(
                          l.type,
                          l.type == 'Video' ? AdminColors.blue : AdminColors.purple,
                        )),
                        cellText(l.subject),
                        cellText(l.chapter),
                        cellText(s.classNameOf(l.classId)),
                        cellText(
                            '${l.viewedBy.length}/${s.studentsOfClass(l.classId).length}'),
                        cellText(fmtDate(l.createdAt)),
                        DataCell(Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Copy link\n${l.url}',
                              icon: const Icon(Icons.link_rounded, size: 19),
                              onPressed: () async {
                                await Clipboard.setData(
                                    ClipboardData(text: l.url));
                                if (mounted) adminSnack(context, 'Link copied');
                              },
                            ),
                            IconButton(
                              tooltip: 'Delete',
                              icon: const Icon(Icons.delete_outline_rounded,
                                  size: 19, color: AdminColors.red),
                              onPressed: () => _delete(l),
                            ),
                          ],
                        )),
                      ]),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
