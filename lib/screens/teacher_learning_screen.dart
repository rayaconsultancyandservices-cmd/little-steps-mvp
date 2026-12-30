import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../Admin/admin_learning_models.dart';
import '../Parents/parent_home_screen.dart' show ParentColors;
import '../Parents/parent_learning_widgets.dart';
import '../state/app_state.dart';
import '../widgets/page_app_bar.dart';
import 'syllabus_screen.dart';

/// Teacher ला दिसणारा वर्गाचा learning data.
class _Data {
  List<AdminLesson> lessons = [];
  List<AdminTest> tests = [];
  List<PracticeQuestion> practice = [];
  List<AdminHomework> homework = [];
  List<ChildInfo> students = [];
  final Map<String, List<TestResult>> results = {}; // studentId -> results
  final Map<String, List<PracticeAttempt>> attempts = {};
  final Map<String, List<ProgressReport>> reports = {};
  List<String> attendance = [];

  static Future<_Data> load() async {
    final db = FirebaseFirestore.instance;
    final classId = AppState.instance.classId;
    final cls = db.collection('classes').doc(classId);
    final from = AppState.dayKey(
        DateTime.now().subtract(const Duration(days: 60)));
    final data = _Data()..students = [...AppState.instance.students];

    final snaps = await Future.wait([
      cls.collection('lessons').get(),
      cls.collection('chapterTests').get(),
      cls
          .collection('practiceQuestions')
          .where('day', isGreaterThanOrEqualTo: from)
          .get(),
      cls.collection('homework').get(),
      db.collection('attendance').where('classId', isEqualTo: classId).get(),
    ]);
    data.lessons = snaps[0].docs.map(AdminLesson.fromDoc).toList();
    data.tests = snaps[1]
        .docs
        .map(AdminTest.fromDoc)
        .where((t) => t.published)
        .toList();
    data.practice = snaps[2].docs.map(PracticeQuestion.fromDoc).toList()
      ..sort((a, b) => b.day.compareTo(a.day));
    data.homework = snaps[3].docs.map(AdminHomework.fromDoc).toList();
    data.attendance = [
      for (final d in snaps[4].docs)
        if ('${d.data()['day'] ?? ''}'.compareTo(from) >= 0)
          '${d.data()['status'] ?? ''}',
    ];

    await Future.wait(data.students.map((s) async {
      final me = db.collection('students').doc(s.id);
      final r = await Future.wait([
        me.collection('testResults').get(),
        me.collection('practiceAttempts').get(),
        me.collection('progressReports').get(),
      ]);
      data.results[s.id] = r[0].docs.map(TestResult.fromDoc).toList();
      data.attempts[s.id] = r[1].docs.map(PracticeAttempt.fromDoc).toList();
      data.reports[s.id] = r[2].docs.map(ProgressReport.fromDoc).toList();
    }));
    return data;
  }

  int? pct(int part, int total) => total == 0 ? null : part * 100 ~/ total;

  int? average(Iterable<int> v) =>
      v.isEmpty ? null : v.reduce((a, b) => a + b) ~/ v.length;

  /// या वर्गातील किती विद्यार्थी या list मध्ये आहेत.
  int countIn(List<String> ids) =>
      students.where((s) => ids.contains(s.id)).length;

  LearningSummary get summary {
    final res = results.values.expand((e) => e).toList();
    final att = attempts.values.expand((e) => e).toList();
    final done = homework.fold<int>(0, (a, h) => a + countIn(h.completedBy));
    final views = lessons.fold<int>(0, (a, l) => a + countIn(l.viewedBy));
    final hwTotal = homework.length * students.length;
    return LearningSummary(
      testAvg: average(res.map((r) => r.percent)),
      testsTaken: res.length,
      homeworkPct: pct(done, hwTotal),
      homeworkDone: done,
      homeworkTotal: hwTotal,
      attendancePct:
      pct(attendance.where((s) => s != 'A').length, attendance.length),
      practicePct: pct(att.where((a) => a.correct).length, att.length),
      practiceAttempts: att.length,
      lessonsViewed: views,
      lessonsTotal: lessons.length * students.length,
    );
  }
}

void _push(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

Widget _row(String title, String note,
    {VoidCallback? onTap, IconData icon = Icons.person_rounded}) =>
    LearnCard(
      onTap: onTap,
      child: Row(
        children: [
          LearnIconBox(icon),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: ParentColors.dark)),
                const SizedBox(height: 3),
                Text(note,
                    style: const TextStyle(
                        fontSize: 11, color: ParentColors.muted)),
              ],
            ),
          ),
        ],
      ),
    );

/// Home सारखा background आणि Class Diary सारखा header (back arrow सह).
Widget _page(
    BuildContext context, {
      required String title,
      required String subtitle,
      required List<Widget> children,
      List<Widget>? actions,
    }) =>
    Scaffold(
      backgroundColor: const Color(0xFFF4F7F8),
      appBar: buildPageAppBar(
        title: title,
        subtitle: subtitle,
        onBack: () => Navigator.maybePop(context),
        actions: actions,
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
          children: children,
        ),
      ),
    );

/// सगळ्या detail screens साठी एकच साधी list.
class _ListPage extends StatelessWidget {
  const _ListPage(this.title, this.children);

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => _page(
    context,
    title: title,
    subtitle: 'Class ${AppState.instance.className}',
    children: children.isEmpty
        ? const [LearnEmpty(Icons.inbox_rounded, 'Nothing here yet.')]
        : children,
  );
}

class TeacherLearningScreen extends StatefulWidget {
  const TeacherLearningScreen({super.key});

  @override
  State<TeacherLearningScreen> createState() => _TeacherLearningScreenState();
}

class _TeacherLearningScreenState extends State<TeacherLearningScreen> {
  late Future<_Data> _future = _Data.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Data>(
      future: _future,
      builder: (context, snap) {
        final d = snap.data;
        return _page(
          context,
          title: 'Class Learning',
          subtitle: 'Class progress · ${AppState.instance.className}',
          actions: [
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => setState(() {
                _future = _Data.load();
              }),
            ),
          ],
          children: [
            if (snap.connectionState != ConnectionState.done)
              const Center(child: CircularProgressIndicator())
            else if (snap.hasError || d == null)
              LearnError('Could not load learning data: ${snap.error}')
            else
              ..._content(context, d),
          ],
        );
      },
    );
  }

  List<Widget> _content(BuildContext context, _Data d) {
    final sm = d.summary;
    final n = d.students.length;
    final subjectOf = {for (final t in d.tests) t.id: t.subject};
    final scores = <String, List<int>>{};
    for (final r in d.results.values.expand((e) => e)) {
      final subject = subjectOf[r.testId];
      if (subject != null) (scores[subject] ??= []).add(r.percent);
    }

    final tiles = [
      _tile(Icons.ondemand_video_rounded, 'Video lessons',
          '${d.lessons.length} lessons', () => _videos(d)),
      _tile(Icons.quiz_rounded, 'Chapter tests', '${d.tests.length} tests',
              () => _tests(d)),
      _tile(Icons.bolt_rounded, 'Daily practice',
          '${d.practice.length} questions', () => _practice(d)),
      _tile(Icons.assignment_rounded, 'Homework', '${d.homework.length} given',
              () => _homework(d)),
      _tile(Icons.workspace_premium_rounded, 'Progress reports',
          '${d.reports.values.expand((e) => e).length} reports',
              () => _reports(d)),
      _tile(Icons.checklist_rounded, 'Syllabus', 'Chapters & progress',
              () => _push(context, const SyllabusScreen())),
    ];

    return [
      LearnCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            LearnScoreRing(pct: sm.overall, label: sm.grade),
            const SizedBox(height: 12),
            LearnBar(label: 'Chapter tests', pct: sm.testAvg),
            LearnBar(label: 'Homework', pct: sm.homeworkPct),
            LearnBar(label: 'Daily practice', pct: sm.practicePct),
            LearnBar(label: 'Attendance', pct: sm.attendancePct),
            LearnBar(
                label: 'Lessons watched',
                pct: d.pct(sm.lessonsViewed, sm.lessonsTotal)),
          ],
        ),
      ),
      const LearnSectionTitle('Learn & practise'),
      LayoutBuilder(
        builder: (context, c) => Wrap(
          spacing: 10,
          children: [
            for (final t in tiles)
              SizedBox(width: (c.maxWidth - 10) / 2, child: t),
          ],
        ),
      ),
      if (scores.isNotEmpty) ...[
        const LearnSectionTitle('Subject-wise test scores'),
        LearnCard(
          child: Column(
            children: [
              for (final e in scores.entries)
                LearnBar(label: e.key, pct: d.average(e.value)),
            ],
          ),
        ),
      ],
      Text('$n students',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 11, color: ParentColors.muted)),
    ];
  }

  Widget _tile(IconData icon, String title, String note, VoidCallback onTap) =>
      _row(title, note, icon: icon, onTap: onTap);

  /// विद्यार्थ्यांची यादी, प्रत्येकाच्या माहितीसह.
  void _students(String title, _Data d, String Function(ChildInfo) note) =>
      _push(context,
          _ListPage(title, [for (final s in d.students) _row(s.name, note(s))]));

  void _videos(_Data d) => _push(
    context,
    _ListPage('Video Lessons', [
      for (final x in d.lessons) ...[
        _row(
          x.title,
          '${x.subject} · ${x.chapter}\nTap to play',
          icon: Icons.play_arrow_rounded,
          onTap: () => _play(x.url),
        ),
        TextButton(
          onPressed: () => _students(x.title, d,
                  (s) => x.viewedBy.contains(s.id) ? 'Watched ✓' : 'Not watched'),
          child: Text(
              'Watched by ${d.countIn(x.viewedBy)}/${d.students.length}'),
        ),
      ],
    ]),
  );

  Future<void> _play(String url) async {
    final uri = Uri.tryParse(url);
    var ok = false;
    try {
      ok = uri != null &&
          await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok && mounted) {
      learnSnack(context, 'Could not open the video.', error: true);
    }
  }

  void _tests(_Data d) => _push(
    context,
    _ListPage('Chapter Tests', [
      for (final t in d.tests)
        _row(
          t.title,
          '${t.subject} · ${t.questions.length} questions · taken by '
              '${d.students.where((s) => d.results[s.id]!.any((r) => r.testId == t.id)).length}'
              '/${d.students.length}',
          icon: Icons.quiz_rounded,
          onTap: () => _students(t.title, d, (s) {
            final r = d.results[s.id]!.where((r) => r.testId == t.id);
            return r.isEmpty
                ? 'Not taken'
                : '${r.first.score}/${r.first.total} (${r.first.percent}%)';
          }),
        ),
    ]),
  );

  void _practice(_Data d) => _push(
    context,
    _ListPage('Daily Practice', [
      for (final q in d.practice)
        _row(
          q.mcq.question,
          '${q.day} · ${q.subject}\nAnswer: ${q.mcq.answerText}',
          icon: Icons.bolt_rounded,
          onTap: () => _students('Practice answers', d, (s) {
            final a = d.attempts[s.id]!.where((a) => a.questionId == q.id);
            return a.isEmpty
                ? 'Not answered'
                : (a.first.correct ? 'Correct ✓' : 'Wrong');
          }),
        ),
    ]),
  );

  void _homework(_Data d) => _push(
    context,
    _ListPage('Homework', [
      for (final h in d.homework)
        _row(
          h.title,
          '${h.subject} · done by '
              '${d.countIn(h.completedBy)}/${d.students.length}\n${h.details}',
          icon: Icons.assignment_rounded,
          onTap: () => _students(h.title, d,
                  (s) => h.completedBy.contains(s.id) ? 'Done ✓' : 'Pending'),
        ),
    ]),
  );

  void _reports(_Data d) => _push(
    context,
    _ListPage('Progress Reports', [
      for (final s in d.students)
        for (final r in d.reports[s.id]!)
          _row(
            '${s.name} · ${r.period}',
            'Overall ${learnPct(r.overall)} · Grade ${r.grade}\n${r.remarks}',
            icon: Icons.workspace_premium_rounded,
          ),
    ]),
  );
}