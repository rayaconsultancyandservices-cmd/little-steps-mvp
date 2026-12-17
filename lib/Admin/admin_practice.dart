import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'admin_learning_widgets.dart';
import 'admin_state.dart';
import 'admin_widgets.dart';

/// Daily practice questions: schedule one or more quick questions per day
/// per class, and see how many students answered and how many got it right.
class AdminPracticeScreen extends StatefulWidget {
  const AdminPracticeScreen({super.key});

  @override
  State<AdminPracticeScreen> createState() => _AdminPracticeScreenState();
}

class _AdminPracticeScreenState extends State<AdminPracticeScreen> {
  String? _classId;
  DateTime _day = DateTime.now();

  String get _dayKey => AppState.dayKey(_day);

  Future<void> _add() async {
    final s = AdminState.instance;
    if (s.classes.isEmpty) {
      adminSnack(context, 'Create a class first.', error: true);
      return;
    }
    final draft = McqDraft();
    var subject = kSubjects.first;
    var day = _day;
    final target = ClassTargetController();
    if (_classId != null) {
      target
        ..all = false
        ..chosen.add(_classId!);
    }
    String? problem;

    final ok = await learningDialog(
      context,
      title: 'Add daily practice question',
      submitText: 'Add question',
      onSubmit: (setD) {
        if (!draft.isValid) {
          setD(() => problem = 'Write the question, at least 2 options, and '
              'pick a filled-in correct answer.');
          return false;
        }
        if (target.selectedIds(s).isEmpty) {
          setD(() => problem = 'Select at least one class.');
          return false;
        }
        return true;
      },
      body: (ctx, setD) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                  child: subjectField(subject, (v) => setD(() => subject = v))),
              const SizedBox(width: 12),
              dateButton(ctx, 'Day', day, (d) => setD(() => day = d)),
            ],
          ),
          const SizedBox(height: 14),
          McqEditor(draft: draft, onChanged: () => setD(() => problem = null)),
          ClassTargetPicker(controller: target, onChanged: () => setD(() {})),
          if (problem != null) ...[
            const SizedBox(height: 12),
            ErrorBanner(problem),
          ],
        ],
      ),
    );

    if (ok == true) {
      try {
        final ids = target.selectedIds(s);
        await s.addPractice(
          classIds: ids,
          day: day,
          subject: subject,
          mcq: draft.build(),
        );
        if (mounted) {
          setState(() => _day = day);
          adminSnack(context, 'Question added for ${fmtDate(day)}');
        }
      } catch (e) {
        if (mounted) adminSnack(context, '$e', error: true);
      }
    }
    draft.dispose();
  }

  Future<void> _delete(PracticeQuestion q) async {
    final ok = await adminConfirm(
      context,
      title: 'Delete question?',
      message: 'This practice question will be removed for '
          '${AdminState.instance.classNameOf(q.classId)}.',
    );
    if (!ok) return;
    try {
      await AdminState.instance.deletePractice(q);
    } catch (e) {
      if (mounted) adminSnack(context, '$e', error: true);
    }
  }

  void _shiftDay(int days) =>
      setState(() => _day = _day.add(Duration(days: days)));

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AdminState.instance,
      builder: (context, _) {
        final s = AdminState.instance;
        final list = s.practice
            .where((q) =>
                q.day == _dayKey &&
                (_classId == null || q.classId == _classId))
            .toList();

        final dayAttempts = s.practiceAttempts
            .where((a) => a.day == _dayKey)
            .toList();
        final correct = dayAttempts.where((a) => a.correct).length;

        // Last 7 days: questions & accuracy
        final week = [
          for (var i = 6; i >= 0; i--)
            AppState.dayKey(DateTime.now().subtract(Duration(days: i))),
        ];

        return AdminPage(
          title: 'Daily Practice',
          subtitle: 'Short daily questions to keep every class practising',
          actions: [
            FilledButton.icon(
              style: adminPrimaryButton(),
              onPressed: _add,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add question'),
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
                    icon: Icons.help_outline_rounded,
                    label: 'Questions on this day',
                    value: '${s.practice.where((q) => q.day == _dayKey).length}',
                    color: AdminColors.blue,
                  ),
                  StatCard(
                    icon: Icons.edit_note_rounded,
                    label: 'Answers received',
                    value: '${dayAttempts.length}',
                    color: AdminColors.orange,
                  ),
                  StatCard(
                    icon: Icons.check_circle_rounded,
                    label: 'Correct answers',
                    value: pctText(dayAttempts.isEmpty
                        ? null
                        : correct * 100 ~/ dayAttempts.length),
                    color: AdminColors.green,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              AdminCard(
                title: 'Questions for ${fmtDate(_day)}',
                trailing: Wrap(
                  spacing: 6,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    classFilter(s, _classId, (v) => setState(() => _classId = v),
                        width: 170),
                    IconButton(
                      tooltip: 'Previous day',
                      onPressed: () => _shiftDay(-1),
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    dateButton(context, 'Day', _day,
                        (d) => setState(() => _day = d)),
                    IconButton(
                      tooltip: 'Next day',
                      onPressed: () => _shiftDay(1),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
                child: AdminTable(
                  emptyText: 'No practice questions for this day.',
                  columns: const [
                    'Question',
                    'Subject',
                    'Class',
                    'Correct answer',
                    'Answered',
                    'Correct',
                    '',
                  ],
                  rows: [
                    for (final q in list)
                      () {
                        final at = s.attemptsOf(q.id);
                        final ok = at.where((a) => a.correct).length;
                        return DataRow(cells: [
                          cellText(q.mcq.question, bold: true),
                          cellText(q.subject),
                          cellText(s.classNameOf(q.classId)),
                          cellText(q.mcq.answerText, color: AdminColors.green),
                          cellText('${at.length}/'
                              '${s.studentsOfClass(q.classId).length}'),
                          cellPercent(
                              at.isEmpty ? null : ok * 100 ~/ at.length),
                          DataCell(IconButton(
                            tooltip: 'Delete',
                            icon: const Icon(Icons.delete_outline_rounded,
                                size: 19, color: AdminColors.red),
                            onPressed: () => _delete(q),
                          )),
                        ]);
                      }(),
                  ],
                ),
              ),
              AdminCard(
                title: 'Last 7 days',
                child: AdminTable(
                  columns: const ['Day', 'Questions', 'Answers', 'Accuracy'],
                  rows: [
                    for (final d in week.reversed)
                      () {
                        final qs = s.practice
                            .where((q) =>
                                q.day == d &&
                                (_classId == null || q.classId == _classId))
                            .map((q) => q.id)
                            .toSet();
                        final at = s.practiceAttempts
                            .where((a) => qs.contains(a.questionId))
                            .toList();
                        final ok = at.where((a) => a.correct).length;
                        return DataRow(cells: [
                          cellText(fmtDate(DateTime.parse(d)), bold: true),
                          cellText('${qs.length}'),
                          cellText('${at.length}'),
                          cellPercent(at.isEmpty ? null : ok * 100 ~/ at.length),
                        ]);
                      }(),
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
