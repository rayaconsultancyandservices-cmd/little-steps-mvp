import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'parent_home_screen.dart' show ParentColors;
import 'parent_learning_state.dart';
import 'parent_learning_widgets.dart';

/// Progress reports sent by the school. Opening one marks it as read
/// (the school sees "Read" in the admin panel).
class ParentReportsScreen extends StatelessWidget {
  const ParentReportsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ParentLearning.instance,
      builder: (context, _) {
        final l = ParentLearning.instance;
        return LearnPage(
          title: 'Progress Reports',
          subtitle: 'Reports shared by the school',
          children: [
            LearnError(l.lastError),
            if (l.reports.isEmpty)
              const LearnEmpty(Icons.workspace_premium_rounded,
                  'No reports yet.\nThe school will share them here.')
            else
              for (final r in l.reports)
                LearnCard(
                  onTap: () {
                    ParentLearning.instance.markReportRead(r).catchError((_) {});
                    Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => ParentReportDetailScreen(report: r),
                    ));
                  },
                  child: Row(
                    children: [
                      Badge(
                        isLabelVisible: !r.readByParent,
                        smallSize: 10,
                        backgroundColor: ParentColors.danger,
                        child: const LearnIconBox(
                          Icons.workspace_premium_rounded,
                          fg: kLearnRed,
                          bg: kLearnRedBg,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.period.isEmpty ? 'Progress report' : r.period,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: ParentColors.dark,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Sent ${learnShortDate(r.sentAt)}'
                              '${r.readByParent ? '' : ' · New'}',
                              style: const TextStyle(
                                  fontSize: 11, color: ParentColors.muted),
                            ),
                          ],
                        ),
                      ),
                      LearnChip(
                        r.grade.isEmpty ? '—' : r.grade,
                        fg: ParentColors.primary,
                        bg: ParentColors.tint,
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right_rounded,
                          color: ParentColors.muted),
                    ],
                  ),
                ),
          ],
        );
      },
    );
  }
}

class ParentReportDetailScreen extends StatelessWidget {
  const ParentReportDetailScreen({super.key, required this.report});

  final ProgressReport report;

  @override
  Widget build(BuildContext context) {
    final r = report;
    final s = AppState.instance;
    final overall = r.overall;

    return LearnPage(
      title: r.period.isEmpty ? 'Progress report' : r.period,
      subtitle: '${s.child.name} · ${s.className}',
      children: [
        LearnCard(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              LearnScoreRing(
                  pct: overall, label: r.grade.isEmpty ? '—' : r.grade),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.child.name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: ParentColors.dark,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${s.schoolName.isEmpty ? '' : '${s.schoolName}\n'}'
                      'Shared on ${r.sentAt == null ? '—' : AppState.dateLabel(r.sentAt!)}',
                      style: const TextStyle(
                          fontSize: 11.5, height: 1.35, color: ParentColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const LearnSectionTitle('Scores'),
        LearnCard(
          child: Column(
            children: [
              LearnBar(label: 'Chapter tests', pct: r.testAvg),
              LearnBar(label: 'Homework completed', pct: r.homeworkPct),
              LearnBar(label: 'Daily practice accuracy', pct: r.practicePct),
              LearnBar(label: 'Attendance', pct: r.attendancePct),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Lessons watched',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: ParentColors.dark,
                      ),
                    ),
                  ),
                  Text(
                    '${r.lessonsViewed}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      color: ParentColors.primary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (r.remarks.isNotEmpty) ...[
          const LearnSectionTitle('Teacher’s remarks'),
          LearnCard(
            color: const Color(0xFFFFFBF3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.format_quote_rounded, color: kLearnOrange),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    r.remarks,
                    style: const TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: ParentColors.dark,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
