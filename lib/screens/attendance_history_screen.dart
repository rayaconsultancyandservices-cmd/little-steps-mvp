import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/attendance_export.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/page_app_bar.dart';

/// Teacher: कोणत्याही तारखेची save केलेली हजेरी (फक्त पाहण्यासाठी).
class AttendanceHistoryScreen extends StatefulWidget {
  const AttendanceHistoryScreen({super.key});

  @override
  State<AttendanceHistoryScreen> createState() =>
      _AttendanceHistoryScreenState();
}

class _AttendanceHistoryScreenState extends State<AttendanceHistoryScreen> {
  static const _colors = {
    'P': Color(0xFF1E9E6A),
    'A': Color(0xFFE5675F),
    'L': Color(0xFFDB8F2E),
  };
  static const _names = {'P': 'Present', 'A': 'Absent', 'L': 'Late'};

  final DateTime _today = DateUtils.dateOnly(DateTime.now());
  late DateTime _date = _today;
  late Stream<QuerySnapshot<Map<String, dynamic>>> _stream = _load(_date);

  Stream<QuerySnapshot<Map<String, dynamic>>> _load(DateTime date) {
    return FirebaseFirestore.instance
        .collection('attendance')
        .where('classId', isEqualTo: AppState.instance.classId)
        .where('day', isEqualTo: AppState.dayKey(date))
        .snapshots();
  }

  void _show(DateTime date) {
    setState(() {
      _date = DateUtils.dateOnly(date);
      _stream = _load(_date);
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2024),
      lastDate: _today,
    );
    if (picked != null && mounted) _show(picked);
  }

  static const _monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June', //
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  String _shortDate(String dayKey) => dayKey.split('-').reversed.join('-');

  /// Report साठी data: निवडलेला दिवस किंवा त्याचा पूर्ण महिना.
  Future<List<Map<String, dynamic>>> _fetch(bool month) async {
    final col = FirebaseFirestore.instance
        .collection('attendance')
        .where('classId', isEqualTo: AppState.instance.classId);

    if (!month) {
      final snap = await col
          .where('day', isEqualTo: AppState.dayKey(_date))
          .get();
      return [for (final d in snap.docs) d.data()];
    }

    // महिन्यातले आठवडे वापरतो, म्हणजे नवीन Firestore index लागत नाही.
    final first = DateTime(_date.year, _date.month, 1);
    final last = DateTime(_date.year, _date.month + 1, 0);
    final weeks = <String>{
      for (var i = 0; i < last.day; i++)
        AppState.weekKey(DateTime(first.year, first.month, 1 + i)),
    };
    final snap = await col.where('week', whereIn: weeks.toList()).get();
    final from = AppState.dayKey(first);
    final to = AppState.dayKey(last.isAfter(_today) ? _today : last);
    return [
      for (final d in snap.docs)
        if (((d.data()['day'] ?? '') as String).compareTo(from) >= 0 &&
            ((d.data()['day'] ?? '') as String).compareTo(to) <= 0)
          d.data(),
    ]..sort((a, b) => (a['day'] as String).compareTo(b['day'] as String));
  }

  /// student == null म्हणजे पूर्ण वर्ग.
  List<ReportTable> _tables(
      List<Map<String, dynamic>> records,
      ChildInfo? student,
      bool month,
      ) {
    final students = student == null ? AppState.instance.students : [student];

    List<Map<String, dynamic>> of(String id) =>
        records.where((r) => r['studentId'] == id).toList();
    String status(Object? code) => _names[code] ?? 'Not marked';
    int count(List<Map<String, dynamic>> list, String code) =>
        list.where((r) => r['status'] == code).length;

    if (!month) {
      return [
        [
          ['Roll no.', 'Name', 'Status', 'Reason'],
          for (final s in students)
            [
              s.rollNo,
              s.name,
              status(of(s.id).firstOrNull?['status']),
              '${of(s.id).firstOrNull?['reason'] ?? ''}',
            ],
        ],
      ];
    }

    // एका विद्यार्थ्याचा report: तारखेनुसार यादी (जास्तीत जास्त 31 ओळी).
    if (student != null) {
      final list = of(student.id);
      final p = count(list, 'P'), a = count(list, 'A'), l = count(list, 'L');
      final total = p + a + l;
      return [
        [
          ['Roll no.', 'Name', 'Present', 'Absent', 'Late', 'Attendance'],
          [
            student.rollNo,
            student.name,
            p,
            a,
            l,
            total == 0 ? '-' : '${((p + l) * 100 / total).round()}%',
          ],
        ],
        [
          ['Date', 'Status', 'Reason'],
          for (final r in list)
            [
              _shortDate(r['day'] as String),
              status(r['status']),
              '${r['reason'] ?? ''}',
            ],
        ],
      ];
    }

    // पूर्ण वर्ग: register. प्रत्येक विद्यार्थी एक ओळ, प्रत्येक तारीख एक column.
    // महिन्यातल्या सर्व तारखा (हजेरी घेतली नसेल तरी).
    final lastDay = DateTime(_date.year, _date.month + 1, 0).day;
    final days = [
      for (var i = 1; i <= lastDay; i++)
        AppState.dayKey(DateTime(_date.year, _date.month, i)),
    ];

    final ReportTable register = [
      [
        'Roll',
        'Name',
        for (final d in days) d.substring(d.length - 2), // फक्त दिवस: 28, 29
        'P',
        'A',
        'L',
        '%',
      ],
    ];
    for (final s in students) {
      final list = of(s.id);
      final byDay = {for (final r in list) r['day']: r['status']};
      final p = count(list, 'P'), a = count(list, 'A'), l = count(list, 'L');
      final total = p + a + l;
      register.add([
        s.rollNo,
        s.name,
        for (final d in days) '${byDay[d] ?? '-'}',
        p,
        a,
        l,
        total == 0 ? '-' : '${((p + l) * 100 / total).round()}%',
      ]);
    }

    // प्रत्येक तारखेची एकूण संख्या (फक्त या वर्गातील विद्यार्थी).
    final ids = {for (final s in students) s.id};
    final classRecords =
    records.where((r) => ids.contains(r['studentId'])).toList();
    for (final code in ['P', 'A', 'L']) {
      register.add([
        '',
        'Total ${_names[code]}',
        for (final d in days)
        // त्या दिवशी हजेरी घेतलीच नसेल तर '-'.
          classRecords.any((r) => r['day'] == d)
              ? count(classRecords.where((r) => r['day'] == d).toList(), code)
              : '-',
        // महिन्याची बेरीज, त्या त्या P / A / L column मध्ये.
        for (final c in ['P', 'A', 'L'])
          c == code ? count(classRecords, code) : '',
        '',
      ]);
    }

    // खाली फक्त कारण लिहिलेल्या नोंदी.
    final names = {for (final s in students) s.id: s.name};
    final ReportTable reasons = [
      ['Date', 'Name', 'Status', 'Reason'],
      for (final r in records)
        if (names.containsKey(r['studentId']) &&
            '${r['reason'] ?? ''}'.trim().isNotEmpty)
          [
            _shortDate(r['day'] as String),
            names[r['studentId']]!,
            status(r['status']),
            '${r['reason']}',
          ],
    ];
    return [register, if (reasons.length > 1) reasons];
  }

  Future<void> _export(
      ChildInfo? student, {
        required bool month,
        required bool pdf,
        required bool share,
      }) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) =>
        messenger.showSnackBar(SnackBar(content: Text(text)));

    try {
      final records = await _fetch(month);
      final hasData = records.any(
            (r) => student == null || r['studentId'] == student.id,
      );
      if (!hasData) return say('No attendance saved for this period.');

      final period = month
          ? '${_monthNames[_date.month - 1]} ${_date.year}'
          : _shortDate(AppState.dayKey(_date));
      final who = student?.name ?? 'Class ${AppState.instance.className}';
      final title = 'Attendance Report - $who';
      final subtitle = student == null
          ? period
          : 'Class ${AppState.instance.className}, $period';
      final tables = _tables(records, student, month);

      final bytes = pdf
          ? await AttendanceExport.pdf(title, subtitle, tables)
          : AttendanceExport.excel(title, subtitle, tables);
      final base = 'Attendance_${who}_$period'.replaceAll(
        RegExp(r'[^A-Za-z0-9_-]+'),
        '_',
      );
      final fileName = '$base.${pdf ? 'pdf' : 'xlsx'}';

      if (share) {
        await AttendanceExport.share(fileName, bytes, '$title, $period');
      } else if (await AttendanceExport.download(fileName, bytes)) {
        say('File saved: $fileName');
      }
    } catch (e) {
      say('Could not create the report: $e');
    }
  }

  Future<void> _openExport(ChildInfo? student) async {
    var month = true;
    var pdf = true;

    final share = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  student == null ? 'Class report' : '${student.name} report',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (student == null)
                  const Text(
                    'Contains all students. For school use, do not send to parents.',
                    style: TextStyle(fontSize: 11, color: AppColors.muted),
                  ),
                const SizedBox(height: 14),
                SegmentedButton<bool>(
                  segments: [
                    const ButtonSegment(value: true, label: Text('Full month')),
                    ButtonSegment(
                      value: false,
                      label: Text(_shortDate(AppState.dayKey(_date))),
                    ),
                  ],
                  selected: {month},
                  onSelectionChanged: (v) => setSheet(() => month = v.first),
                ),
                const SizedBox(height: 10),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('PDF')),
                    ButtonSegment(value: false, label: Text('Excel')),
                  ],
                  selected: {pdf},
                  onSelectionChanged: (v) => setSheet(() => pdf = v.first),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.pop(ctx, false),
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: const Text('Download'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => Navigator.pop(ctx, true),
                        icon: const Icon(Icons.share_rounded, size: 18),
                        label: const Text('Share'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (share == null || !mounted) return;
    await _export(student, month: month, pdf: pdf, share: share);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7F8),
      appBar: buildPageAppBar(
        title: 'Attendance History',
        subtitle: AppState.instance.className,
        onBack: () => Navigator.pop(context),
        actions: [
          IconButton(
            tooltip: 'Download or share class report',
            icon: const Icon(Icons.ios_share_rounded, size: 20),
            onPressed: () => _openExport(null),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            _dateBar(),
            Expanded(
              child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                // तारीख बदलली की जुना data दिसू नये.
                key: ValueKey(_date),
                stream: _stream,
                builder: (context, snap) {
                  if (snap.hasError) {
                    return _message('Could not load attendance.');
                  }
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snap.data!.docs.isEmpty) {
                    return _message('No attendance saved for this date.');
                  }
                  return _records(snap.data!.docs);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _message(String text) =>
      Center(child: Text(text, style: const TextStyle(fontSize: 13)));

  Widget _dateBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Previous day',
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: () =>
                _show(DateTime(_date.year, _date.month, _date.day - 1)),
          ),
          Expanded(
            child: TextButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.calendar_today_rounded, size: 16),
              label: Text(
                _date == _today
                    ? 'Today, ${AppState.dateLabel(_date)}'
                    : '${AppState.dateLabel(_date)} ${_date.year}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Next day',
            icon: const Icon(Icons.chevron_right_rounded),
            // आजच्या पुढची तारीख नाही.
            onPressed: _date.isBefore(_today)
                ? () => _show(DateTime(_date.year, _date.month, _date.day + 1))
                : null,
          ),
        ],
      ),
    );
  }

  Widget _records(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    final byStudent = {
      for (final d in docs) (d.data()['studentId'] ?? '') as String: d.data(),
    };
    final students = AppState.instance.students;
    int count(String code) =>
        byStudent.values.where((r) => r['status'] == code).length;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            for (final code in const ['P', 'A', 'L']) _summary(code, count(code)),
          ],
        ),
        const SizedBox(height: 12),
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            'Tap a student to share only that child\'s report with the parent.',
            style: TextStyle(color: AppColors.muted, fontSize: 11),
          ),
        ),
        for (final s in students)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _openExport(s),
            child: _studentRow(s.name, s.rollNo, byStudent[s.id]),
          ),
      ],
    );
  }

  Widget _summary(String code, int total) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Text(
              '$total',
              style: TextStyle(
                color: _colors[code],
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              _names[code]!,
              style: const TextStyle(color: AppColors.muted, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _studentRow(String name, int rollNo, Map<String, dynamic>? record) {
    final code = (record?['status'] ?? '') as String;
    final reason = (record?['reason'] ?? '') as String;
    final color = _colors[code] ?? AppColors.muted;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    color: AppColors.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  reason.isEmpty
                      ? 'Roll no. $rollNo'
                      : 'Roll no. $rollNo, $reason',
                  style: const TextStyle(color: AppColors.muted, fontSize: 11),
                ),
              ],
            ),
          ),
          Text(
            _names[code] ?? 'Not marked',
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}