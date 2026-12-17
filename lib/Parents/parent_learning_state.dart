import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../Admin/admin_learning_models.dart';
import '../state/app_state.dart';

export '../Admin/admin_learning_models.dart';

// =====================================================================
// PARENT LEARNING STATE
// ---------------------------------------------------------------------
// Lessons, chapter tests, daily practice, homework and progress reports
// for the logged-in parent's child. Data is created from the Admin web
// panel; this side reads it and writes the child's answers back:
//   students/{sid}/testResults/{testId}
//   students/{sid}/practiceAttempts/{questionId}
//   classes/{cid}/lessons/{id}.viewedBy        (arrayUnion sid)
//   classes/{cid}/homework/{id}.completedBy    (arrayUnion sid)
//   students/{sid}/progressReports/{id}.readByParent
//
// It follows AppState: streams start when a parent session has a child
// and stop when the session ends, so no extra login/logout calls are
// needed.
// =====================================================================
class ParentLearning extends ChangeNotifier {
  ParentLearning._() {
    AppState.instance.addListener(_syncWithSession);
    _syncWithSession();
  }

  static final ParentLearning instance = ParentLearning._();

  /// How many days of practice / attendance history to load.
  static const int historyDays = 60;

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final List<StreamSubscription<dynamic>> _subs = [];

  String studentId = '';
  String classId = '';
  String? lastError;

  List<AdminLesson> lessons = [];
  List<AdminTest> tests = [];
  Map<String, TestResult> results = {}; // testId -> result
  List<PracticeQuestion> practice = [];
  Map<String, PracticeAttempt> attempts = {}; // questionId -> attempt
  List<AdminHomework> homework = [];
  List<ProgressReport> reports = [];
  List<String> _attendanceStatuses = [];

  // =================================================================
  // SESSION
  // =================================================================
  void _syncWithSession() {
    final s = AppState.instance;
    final sid = s.isParent ? s.child.id : '';
    final cid = s.isParent ? s.classId : '';
    if (sid == studentId && cid == classId) return;
    _stop();
    studentId = sid;
    classId = cid;
    if (sid.isNotEmpty && cid.isNotEmpty) _start();
    notifyListeners();
  }

  void _stop() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    lessons = [];
    tests = [];
    results = {};
    practice = [];
    attempts = {};
    homework = [];
    reports = [];
    _attendanceStatuses = [];
    lastError = null;
  }

  void _listen(
    Query<Map<String, dynamic>> q,
    void Function(QuerySnapshot<Map<String, dynamic>> snap) onData,
  ) {
    _subs.add(q.snapshots().listen(
      (snap) {
        onData(snap);
        notifyListeners();
      },
      onError: (Object e) {
        lastError = (e is FirebaseException && e.code == 'permission-denied')
            ? 'Could not load learning data (permission denied).'
            : e.toString();
        notifyListeners();
      },
    ));
  }

  static int _newestFirst(DateTime? a, DateTime? b) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    return b.compareTo(a);
  }

  void _start() {
    final cls = _db.collection('classes').doc(classId);
    final me = _db.collection('students').doc(studentId);
    final from = AppState.dayKey(
      DateTime.now().subtract(const Duration(days: historyDays)),
    );

    _listen(cls.collection('lessons'), (snap) {
      lessons = [for (final d in snap.docs) AdminLesson.fromDoc(d)]
        ..sort((a, b) => _newestFirst(a.createdAt, b.createdAt));
    });

    _listen(cls.collection('chapterTests'), (snap) {
      tests = [
        for (final d in snap.docs) AdminTest.fromDoc(d),
      ].where((t) => t.published).toList()
        ..sort((a, b) => _newestFirst(a.createdAt, b.createdAt));
    });

    _listen(me.collection('testResults'), (snap) {
      results = {
        for (final d in snap.docs)
          TestResult.fromDoc(d).testId: TestResult.fromDoc(d),
      };
    });

    _listen(
      cls.collection('practiceQuestions')
          .where('day', isGreaterThanOrEqualTo: from),
      (snap) {
        practice = [for (final d in snap.docs) PracticeQuestion.fromDoc(d)]
          ..sort((a, b) => b.day.compareTo(a.day));
      },
    );

    _listen(me.collection('practiceAttempts'), (snap) {
      attempts = {
        for (final d in snap.docs)
          PracticeAttempt.fromDoc(d).questionId: PracticeAttempt.fromDoc(d),
      };
    });

    _listen(cls.collection('homework'), (snap) {
      homework = [for (final d in snap.docs) AdminHomework.fromDoc(d)]
        ..sort((a, b) => _newestFirst(a.assignedAt, b.assignedAt));
    });

    _listen(me.collection('progressReports'), (snap) {
      reports = [for (final d in snap.docs) ProgressReport.fromDoc(d)]
        ..sort((a, b) => _newestFirst(a.sentAt, b.sentAt));
    });

    // Attendance of this child only (filtered by date on the client so no
    // composite index is needed).
    _listen(
      _db.collection('attendance').where('studentId', isEqualTo: studentId),
      (snap) {
        _attendanceStatuses = [
          for (final d in snap.docs)
            if (((d.data()['day'] ?? '') as String).compareTo(from) >= 0)
              (d.data()['status'] ?? '') as String,
        ];
      },
    );
  }

  // =================================================================
  // READ HELPERS
  // =================================================================
  String get todayKey => AppState.dayKey(DateTime.now());

  List<PracticeQuestion> get todayPractice =>
      practice.where((q) => q.day == todayKey).toList();

  int get todayPracticeLeft =>
      todayPractice.where((q) => !attempts.containsKey(q.id)).length;

  List<AdminTest> get pendingTests =>
      tests.where((t) => !results.containsKey(t.id)).toList();

  bool homeworkDone(AdminHomework h) => h.completedBy.contains(studentId);

  List<AdminHomework> get pendingHomework =>
      homework.where((h) => !homeworkDone(h)).toList();

  bool lessonViewed(AdminLesson l) => l.viewedBy.contains(studentId);

  int get newLessons => lessons.where((l) => !lessonViewed(l)).length;

  int get unreadReports => reports.where((r) => !r.readByParent).length;

  /// Practice streak: consecutive days (ending today or yesterday) on
  /// which at least one practice question was answered.
  int get practiceStreak {
    final days = attempts.values.map((a) => a.day).toSet();
    var d = DateTime.now();
    if (!days.contains(AppState.dayKey(d))) {
      d = d.subtract(const Duration(days: 1));
    }
    var n = 0;
    while (days.contains(AppState.dayKey(d))) {
      n++;
      d = d.subtract(const Duration(days: 1));
    }
    return n;
  }

  static int? _pct(int part, int whole) =>
      whole == 0 ? null : part * 100 ~/ whole;

  /// Same formula as the Admin panel's student progress.
  LearningSummary get summary {
    final rs = results.values.toList();
    final at = attempts.values.toList();
    final hwDone = homework.where(homeworkDone).length;
    final present =
        _attendanceStatuses.where((s) => s == 'P' || s == 'L').length;
    return LearningSummary(
      testAvg: rs.isEmpty
          ? null
          : rs.fold<int>(0, (a, r) => a + r.percent) ~/ rs.length,
      testsTaken: rs.length,
      homeworkPct: _pct(hwDone, homework.length),
      homeworkDone: hwDone,
      homeworkTotal: homework.length,
      attendancePct: _pct(present, _attendanceStatuses.length),
      practicePct: _pct(at.where((a) => a.correct).length, at.length),
      practiceAttempts: at.length,
      lessonsViewed: lessons.where(lessonViewed).length,
      lessonsTotal: lessons.length,
    );
  }

  /// Average test percentage per subject (for the progress screen).
  Map<String, int> get subjectScores {
    final bySubject = <String, List<int>>{};
    for (final t in tests) {
      final r = results[t.id];
      if (r == null) continue;
      bySubject.putIfAbsent(t.subject, () => []).add(r.percent);
    }
    return {
      for (final e in bySubject.entries)
        e.key: e.value.reduce((a, b) => a + b) ~/ e.value.length,
    };
  }

  // =================================================================
  // ACTIONS
  // =================================================================
  CollectionReference<Map<String, dynamic>> _classSub(String name) =>
      _db.collection('classes').doc(classId).collection(name);

  DocumentReference<Map<String, dynamic>> get _me =>
      _db.collection('students').doc(studentId);

  Future<void> markLessonViewed(AdminLesson l) async {
    if (lessonViewed(l)) return;
    await _classSub('lessons').doc(l.id).update({
      'viewedBy': FieldValue.arrayUnion([studentId]),
    });
  }

  /// Scores the answers and saves the result. Returns the result.
  Future<TestResult> submitTest(AdminTest t, List<int?> answers) async {
    var score = 0;
    for (var i = 0; i < t.questions.length; i++) {
      if (i < answers.length && answers[i] == t.questions[i].answerIndex) {
        score++;
      }
    }
    final now = DateTime.now();
    await _me.collection('testResults').doc(t.id).set({
      'testId': t.id,
      'classId': classId,
      'subject': t.subject,
      'chapter': t.chapter,
      'title': t.title,
      'score': score,
      'total': t.questions.length,
      'answers': [for (final a in answers) a ?? -1],
      'submittedAt': FieldValue.serverTimestamp(),
      'submittedBy': AppState.instance.uid,
    });
    return TestResult(
      studentId: studentId,
      testId: t.id,
      classId: classId,
      score: score,
      total: t.questions.length,
      submittedAt: now,
    );
  }

  /// The child's chosen options for a submitted test (-1 = skipped).
  Future<List<int>> loadTestAnswers(String testId) async {
    final d = await _me.collection('testResults').doc(testId).get();
    final raw = d.data()?['answers'];
    return raw is List ? [for (final a in raw) a is num ? a.toInt() : -1] : [];
  }

  Future<bool> answerPractice(PracticeQuestion q, int chosen) async {
    final correct = chosen == q.mcq.answerIndex;
    await _me.collection('practiceAttempts').doc(q.id).set({
      'questionId': q.id,
      'classId': classId,
      'day': q.day,
      'subject': q.subject,
      'chosen': chosen,
      'correct': correct,
      'answeredAt': FieldValue.serverTimestamp(),
    });
    return correct;
  }

  Future<void> setHomeworkDone(AdminHomework h, bool done) =>
      _classSub('homework').doc(h.id).update({
        'completedBy': done
            ? FieldValue.arrayUnion([studentId])
            : FieldValue.arrayRemove([studentId]),
      });

  Future<void> markReportRead(ProgressReport r) async {
    if (r.readByParent) return;
    await _me
        .collection('progressReports')
        .doc(r.id)
        .update({'readByParent': true, 'readAt': FieldValue.serverTimestamp()});
  }
}
