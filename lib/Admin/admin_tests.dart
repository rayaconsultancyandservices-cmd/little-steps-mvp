import 'package:flutter/material.dart';

import 'admin_learning_widgets.dart';
import 'admin_state.dart';
import 'admin_widgets.dart';

/// Chapter-wise tests: build a multiple-choice test for a chapter, send it
/// to classes, and see attempts and scores per student.
class AdminTestsScreen extends StatefulWidget {
  const AdminTestsScreen({super.key});

  @override
  State<AdminTestsScreen> createState() => _AdminTestsScreenState();
}

class _AdminTestsScreenState extends State<AdminTestsScreen> {
  String? _classId;
  String? _subject;
  AdminTest? _open; // test whose results are shown

  Future<void> _create() async {
    final s = AdminState.instance;
    if (s.classes.isEmpty) {
      adminSnack(context, 'Create a class first.', error: true);
      return;
    }
    final formKey = GlobalKey<FormState>();
    final title = TextEditingController();
    final chapter = TextEditingController();
    var subject = kSubjects.first;
    DateTime? due;
    final drafts = <McqDraft>[McqDraft()];
    final target = ClassTargetController();
    if (_classId != null) {
      target
        ..all = false
        ..chosen.add(_classId!);
    }
    String? problem;

    final ok = await learningDialog(
      context,
      title: 'New chapter test',
      submitText: 'Publish test',
      width: 620,
      onSubmit: (setD) {
        if (!formKey.currentState!.validate()) return false;
        if (drafts.any((d) => !d.isValid)) {
          setD(() => problem = 'Every question needs text, at least 2 '
              'options and a filled-in correct answer.');
          return false;
        }
        if (target.selectedIds(s).isEmpty) {
          setD(() => problem = 'Select at least one class.');
          return false;
        }
        return true;
      },
      body: (ctx, setD) => Form(
        key: formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            dialogField(title, 'Test title', required: true,
                hint: 'e.g. Numbers 1–20 test'),
            Row(
              children: [
                Expanded(
                    child: subjectField(subject, (v) => setD(() => subject = v))),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: chapter,
                    decoration: const InputDecoration(labelText: 'Chapter'),
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? 'Required' : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            dateButton(ctx, 'Due date (optional)', due,
                (d) => setD(() => due = d)),
            const SizedBox(height: 16),
            Text('Questions (${drafts.length})',
                style: const TextStyle(
                    fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(height: 8),
            for (var i = 0; i < drafts.length; i++)
              McqEditor(
                key: ObjectKey(drafts[i]),
                draft: drafts[i],
                number: i + 1,
                onChanged: () => setD(() => problem = null),
                onRemove: drafts.length == 1
                    ? null
                    : () => setD(() => drafts.removeAt(i).dispose()),
              ),
            OutlinedButton.icon(
              onPressed: () => setD(() => drafts.add(McqDraft())),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add question'),
            ),
            const SizedBox(height: 16),
            ClassTargetPicker(controller: target, onChanged: () => setD(() {})),
            if (problem != null) ...[
              const SizedBox(height: 12),
              ErrorBanner(problem),
            ],
          ],
        ),
      ),
    );

    if (ok == true) {
      try {
        final ids = target.selectedIds(s);
        await s.addTest(
          classIds: ids,
          subject: subject,
          chapter: chapter.text,
          title: title.text,
          questions: [for (final d in drafts) d.build()],
          dueDate: due,
        );
        if (mounted) {
          adminSnack(context, 'Test published to ${ids.length} class(es)');
        }
      } catch (e) {
        if (mounted) adminSnack(context, '$e', error: true);
      }
    }
    for (final d in drafts) {
      d.dispose();
    }
  }

  Future<void> _delete(AdminTest t) async {
    final ok = await adminConfirm(
      context,
      title: 'Delete test?',
      message: '"${t.title}" will be removed for '
          '${AdminState.instance.classNameOf(t.classId)}. '
          'Results already submitted stay in student records.',
    );
    if (!ok) return;
    try {
      await AdminState.instance.deleteTest(t);
      if (_open?.id == t.id) setState(() => _open = null);
    } catch (e) {
      if (mounted) adminSnack(context, '$e', error: true);
    }
  }

  Future<void> _togglePublished(AdminTest t) async {
    try {
      await AdminState.instance.setTestPublished(t, !t.published);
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
        final list = s.tests
            .where((t) =>
                (_classId == null || t.classId == _classId) &&
                (_subject == null || t.subject == _subject))
            .toList();
        final open = _open == null
            ? null
            : s.tests.where((t) => t.id == _open!.id).firstOrNull;

        return AdminPage(
          title: 'Chapter-wise Tests',
          subtitle: 'Create multiple-choice tests per chapter and track scores',
          actions: [
            FilledButton.icon(
              style: adminPrimaryButton(),
              onPressed: _create,
              icon: const Icon(Icons.add_rounded),
              label: const Text('New test'),
            ),
          ],
          child: Column(
            children: [
              ErrorBanner(s.lastError),
              AdminCard(
                title: 'Tests (${list.length})',
                trailing: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    classFilter(s, _classId, (v) => setState(() => _classId = v),
                        width: 170),
                    subjectFilter(_subject, (v) => setState(() => _subject = v),
                        width: 160),
                  ],
                ),
                child: AdminTable(
                  emptyText: s.tests.isEmpty
                      ? 'No tests yet. Use "New test" to create one.'
                      : 'No tests match these filters.',
                  columns: const [
                    'Title',
                    'Subject',
                    'Chapter',
                    'Class',
                    'Questions',
                    'Attempted',
                    'Avg score',
                    'Due',
                    'Status',
                    '',
                  ],
                  rows: [
                    for (final t in list)
                      DataRow(
                        selected: open?.id == t.id,
                        cells: [
                          cellText(t.title, bold: true),
                          cellText(t.subject),
                          cellText(t.chapter),
                          cellText(s.classNameOf(t.classId)),
                          cellText('${t.questions.length}'),
                          cellText('${s.resultsOfTest(t.id).length}/'
                              '${s.studentsOfClass(t.classId).length}'),
                          cellPercent(s.testAverage(t.id)),
                          cellText(fmtDate(t.dueDate)),
                          DataCell(StatusChip(
                            t.published ? 'Live' : 'Hidden',
                            t.published ? AdminColors.green : AdminColors.muted,
                          )),
                          DataCell(Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Results',
                                icon: const Icon(Icons.leaderboard_rounded,
                                    size: 19, color: AdminColors.blue),
                                onPressed: () => setState(() => _open = t),
                              ),
                              IconButton(
                                tooltip: t.published ? 'Hide from app' : 'Publish',
                                icon: Icon(
                                  t.published
                                      ? Icons.visibility_off_rounded
                                      : Icons.visibility_rounded,
                                  size: 19,
                                ),
                                onPressed: () => _togglePublished(t),
                              ),
                              IconButton(
                                tooltip: 'Delete',
                                icon: const Icon(Icons.delete_outline_rounded,
                                    size: 19, color: AdminColors.red),
                                onPressed: () => _delete(t),
                              ),
                            ],
                          )),
                        ],
                      ),
                  ],
                ),
              ),
              if (open != null) ..._resultsCards(s, open),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _resultsCards(AdminState s, AdminTest t) {
    final results = {for (final r in s.resultsOfTest(t.id)) r.studentId: r};
    final sts = s.studentsOfClass(t.classId);
    return [
      AdminCard(
        title: '${t.title} · ${s.classNameOf(t.classId)} · results',
        trailing: IconButton(
          tooltip: 'Close',
          onPressed: () => setState(() => _open = null),
          icon: const Icon(Icons.close_rounded, size: 20),
        ),
        child: AdminTable(
          emptyText: 'No students in this class.',
          columns: const ['Roll', 'Student', 'Score', 'Percent', 'Submitted'],
          rows: [
            for (final st in sts)
              () {
                final r = results[st.id];
                return DataRow(cells: [
                  cellText('${st.rollNo}'),
                  cellText(st.name, bold: true),
                  r == null
                      ? DataCell(StatusChip('Not attempted', AdminColors.muted))
                      : cellText('${r.score}/${r.total}'),
                  r == null ? cellText('—') : cellPercent(r.percent),
                  cellText(r == null ? '' : fmtDate(r.submittedAt)),
                ]);
              }(),
          ],
        ),
      ),
      AdminCard(
        title: 'Questions & answers',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < t.questions.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: 'Q${i + 1}. ${t.questions[i].question}\n',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TextSpan(
                      text: t.questions[i].options.join('  ·  '),
                      style: const TextStyle(color: AdminColors.muted),
                    ),
                    const TextSpan(text: '\nAnswer: '),
                    TextSpan(
                      text: t.questions[i].answerText,
                      style: const TextStyle(
                          color: AdminColors.green,
                          fontWeight: FontWeight.w800),
                    ),
                  ]),
                  style: const TextStyle(fontSize: 13, height: 1.4),
                ),
              ),
          ],
        ),
      ),
    ];
  }
}
