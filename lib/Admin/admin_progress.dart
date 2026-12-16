import 'package:flutter/material.dart';

import 'admin_learning_widgets.dart';
import 'admin_state.dart';
import 'admin_widgets.dart';

/// Class-wise learning progress: one row per class, and a per-student
/// breakdown for the selected class.
class AdminProgressScreen extends StatefulWidget {
  const AdminProgressScreen({super.key});

  @override
  State<AdminProgressScreen> createState() => _AdminProgressScreenState();
}

class _AdminProgressScreenState extends State<AdminProgressScreen> {
  String? _classId;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AdminState.instance,
      builder: (context, _) {
        final s = AdminState.instance;
        final selected =
            s.classes.any((c) => c.id == _classId) ? _classId : null;

        final school = [for (final c in s.classes) s.summaryOfClass(c.id)];
        int? avg(int? Function(LearningSummary) f) {
          final v = [for (final x in school) f(x)].whereType<int>().toList();
          return v.isEmpty ? null : v.reduce((a, b) => a + b) ~/ v.length;
        }

        return AdminPage(
          title: 'Learning Progress',
          subtitle:
              'Class-wise scores from chapter tests, homework, daily practice '
              'and attendance',
          actions: [
            classFilter(s, selected, (v) => setState(() => _classId = v),
                width: 220),
          ],
          child: Column(
            children: [
              ErrorBanner(s.lastError),
              Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  StatCard(
                    icon: Icons.insights_rounded,
                    label: 'School overall',
                    value: pctText(avg((x) => x.overall)),
                    color: AdminColors.primary,
                    note: LearningSummary.gradeFor(avg((x) => x.overall)),
                  ),
                  StatCard(
                    icon: Icons.quiz_rounded,
                    label: 'Avg test score',
                    value: pctText(avg((x) => x.testAvg)),
                    color: AdminColors.blue,
                    note: '${s.testResults.length} test attempts',
                  ),
                  StatCard(
                    icon: Icons.assignment_turned_in_rounded,
                    label: 'Homework done',
                    value: pctText(avg((x) => x.homeworkPct)),
                    color: AdminColors.orange,
                    note: '${s.homework.length} assignments',
                  ),
                  StatCard(
                    icon: Icons.bolt_rounded,
                    label: 'Practice accuracy',
                    value: pctText(avg((x) => x.practicePct)),
                    color: AdminColors.purple,
                    note: '${s.practiceAttempts.length} answers',
                  ),
                ],
              ),
              const SizedBox(height: 16),
              AdminCard(
                title: 'Class-wise progress',
                child: AdminTable(
                  emptyText: 'No classes yet.',
                  columns: const [
                    'Class',
                    'Students',
                    'Overall',
                    'Tests',
                    'Homework',
                    'Practice',
                    'Attendance',
                    'Lessons viewed',
                    '',
                  ],
                  rows: [
                    for (var i = 0; i < s.classes.length; i++)
                      _classRow(s, s.classes[i], school[i], selected),
                  ],
                ),
              ),
              if (selected != null) _studentsCard(s, selected),
            ],
          ),
        );
      },
    );
  }

  DataRow _classRow(
    AdminState s,
    AdminClass c,
    LearningSummary sm,
    String? selected,
  ) {
    final n = s.studentsOfClass(c.id).length;
    return DataRow(
      selected: c.id == selected,
      cells: [
        cellText(c.className, bold: true),
        cellText('$n'),
        DataCell(StatusChip(
          '${pctText(sm.overall)}  ${sm.grade}',
          pctColor(sm.overall),
        )),
        cellPercent(sm.testAvg),
        cellPercent(sm.homeworkPct),
        cellPercent(sm.practicePct),
        cellPercent(sm.attendancePct),
        cellText(n == 0 || sm.lessonsTotal == 0
            ? '—'
            : '${sm.lessonsViewed}/${sm.lessonsTotal * n}'),
        DataCell(TextButton(
          onPressed: () => setState(() => _classId = c.id),
          child: const Text('Students'),
        )),
      ],
    );
  }

  Widget _studentsCard(AdminState s, String classId) {
    final sts = s.studentsOfClass(classId);
    return AdminCard(
      title: '${s.classNameOf(classId)} · student progress',
      trailing: IconButton(
        tooltip: 'Close',
        onPressed: () => setState(() => _classId = null),
        icon: const Icon(Icons.close_rounded, size: 20),
      ),
      child: AdminTable(
        emptyText: 'No students in this class.',
        columns: const [
          'Roll',
          'Student',
          'Overall',
          'Grade',
          'Tests',
          'Homework',
          'Practice',
          'Attendance',
          'Lessons',
        ],
        rows: [
          for (final st in sts)
            () {
              final sm = s.summaryOfStudent(st);
              return DataRow(cells: [
                cellText('${st.rollNo}'),
                cellText(st.name, bold: true),
                cellPercent(sm.overall),
                DataCell(StatusChip(sm.grade, pctColor(sm.overall))),
                cellText(sm.testsTaken == 0
                    ? '—'
                    : '${pctText(sm.testAvg)} (${sm.testsTaken})'),
                cellText(sm.homeworkTotal == 0
                    ? '—'
                    : '${sm.homeworkDone}/${sm.homeworkTotal}'),
                cellText(sm.practiceAttempts == 0
                    ? '—'
                    : '${pctText(sm.practicePct)} (${sm.practiceAttempts})'),
                cellText(pctText(sm.attendancePct)),
                cellText(sm.lessonsTotal == 0
                    ? '—'
                    : '${sm.lessonsViewed}/${sm.lessonsTotal}'),
              ]);
            }(),
        ],
      ),
    );
  }
}
