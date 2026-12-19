import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'admin_learning_widgets.dart';
import 'admin_state.dart';
import 'admin_widgets.dart';

/// Homework & progress reports for parents.
///  • Homework tab: assign homework to classes, tick who has completed it.
///  • Reports tab: send each student's progress report (with remarks) to
///    their parent; see which parents have opened it.
class AdminHomeworkScreen extends StatefulWidget {
  const AdminHomeworkScreen({super.key});

  @override
  State<AdminHomeworkScreen> createState() => _AdminHomeworkScreenState();
}

class _AdminHomeworkScreenState extends State<AdminHomeworkScreen> {
  int _tab = 0; // 0 homework, 1 reports
  String? _classId;
  String? _openHw;

  // ---- reports ----
  String? _reportClass;
  final _period = TextEditingController(text: _defaultPeriod());
  final Map<String, TextEditingController> _remarks = {};
  bool _sending = false;

  static String _defaultPeriod() {
    final n = DateTime.now();
    return '${AppState.monthShort(n.month)} ${n.year}';
  }

  @override
  void dispose() {
    _period.dispose();
    for (final c in _remarks.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _remarkFor(String studentId) =>
      _remarks.putIfAbsent(studentId, TextEditingController.new);

  // ------------------------------------------------------------------
  // HOMEWORK
  // ------------------------------------------------------------------
  Future<void> _assign() async {
    final s = AdminState.instance;
    if (s.classes.isEmpty) {
      adminSnack(context, 'Create a class first.', error: true);
      return;
    }
    final formKey = GlobalKey<FormState>();
    final title = TextEditingController();
    final details = TextEditingController();
    final chapter = TextEditingController(); // NEW: optional
    var subject = kSubjects.first;
    DateTime? due = DateTime.now().add(const Duration(days: 1));
    final target = ClassTargetController();
    if (_classId != null) {
      target
        ..all = false
        ..chosen.add(_classId!);
    }

    final ok = await learningDialog(
      context,
      title: 'Assign homework',
      submitText: 'Assign',
      onSubmit: (_) =>
      formKey.currentState!.validate() && target.selectedIds(s).isNotEmpty,
      body: (ctx, setD) => Form(
        key: formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            dialogField(title, 'Title', required: true,
                hint: 'e.g. Colour the apple worksheet'),
            dialogField(details, 'Instructions for parents',
                required: true, maxLines: 3),
            Row(
              children: [
                Expanded(
                    child: subjectField(subject, (v) => setD(() => subject = v))),
                const SizedBox(width: 12),
                // NEW: optional chapter (Syllabus मधला नंबर, उदा. 3)
                Expanded(
                  child: TextFormField(
                    controller: chapter,
                    decoration: const InputDecoration(
                      labelText: 'Chapter (optional)',
                      hintText: 'e.g. 3',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            dateButton(ctx, 'Due date', due, (d) => setD(() => due = d)),
            const SizedBox(height: 14),
            ClassTargetPicker(controller: target, onChanged: () => setD(() {})),
          ],
        ),
      ),
    );

    if (ok != true) return;
    try {
      final ids = target.selectedIds(s);
      await s.addHomework(
        classIds: ids,
        subject: subject,
        chapter: chapter.text,
        title: title.text,
        details: details.text,
        dueDate: due,
      );
      if (mounted) adminSnack(context, 'Homework assigned to ${ids.length} class(es)');
    } catch (e) {
      if (mounted) adminSnack(context, '$e', error: true);
    }
  }

  Future<void> _deleteHw(AdminHomework h) async {
    final ok = await adminConfirm(
      context,
      title: 'Delete homework?',
      message: '"${h.title}" will be removed for '
          '${AdminState.instance.classNameOf(h.classId)}.',
    );
    if (!ok) return;
    try {
      await AdminState.instance.deleteHomework(h);
    } catch (e) {
      if (mounted) adminSnack(context, '$e', error: true);
    }
  }

  Future<void> _toggleDone(AdminHomework h, String studentId, bool done) async {
    try {
      await AdminState.instance.setHomeworkDone(h, studentId, done);
    } catch (e) {
      if (mounted) adminSnack(context, '$e', error: true);
    }
  }

  // ------------------------------------------------------------------
  // REPORTS
  // ------------------------------------------------------------------
  Future<void> _sendReports(List<ChildInfo> students) async {
    if (_period.text.trim().isEmpty) {
      adminSnack(context, 'Enter the report period (e.g. Term 1).', error: true);
      return;
    }
    if (students.isEmpty) {
      adminSnack(context, 'No students in this class.', error: true);
      return;
    }
    final ok = await adminConfirm(
      context,
      title: 'Send ${students.length} progress report(s)?',
      message: 'Each parent will receive their child\'s "${_period.text.trim()}" '
          'report with the current scores and your remarks.',
      confirmText: 'Send',
      danger: false,
    );
    if (!ok) return;
    setState(() => _sending = true);
    try {
      await AdminState.instance.sendProgressReports(
        students: students,
        period: _period.text,
        remarks: {
          for (final st in students) st.id: _remarks[st.id]?.text ?? '',
        },
      );
      for (final st in students) {
        _remarks[st.id]?.clear();
      }
      if (mounted) adminSnack(context, '${students.length} report(s) sent to parents');
    } catch (e) {
      if (mounted) adminSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _deleteReport(ProgressReport r) async {
    final ok = await adminConfirm(
      context,
      title: 'Delete report?',
      message: 'This "${r.period}" report will be removed for '
          '${AdminState.instance.studentName(r.studentId)}\'s parent.',
    );
    if (!ok) return;
    try {
      await AdminState.instance.deleteReport(r);
    } catch (e) {
      if (mounted) adminSnack(context, '$e', error: true);
    }
  }

  // ------------------------------------------------------------------
  // BUILD
  // ------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AdminState.instance,
      builder: (context, _) {
        final s = AdminState.instance;
        return AdminPage(
          title: 'Homework & Progress Reports',
          subtitle: 'Assign homework and send progress reports to parents',
          actions: [
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 0, label: Text('Homework')),
                ButtonSegment(value: 1, label: Text('Progress reports')),
              ],
              selected: {_tab},
              onSelectionChanged: (v) => setState(() => _tab = v.first),
            ),
            if (_tab == 0)
              FilledButton.icon(
                style: adminPrimaryButton(),
                onPressed: _assign,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Assign homework'),
              ),
          ],
          child: Column(
            children: [
              ErrorBanner(s.lastError),
              if (_tab == 0) ..._homeworkTab(s) else ..._reportsTab(s),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _homeworkTab(AdminState s) {
    final list = s.homework
        .where((h) => _classId == null || h.classId == _classId)
        .toList();
    final open = list.where((h) => h.id == _openHw).firstOrNull;
    final today = DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);

    return [
      AdminCard(
        title: 'Homework (${list.length})',
        trailing: classFilter(
            s, _classId, (v) => setState(() => _classId = v), width: 180),
        child: AdminTable(
          emptyText: s.homework.isEmpty
              ? 'No homework yet. Use "Assign homework" to add one.'
              : 'No homework for this class.',
          columns: const [
            'Title',
            'Subject',
            'Class',
            'Assigned',
            'Due',
            'Completed',
            '',
          ],
          rows: [
            for (final h in list)
                  () {
                final n = s.studentsOfClass(h.classId).length;
                final done = h.completedBy.length;
                final overdue = h.dueDate != null &&
                    h.dueDate!.isBefore(todayDate) &&
                    done < n;
                return DataRow(
                  selected: h.id == _openHw,
                  cells: [
                    cellText(h.title, bold: true),
                    cellText(h.chapter.isEmpty
                        ? h.subject
                        : '${h.subject} · Ch ${h.chapter}'),
                    cellText(s.classNameOf(h.classId)),
                    cellText(fmtDate(h.assignedAt)),
                    DataCell(overdue
                        ? StatusChip('${fmtDate(h.dueDate)} · overdue',
                        AdminColors.red)
                        : Text(fmtDate(h.dueDate),
                        style: const TextStyle(fontSize: 13))),
                    DataCell(Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PercentBar(n == 0 ? null : done * 100 ~/ n, width: 90),
                        const SizedBox(width: 6),
                        Text('$done/$n',
                            style: const TextStyle(
                                fontSize: 12, color: AdminColors.muted)),
                      ],
                    )),
                    DataCell(Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Mark students',
                          icon: const Icon(Icons.checklist_rounded,
                              size: 19, color: AdminColors.blue),
                          onPressed: () => setState(() =>
                          _openHw = _openHw == h.id ? null : h.id),
                        ),
                        IconButton(
                          tooltip: 'Delete',
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 19, color: AdminColors.red),
                          onPressed: () => _deleteHw(h),
                        ),
                      ],
                    )),
                  ],
                );
              }(),
          ],
        ),
      ),
      if (open != null)
        AdminCard(
          title: '${open.title} · ${s.classNameOf(open.classId)}',
          trailing: IconButton(
            tooltip: 'Close',
            onPressed: () => setState(() => _openHw = null),
            icon: const Icon(Icons.close_rounded, size: 20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(open.details,
                  style:
                  const TextStyle(fontSize: 13, color: AdminColors.muted)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final st in s.studentsOfClass(open.classId))
                    FilterChip(
                      label: Text('${st.rollNo}. ${st.name}'),
                      selected: open.completedBy.contains(st.id),
                      selectedColor: AdminColors.green.withValues(alpha: 0.18),
                      checkmarkColor: AdminColors.green,
                      onSelected: (v) => _toggleDone(open, st.id, v),
                    ),
                ],
              ),
              if (s.studentsOfClass(open.classId).isEmpty)
                const EmptyState('No students in this class.'),
            ],
          ),
        ),
    ];
  }

  List<Widget> _reportsTab(AdminState s) {
    final cls = s.classes.any((c) => c.id == _reportClass)
        ? _reportClass
        : (s.classes.isEmpty ? null : s.classes.first.id);
    final students = cls == null ? <ChildInfo>[] : s.studentsOfClass(cls);
    final sent = s.reports
        .where((r) => cls == null || r.classId == cls)
        .toList();

    return [
      AdminCard(
        title: 'Prepare progress reports',
        trailing: Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            classFilter(s, cls, (v) => setState(() => _reportClass = v),
                width: 180, allowAll: false),
            SizedBox(
              width: 180,
              child: TextField(
                controller: _period,
                decoration: const InputDecoration(
                  labelText: 'Report period',
                  hintText: 'e.g. Term 1',
                ),
              ),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AdminTable(
              emptyText: s.classes.isEmpty
                  ? 'Create a class first.'
                  : 'No students in this class.',
              columns: const [
                'Roll',
                'Student',
                'Overall',
                'Tests',
                'Homework',
                'Practice',
                'Attendance',
                'Remarks for parent',
              ],
              rows: [
                for (final st in students)
                      () {
                    final sm = s.summaryOfStudent(st);
                    return DataRow(cells: [
                      cellText('${st.rollNo}'),
                      cellText(st.name, bold: true),
                      DataCell(StatusChip(
                        '${pctText(sm.overall)}  ${sm.grade}',
                        pctColor(sm.overall),
                      )),
                      cellText(pctText(sm.testAvg)),
                      cellText(pctText(sm.homeworkPct)),
                      cellText(pctText(sm.practicePct)),
                      cellText(pctText(sm.attendancePct)),
                      DataCell(SizedBox(
                        width: 260,
                        child: TextField(
                          controller: _remarkFor(st.id),
                          style: const TextStyle(fontSize: 13),
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText: 'e.g. Reads well, practise counting',
                          ),
                        ),
                      )),
                    ]);
                  }(),
              ],
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              style: adminPrimaryButton(),
              onPressed: _sending || students.isEmpty
                  ? null
                  : () => _sendReports(students),
              icon: _sending
                  ? const SizedBox(
                height: 16,
                width: 16,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white),
              )
                  : const Icon(Icons.send_rounded, size: 18),
              label: Text('Send reports to ${students.length} parents'),
            ),
          ],
        ),
      ),
      AdminCard(
        title: 'Sent reports (${sent.length})',
        child: AdminTable(
          emptyText: 'No reports sent for this class yet.',
          columns: const [
            'Student',
            'Period',
            'Grade',
            'Tests',
            'Homework',
            'Attendance',
            'Remarks',
            'Sent',
            'Parent',
            '',
          ],
          rows: [
            for (final r in sent)
              DataRow(cells: [
                cellText(s.studentName(r.studentId), bold: true),
                cellText(r.period),
                DataCell(StatusChip(r.grade.isEmpty ? '—' : r.grade,
                    AdminColors.primary)),
                cellText(pctText(r.testAvg)),
                cellText(pctText(r.homeworkPct)),
                cellText(pctText(r.attendancePct)),
                cellText(r.remarks),
                cellText(fmtDate(r.sentAt)),
                DataCell(StatusChip(
                  r.readByParent ? 'Read' : 'Unread',
                  r.readByParent ? AdminColors.green : AdminColors.orange,
                )),
                DataCell(IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline_rounded,
                      size: 19, color: AdminColors.red),
                  onPressed: () => _deleteReport(r),
                )),
              ]),
          ],
        ),
      ),
    ];
  }
}