import 'package:flutter/material.dart';

import 'parent_home_screen.dart' show ParentColors;
import 'parent_learning_state.dart';
import 'parent_learning_widgets.dart';

/// Homework from school. Parents tick "Done" once the child finishes it;
/// the school sees it in the admin panel.
class ParentHomeworkScreen extends StatefulWidget {
  const ParentHomeworkScreen({super.key});

  @override
  State<ParentHomeworkScreen> createState() => _ParentHomeworkScreenState();
}

class _ParentHomeworkScreenState extends State<ParentHomeworkScreen> {
  final Set<String> _saving = {};

  Future<void> _toggle(AdminHomework h, bool done) async {
    setState(() => _saving.add(h.id));
    try {
      await ParentLearning.instance.setHomeworkDone(h, done);
      if (mounted && done) learnSnack(context, 'Marked as done ✓');
    } catch (e) {
      if (mounted) learnSnack(context, 'Could not update: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving.remove(h.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ParentLearning.instance,
      builder: (context, _) {
        final l = ParentLearning.instance;
        final pending = l.pendingHomework;
        final done = l.homework.where(l.homeworkDone).toList();

        return LearnPage(
          title: 'Homework',
          subtitle: 'Tick “Done” when your child finishes',
          children: [
            LearnError(l.lastError),
            LearnSectionTitle('Pending', count: pending.length),
            if (pending.isEmpty)
              const LearnEmpty(Icons.celebration_rounded, 'No pending homework 🎉')
            else
              for (final h in pending) _card(l, h),
            if (done.isNotEmpty) ...[
              LearnSectionTitle('Completed', count: done.length),
              for (final h in done.take(20)) _card(l, h),
            ],
          ],
        );
      },
    );
  }

  Widget _card(ParentLearning l, AdminHomework h) {
    final isDone = l.homeworkDone(h);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = h.dueDate == null
        ? null
        : DateTime(h.dueDate!.year, h.dueDate!.month, h.dueDate!.day);
    final overdue = !isDone && due != null && due.isBefore(today);
    final dueToday = !isDone && due != null && due == today;

    return LearnCard(
      color: isDone ? const Color(0xFFF6FBF9) : Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              LearnChip(h.subject, fg: kLearnGreen, bg: kLearnGreenBg),
              const SizedBox(width: 6),
              if (due != null)
                LearnChip(
                  overdue
                      ? 'Overdue · ${learnShortDate(due)}'
                      : dueToday
                          ? 'Due today'
                          : 'Due ${learnShortDate(due)}',
                  fg: overdue
                      ? kLearnRed
                      : dueToday
                          ? kLearnOrange
                          : ParentColors.muted,
                  bg: overdue
                      ? kLearnRedBg
                      : dueToday
                          ? kLearnOrangeBg
                          : ParentColors.tint,
                ),
              const Spacer(),
              Text(
                learnShortDate(h.assignedAt),
                style: const TextStyle(fontSize: 10.5, color: ParentColors.muted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            h.title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: ParentColors.dark,
              decoration: isDone ? TextDecoration.lineThrough : null,
            ),
          ),
          if (h.details.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              h.details,
              style: const TextStyle(
                  fontSize: 12, height: 1.4, color: ParentColors.dark),
            ),
          ],
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: _saving.contains(h.id)
                ? const Padding(
                    padding: EdgeInsets.all(8),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : isDone
                    ? TextButton.icon(
                        onPressed: () => _toggle(h, false),
                        icon: const Icon(Icons.undo_rounded, size: 16),
                        label: const Text('Mark not done'),
                        style: TextButton.styleFrom(
                            foregroundColor: ParentColors.muted),
                      )
                    : FilledButton.icon(
                        onPressed: () => _toggle(h, true),
                        style: FilledButton.styleFrom(
                          backgroundColor: kLearnGreen,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: const Text('Done'),
                      ),
          ),
        ],
      ),
    );
  }
}
