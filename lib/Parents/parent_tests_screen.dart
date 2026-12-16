import 'package:flutter/material.dart';

import 'parent_home_screen.dart' show ParentColors;
import 'parent_learning_state.dart';
import 'parent_learning_widgets.dart';

/// Chapter-wise tests: tests to take, and completed tests with scores.
class ParentTestsScreen extends StatelessWidget {
  const ParentTestsScreen({super.key});

  void _open(BuildContext context, AdminTest t) {
    final done = ParentLearning.instance.results.containsKey(t.id);
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) =>
          done ? ParentTestReviewScreen(test: t) : ParentTakeTestScreen(test: t),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ParentLearning.instance,
      builder: (context, _) {
        final l = ParentLearning.instance;
        final pending = l.pendingTests;
        final done = l.tests.where((t) => l.results.containsKey(t.id)).toList();

        return LearnPage(
          title: 'Chapter Tests',
          subtitle: 'Sit with your child and take the test together',
          children: [
            LearnError(l.lastError),
            LearnSectionTitle('To take', count: pending.length),
            if (pending.isEmpty)
              const LearnEmpty(Icons.task_alt_rounded, 'No pending tests. Well done!')
            else
              for (final t in pending) _testCard(context, l, t),
            if (done.isNotEmpty) ...[
              LearnSectionTitle('Completed', count: done.length),
              for (final t in done) _testCard(context, l, t),
            ],
          ],
        );
      },
    );
  }

  Widget _testCard(BuildContext context, ParentLearning l, AdminTest t) {
    final r = l.results[t.id];
    final now = DateTime.now();
    final overdue = r == null &&
        t.dueDate != null &&
        t.dueDate!.isBefore(DateTime(now.year, now.month, now.day));
    return LearnCard(
      onTap: () => _open(context, t),
      child: Row(
        children: [
          LearnIconBox(
            r == null ? Icons.quiz_rounded : Icons.emoji_events_rounded,
            fg: r == null ? kLearnPurple : learnPctColor(r.percent),
            bg: r == null ? kLearnPurpleBg : kLearnGreenBg,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: ParentColors.dark,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${t.subject} · ${t.chapter} · ${t.questions.length} questions',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: ParentColors.muted,
                  ),
                ),
                if (r == null && t.dueDate != null) ...[
                  const SizedBox(height: 6),
                  LearnChip(
                    overdue
                        ? 'Overdue · ${learnShortDate(t.dueDate)}'
                        : 'Due ${learnShortDate(t.dueDate)}',
                    fg: overdue ? kLearnRed : kLearnOrange,
                    bg: overdue ? kLearnRedBg : kLearnOrangeBg,
                  ),
                ],
              ],
            ),
          ),
          if (r != null)
            Column(
              children: [
                Text(
                  '${r.score}/${r.total}',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: learnPctColor(r.percent),
                  ),
                ),
                Text(
                  learnPct(r.percent),
                  style: const TextStyle(
                      fontSize: 10.5, color: ParentColors.muted),
                ),
              ],
            )
          else
            const Icon(Icons.chevron_right_rounded, color: ParentColors.muted),
        ],
      ),
    );
  }
}

// =====================================================================
// TAKE TEST
// =====================================================================
class ParentTakeTestScreen extends StatefulWidget {
  const ParentTakeTestScreen({super.key, required this.test});

  final AdminTest test;

  @override
  State<ParentTakeTestScreen> createState() => _ParentTakeTestScreenState();
}

class _ParentTakeTestScreenState extends State<ParentTakeTestScreen> {
  late final List<int?> _answers =
      List<int?>.filled(widget.test.questions.length, null);
  int _i = 0;
  bool _submitting = false;

  AdminTest get t => widget.test;

  Future<void> _submit() async {
    final skipped = _answers.where((a) => a == null).length;
    if (skipped > 0) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          title: const Text('Submit test?'),
          content: Text('$skipped question(s) are not answered yet.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Go back'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Submit'),
            ),
          ],
        ),
      );
      if (go != true) return;
    }
    setState(() => _submitting = true);
    try {
      await ParentLearning.instance.submitTest(t, _answers);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
        builder: (_) => ParentTestReviewScreen(test: t, answers: _answers),
      ));
    } catch (e) {
      if (mounted) {
        setState(() => _submitting = false);
        learnSnack(context, 'Could not submit: $e', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (t.questions.isEmpty) {
      return const LearnPage(
        title: 'Test',
        subtitle: '',
        children: [LearnEmpty(Icons.quiz_rounded, 'This test has no questions.')],
      );
    }
    final q = t.questions[_i];
    final last = _i == t.questions.length - 1;

    return LearnPage(
      title: t.title,
      subtitle: '${t.subject} · ${t.chapter}',
      children: [
        Row(
          children: [
            Text(
              'Question ${_i + 1} of ${t.questions.length}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: ParentColors.muted,
              ),
            ),
            const Spacer(),
            Text(
              '${_answers.where((a) => a != null).length} answered',
              style: const TextStyle(fontSize: 11, color: ParentColors.muted),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: (_i + 1) / t.questions.length,
            minHeight: 7,
            backgroundColor: ParentColors.tint,
            color: kLearnPurple,
          ),
        ),
        const SizedBox(height: 16),
        LearnCard(
          padding: const EdgeInsets.all(18),
          child: Text(
            q.question,
            style: const TextStyle(
              fontSize: 18,
              height: 1.35,
              fontWeight: FontWeight.w800,
              color: ParentColors.dark,
            ),
          ),
        ),
        const SizedBox(height: 4),
        for (var o = 0; o < q.options.length; o++)
          OptionTile(
            letter: String.fromCharCode(65 + o),
            text: q.options[o],
            selected: _answers[_i] == o,
            onTap: () => setState(() => _answers[_i] = o),
          ),
        const SizedBox(height: 14),
        Row(
          children: [
            if (_i > 0)
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    side: const BorderSide(color: ParentColors.border),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => setState(() => _i--),
                  child: const Text('Previous'),
                ),
              ),
            if (_i > 0) const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: last ? kLearnGreen : ParentColors.primary,
                  minimumSize: const Size(0, 48),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _submitting
                    ? null
                    : last
                        ? _submit
                        : () => setState(() => _i++),
                child: _submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : Text(last ? 'Submit test' : 'Next'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// One answer option. In review mode pass [correct] / [wrong].
class OptionTile extends StatelessWidget {
  const OptionTile({
    super.key,
    required this.letter,
    required this.text,
    this.selected = false,
    this.correct = false,
    this.wrong = false,
    this.onTap,
  });

  final String letter;
  final String text;
  final bool selected;
  final bool correct;
  final bool wrong;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color fg;
    final Color bg;
    if (correct) {
      fg = kLearnGreen;
      bg = kLearnGreenBg;
    } else if (wrong) {
      fg = kLearnRed;
      bg = kLearnRedBg;
    } else if (selected) {
      fg = ParentColors.primary;
      bg = ParentColors.tintStrong;
    } else {
      fg = ParentColors.dark;
      bg = Colors.white;
    }
    return LearnCard(
      onTap: onTap,
      color: bg,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: fg.withValues(alpha: 0.5)),
            ),
            child: Text(
              letter,
              style: TextStyle(fontWeight: FontWeight.w900, color: fg),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ),
          if (correct)
            const Icon(Icons.check_circle_rounded, color: kLearnGreen)
          else if (wrong)
            const Icon(Icons.cancel_rounded, color: kLearnRed),
        ],
      ),
    );
  }
}

// =====================================================================
// REVIEW (score + correct answers)
// =====================================================================
class ParentTestReviewScreen extends StatefulWidget {
  const ParentTestReviewScreen({super.key, required this.test, this.answers});

  final AdminTest test;

  /// Answers just submitted; when null they are loaded from Firestore.
  final List<int?>? answers;

  @override
  State<ParentTestReviewScreen> createState() => _ParentTestReviewScreenState();
}

class _ParentTestReviewScreenState extends State<ParentTestReviewScreen> {
  List<int?>? _answers;

  @override
  void initState() {
    super.initState();
    _answers = widget.answers;
    if (_answers == null) {
      ParentLearning.instance.loadTestAnswers(widget.test.id).then((a) {
        if (mounted) {
          setState(() => _answers = [for (final x in a) x < 0 ? null : x]);
        }
      }).catchError((_) {
        if (mounted) setState(() => _answers = const []);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.test;
    final answers = _answers;
    var score = 0;
    if (answers != null) {
      for (var i = 0; i < t.questions.length; i++) {
        if (i < answers.length && answers[i] == t.questions[i].answerIndex) {
          score++;
        }
      }
    }
    final pct = t.questions.isEmpty ? 0 : score * 100 ~/ t.questions.length;

    return LearnPage(
      title: t.title,
      subtitle: '${t.subject} · ${t.chapter} · result',
      children: [
        if (answers == null)
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          LearnCard(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                LearnScoreRing(pct: pct, label: '$score/${t.questions.length}'),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pct >= 75
                            ? 'Excellent work! 🌟'
                            : pct >= 50
                                ? 'Good effort! 👍'
                                : 'Keep practising 💪',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: ParentColors.dark,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Go through the answers below with your child.',
                        style: TextStyle(
                            fontSize: 11.5, color: ParentColors.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < t.questions.length; i++) ...[
            LearnSectionTitle('Q${i + 1}. ${t.questions[i].question}'),
            for (var o = 0; o < t.questions[i].options.length; o++)
              OptionTile(
                letter: String.fromCharCode(65 + o),
                text: t.questions[i].options[o],
                correct: o == t.questions[i].answerIndex,
                wrong: i < answers.length &&
                    answers[i] == o &&
                    o != t.questions[i].answerIndex,
              ),
          ],
        ],
      ],
    );
  }
}
