import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'parent_home_screen.dart' show ParentColors;
import 'parent_learning_state.dart';
import 'parent_learning_widgets.dart';
import 'parent_tests_screen.dart' show OptionTile;

/// Daily practice: today's quick questions (answer once, see if correct)
/// plus earlier days' questions that were missed.
class ParentPracticeScreen extends StatefulWidget {
  const ParentPracticeScreen({super.key});

  @override
  State<ParentPracticeScreen> createState() => _ParentPracticeScreenState();
}

class _ParentPracticeScreenState extends State<ParentPracticeScreen> {
  final Set<String> _saving = {};

  Future<void> _answer(PracticeQuestion q, int chosen) async {
    if (_saving.contains(q.id)) return;
    setState(() => _saving.add(q.id));
    try {
      final ok = await ParentLearning.instance.answerPractice(q, chosen);
      if (mounted) {
        learnSnack(context, ok ? 'Correct! 🎉' : 'Not quite – see the right answer.');
      }
    } catch (e) {
      if (mounted) learnSnack(context, 'Could not save: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving.remove(q.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ParentLearning.instance,
      builder: (context, _) {
        final l = ParentLearning.instance;
        final today = l.todayPractice;
        final earlier = l.practice
            .where((q) => q.day != l.todayKey && q.day.compareTo(l.todayKey) < 0)
            .take(30)
            .toList();
        final missed = earlier.where((q) => !l.attempts.containsKey(q.id)).toList();
        final answered = l.attempts.values.toList();
        final correct = answered.where((a) => a.correct).length;

        return LearnPage(
          title: 'Daily Practice',
          subtitle: 'A few minutes of practice every day',
          children: [
            LearnError(l.lastError),
            Row(
              children: [
                Expanded(
                  child: _stat(Icons.local_fire_department_rounded,
                      '${l.practiceStreak}', 'day streak', kLearnOrange,
                      kLearnOrangeBg),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _stat(Icons.check_circle_rounded,
                      learnPct(answered.isEmpty
                          ? null
                          : correct * 100 ~/ answered.length),
                      'accuracy', kLearnGreen, kLearnGreenBg),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _stat(Icons.edit_note_rounded, '${answered.length}',
                      'answered', ParentColors.primary, ParentColors.tint),
                ),
              ],
            ),
            LearnSectionTitle(
                'Today · ${AppState.dateLabel(DateTime.now())}',
                count: today.length),
            if (today.isEmpty)
              const LearnEmpty(Icons.bolt_rounded,
                  'No practice questions for today.\nCheck back tomorrow!')
            else
              for (final q in today) _questionCard(l, q),
            if (missed.isNotEmpty) ...[
              LearnSectionTitle('Missed earlier', count: missed.length),
              for (final q in missed) _questionCard(l, q, showDay: true),
            ],
          ],
        );
      },
    );
  }

  Widget _stat(IconData icon, String value, String label, Color fg, Color bg) {
    return LearnCard(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
      child: Column(
        children: [
          LearnIconBox(icon, fg: fg, bg: bg, size: 34),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w900,
              color: ParentColors.dark,
            ),
          ),
          Text(
            label,
            style: const TextStyle(fontSize: 10.5, color: ParentColors.muted),
          ),
        ],
      ),
    );
  }

  Widget _questionCard(ParentLearning l, PracticeQuestion q,
      {bool showDay = false}) {
    final attempt = l.attempts[q.id];
    final done = attempt != null;
    return LearnCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              LearnChip(q.subject, fg: kLearnOrange, bg: kLearnOrangeBg),
              if (showDay) ...[
                const SizedBox(width: 6),
                LearnChip(learnShortDate(DateTime.tryParse(q.day)),
                    fg: ParentColors.muted, bg: ParentColors.tint),
              ],
              const Spacer(),
              if (done)
                LearnChip(
                  attempt.correct ? 'Correct ✓' : 'Try again next time',
                  fg: attempt.correct ? kLearnGreen : kLearnRed,
                  bg: attempt.correct ? kLearnGreenBg : kLearnRedBg,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            q.mcq.question,
            style: const TextStyle(
              fontSize: 15,
              height: 1.35,
              fontWeight: FontWeight.w800,
              color: ParentColors.dark,
            ),
          ),
          const SizedBox(height: 10),
          for (var o = 0; o < q.mcq.options.length; o++)
            OptionTile(
              letter: String.fromCharCode(65 + o),
              text: q.mcq.options[o],
              correct: done && o == q.mcq.answerIndex,
              wrong: done && attempt.chosen == o && o != q.mcq.answerIndex,
              onTap: done || _saving.contains(q.id) ? null : () => _answer(q, o),
            ),
        ],
      ),
    );
  }
}
