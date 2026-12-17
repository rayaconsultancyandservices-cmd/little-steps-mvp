import 'package:flutter/material.dart';

import 'admin_state.dart';
import 'admin_widgets.dart';

// =====================================================================
// Shared widgets for the learning screens (lessons, tests, practice,
// homework, progress).
// =====================================================================

/// Colour for a percentage: green ≥ 75, orange ≥ 50, red otherwise.
Color pctColor(int? pct) {
  if (pct == null) return AdminColors.muted;
  if (pct >= 75) return AdminColors.green;
  if (pct >= 50) return AdminColors.orange;
  return AdminColors.red;
}

String pctText(int? pct) => pct == null ? '—' : '$pct%';

/// Small horizontal bar + percentage, for table cells.
class PercentBar extends StatelessWidget {
  const PercentBar(this.pct, {super.key, this.width = 110});

  final int? pct;
  final double width;

  @override
  Widget build(BuildContext context) {
    final c = pctColor(pct);
    return SizedBox(
      width: width,
      child: Row(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: pct == null ? 0 : pct!.clamp(0, 100) / 100,
                minHeight: 7,
                backgroundColor: AdminColors.border.withValues(alpha: 0.6),
                color: c,
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 38,
            child: Text(
              pctText(pct),
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: c,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

DataCell cellPercent(int? pct) => DataCell(PercentBar(pct));

/// Filter dropdown: 'All classes' (null) + every class.
Widget classFilter(
  AdminState s,
  String? value,
  ValueChanged<String?> onChanged, {
  double width = 200,
  bool allowAll = true,
}) {
  final valid = value == null || s.classes.any((c) => c.id == value);
  return AdminDropdown<String?>(
    label: 'Class',
    width: width,
    value: valid ? value : null,
    items: [
      if (allowAll)
        const DropdownMenuItem<String?>(value: null, child: Text('All classes')),
      for (final c in s.classes)
        DropdownMenuItem<String?>(value: c.id, child: Text(c.className)),
    ],
    onChanged: onChanged,
  );
}

/// Filter dropdown: 'All subjects' (null) + subjects.
Widget subjectFilter(String? value, ValueChanged<String?> onChanged,
    {double width = 180}) {
  return AdminDropdown<String?>(
    label: 'Subject',
    width: width,
    value: value,
    items: [
      const DropdownMenuItem<String?>(value: null, child: Text('All subjects')),
      for (final x in kSubjects)
        DropdownMenuItem<String?>(value: x, child: Text(x)),
    ],
    onChanged: onChanged,
  );
}

/// "Whole school" / "Choose classes" picker used inside dialogs.
/// Holds its own state; read [selectedIds] after the dialog closes.
class ClassTargetController {
  bool all = true;
  final Set<String> chosen = {};

  List<String> selectedIds(AdminState s) =>
      all ? s.classes.map((c) => c.id).toList() : chosen.toList();
}

class ClassTargetPicker extends StatelessWidget {
  const ClassTargetPicker({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  final ClassTargetController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final s = AdminState.instance;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Classes',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('All classes'),
              selected: controller.all,
              onSelected: (_) {
                controller.all = true;
                onChanged();
              },
            ),
            ChoiceChip(
              label: const Text('Choose classes'),
              selected: !controller.all,
              onSelected: (_) {
                controller.all = false;
                onChanged();
              },
            ),
            if (!controller.all)
              for (final c in s.classes)
                FilterChip(
                  label: Text(c.className),
                  selected: controller.chosen.contains(c.id),
                  onSelected: (v) {
                    v
                        ? controller.chosen.add(c.id)
                        : controller.chosen.remove(c.id);
                    onChanged();
                  },
                ),
          ],
        ),
      ],
    );
  }
}

/// Subject dropdown for forms (non-null).
Widget subjectField(String value, ValueChanged<String> onChanged) {
  return AdminDropdown<String>(
    label: 'Subject',
    width: double.infinity,
    value: value,
    items: [
      for (final x in kSubjects) DropdownMenuItem(value: x, child: Text(x)),
    ],
    onChanged: (v) => onChanged(v ?? value),
  );
}

/// Date button for dialogs.
Widget dateButton(
  BuildContext ctx,
  String emptyLabel,
  DateTime? value,
  ValueChanged<DateTime> onPicked,
) {
  return OutlinedButton.icon(
    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
    onPressed: () async {
      final now = DateTime.now();
      final d = await showDatePicker(
        context: ctx,
        initialDate: value ?? now,
        firstDate: DateTime(now.year - 1),
        lastDate: DateTime(now.year + 2),
      );
      if (d != null) onPicked(d);
    },
    icon: const Icon(Icons.event_rounded, size: 18),
    label: Text(value == null ? emptyLabel : fmtDate(value)),
  );
}

// ---------------------------------------------------------------------
// MCQ EDITOR
// ---------------------------------------------------------------------

/// Editable state for one multiple-choice question.
class McqDraft {
  McqDraft() {
    for (var i = 0; i < 3; i++) {
      options.add(TextEditingController());
    }
  }

  final question = TextEditingController();
  final List<TextEditingController> options = [];
  int answer = 0;

  bool get isValid =>
      question.text.trim().isNotEmpty &&
      options.where((o) => o.text.trim().isNotEmpty).length >= 2 &&
      answer < options.length &&
      options[answer].text.trim().isNotEmpty;

  McqQuestion build() {
    // Drop empty options and remap the answer index.
    final kept = <String>[];
    var ans = 0;
    for (var i = 0; i < options.length; i++) {
      final t = options[i].text.trim();
      if (t.isEmpty) continue;
      if (i == answer) ans = kept.length;
      kept.add(t);
    }
    return McqQuestion(
      question: question.text.trim(),
      options: kept,
      answerIndex: ans,
    );
  }

  void dispose() {
    question.dispose();
    for (final o in options) {
      o.dispose();
    }
  }
}

/// Edits one question: text, 2–5 options, a radio for the correct one.
class McqEditor extends StatelessWidget {
  const McqEditor({
    super.key,
    required this.draft,
    required this.onChanged,
    this.number,
    this.onRemove,
  });

  final McqDraft draft;
  final VoidCallback onChanged;
  final int? number;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AdminColors.pageBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AdminColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: draft.question,
                  onChanged: (_) => onChanged(),
                  decoration: InputDecoration(
                    labelText:
                        number == null ? 'Question' : 'Question $number',
                  ),
                ),
              ),
              if (onRemove != null)
                IconButton(
                  tooltip: 'Remove question',
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline_rounded,
                      color: AdminColors.red),
                ),
            ],
          ),
          const SizedBox(height: 8),
          const Text('Options (select the correct answer)',
              style: TextStyle(fontSize: 11, color: AdminColors.muted)),
          RadioGroup<int>(
            groupValue: draft.answer,
            onChanged: (v) {
              draft.answer = v ?? draft.answer;
              onChanged();
            },
            child: Column(
              children: [
                for (var i = 0; i < draft.options.length; i++)
                  Row(
                    children: [
                      Radio<int>(value: i),
                      Expanded(
                        child: TextField(
                          controller: draft.options[i],
                          onChanged: (_) => onChanged(),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'Option ${String.fromCharCode(65 + i)}',
                          ),
                        ),
                      ),
                      if (draft.options.length > 2)
                        IconButton(
                          tooltip: 'Remove option',
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            draft.options.removeAt(i).dispose();
                            if (draft.answer >= draft.options.length) {
                              draft.answer = 0;
                            }
                            onChanged();
                          },
                        ),
                    ],
                  ),
              ],
            ),
          ),
          if (draft.options.length < 5)
            TextButton.icon(
              onPressed: () {
                draft.options.add(TextEditingController());
                onChanged();
              },
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add option'),
            ),
        ],
      ),
    );
  }
}

/// Standard white dialog shell used by the learning screens.
Future<bool?> learningDialog(
  BuildContext context, {
  required String title,
  required Widget Function(BuildContext ctx, StateSetter setD) body,
  required bool Function(StateSetter setD) onSubmit,
  String submitText = 'Save',
  double width = 520,
}) {
  return showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text(title),
        content: SizedBox(
          width: width,
          child: SingleChildScrollView(child: body(ctx, setD)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: adminPrimaryButton(),
            onPressed: () {
              if (onSubmit(setD)) Navigator.pop(ctx, true);
            },
            child: Text(submitText),
          ),
        ],
      ),
    ),
  );
}
