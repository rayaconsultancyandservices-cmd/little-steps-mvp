import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'parent_home_screen.dart' show ParentColors;
import 'parent_homework_screen.dart';
import 'parent_learning_state.dart';
import 'parent_learning_widgets.dart';
import 'parent_lessons_screen.dart';
import 'parent_practice_screen.dart';
import 'parent_reports_screen.dart';
import 'parent_syllabus_screen.dart';
import 'parent_tests_screen.dart';

/// Learning hub for parents: the child's learning progress (tests,
/// homework, practice, attendance, lessons) plus entry points for
/// lessons, tests, daily practice, homework and progress reports.
class ParentLearningScreen extends StatelessWidget {
  const ParentLearningScreen({super.key});

  static void open(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ParentLearning.instance,
      builder: (context, _) {
        final l = ParentLearning.instance;
        final child = AppState.instance.child;
        final sm = l.summary;
        final subjects = l.subjectScores.entries.toList()
          ..sort((a, b) => a.key.compareTo(b.key));

        return LearnPage(
          title: 'Learning',
          subtitle: '${child.firstName.isEmpty ? 'Your child' : child.firstName}'
              '’s progress · ${AppState.instance.className}',
          children: [
            LearnError(l.lastError),
            _progressCard(sm),
            const LearnSectionTitle('Learn & practise'),
            _tilesGrid(context, l),
            if (subjects.isNotEmpty) ...[
              const LearnSectionTitle('Subject-wise test scores'),
              LearnCard(
                child: Column(
                  children: [
                    for (final e in subjects)
                      LearnBar(label: e.key, pct: e.value),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _progressCard(LearningSummary sm) {
    return LearnCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              LearnScoreRing(pct: sm.overall, label: sm.grade),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Overall progress',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: ParentColors.dark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      sm.overall == null
                          ? 'Progress appears once your child takes a test, '
                          'answers practice questions or homework is done.'
                          : 'Based on tests, homework, daily practice and '
                          'attendance.',
                      style: const TextStyle(
                        fontSize: 11.5,
                        height: 1.35,
                        color: ParentColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          LearnBar(
            label: 'Chapter tests',
            pct: sm.testAvg,
            detail: sm.testsTaken == 0 ? null : '${sm.testsTaken} taken',
          ),
          LearnBar(
            label: 'Homework',
            pct: sm.homeworkPct,
            detail: sm.homeworkTotal == 0
                ? null
                : '${sm.homeworkDone}/${sm.homeworkTotal} done',
          ),
          LearnBar(
            label: 'Daily practice',
            pct: sm.practicePct,
            detail: sm.practiceAttempts == 0
                ? null
                : '${sm.practiceAttempts} answered',
          ),
          LearnBar(label: 'Attendance', pct: sm.attendancePct),
          LearnBar(
            label: 'Lessons watched',
            pct: sm.lessonsTotal == 0
                ? null
                : sm.lessonsViewed * 100 ~/ sm.lessonsTotal,
            detail: sm.lessonsTotal == 0
                ? null
                : '${sm.lessonsViewed}/${sm.lessonsTotal}',
          ),
        ],
      ),
    );
  }

  Widget _tilesGrid(BuildContext context, ParentLearning l) {
    final tiles = <Widget>[
      _tile(
        context,
        icon: Icons.ondemand_video_rounded,
        fg: ParentColors.primary,
        bg: ParentColors.tint,
        title: 'Video lessons',
        note: l.newLessons > 0
            ? '${l.newLessons} new'
            : '${l.lessons.length} lessons',
        badge: l.newLessons,
        page: const ParentLessonsScreen(),
      ),
      _tile(
        context,
        icon: Icons.quiz_rounded,
        fg: kLearnPurple,
        bg: kLearnPurpleBg,
        title: 'Chapter tests',
        note: l.pendingTests.isNotEmpty
            ? '${l.pendingTests.length} to take'
            : '${l.results.length} completed',
        badge: l.pendingTests.length,
        page: const ParentTestsScreen(),
      ),
      _tile(
        context,
        icon: Icons.bolt_rounded,
        fg: kLearnOrange,
        bg: kLearnOrangeBg,
        title: 'Daily practice',
        note: l.todayPractice.isEmpty
            ? 'Nothing today'
            : l.todayPracticeLeft == 0
            ? 'Done today ✓'
            : '${l.todayPracticeLeft} for today',
        badge: l.todayPracticeLeft,
        page: const ParentPracticeScreen(),
      ),
      _tile(
        context,
        icon: Icons.assignment_rounded,
        fg: kLearnGreen,
        bg: kLearnGreenBg,
        title: 'Homework',
        note: l.pendingHomework.isNotEmpty
            ? '${l.pendingHomework.length} pending'
            : 'All done',
        badge: l.pendingHomework.length,
        page: const ParentHomeworkScreen(),
      ),
      _tile(
        context,
        icon: Icons.workspace_premium_rounded,
        fg: kLearnRed,
        bg: kLearnRedBg,
        title: 'Progress reports',
        note: l.unreadReports > 0
            ? '${l.unreadReports} new'
            : '${l.reports.length} reports',
        badge: l.unreadReports,
        page: const ParentReportsScreen(),
      ),
      _tile(
        context,
        icon: Icons.checklist_rounded,
        fg: ParentColors.primary,
        bg: ParentColors.tint,
        title: 'Syllabus',
        note: 'Chapters & progress',
        badge: 0,
        page: const ParentSyllabusScreen(),
      ),
    ];

    return LayoutBuilder(
      builder: (context, c) {
        final w = (c.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 0,
          children: [for (final t in tiles) SizedBox(width: w, child: t)],
        );
      },
    );
  }

  Widget _tile(
      BuildContext context, {
        required IconData icon,
        required Color fg,
        required Color bg,
        required String title,
        required String note,
        required int badge,
        required Widget page,
      }) {
    return LearnCard(
      onTap: () => open(context, page),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Badge(
            isLabelVisible: badge > 0,
            backgroundColor: ParentColors.danger,
            label: Text('$badge'),
            child: LearnIconBox(icon, fg: fg, bg: bg),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: ParentColors.dark,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  note,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: ParentColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}