import 'package:cloud_firestore/cloud_firestore.dart';

// =====================================================================
// LEARNING MODELS: lessons, chapter tests, daily practice, homework,
// progress reports.
//
// Firestore layout:
//   classes/{classId}/lessons/{id}
//   classes/{classId}/chapterTests/{id}
//   classes/{classId}/practiceQuestions/{id}
//   classes/{classId}/homework/{id}
//   students/{studentId}/testResults/{testId}
//   students/{studentId}/practiceAttempts/{questionId}
//   students/{studentId}/progressReports/{id}
// =====================================================================

String _s(dynamic v) => v == null ? '' : v.toString();

int _i(dynamic v) => v is num ? v.toInt() : 0;

DateTime? _date(dynamic v) {
  if (v is Timestamp) return v.toDate();
  if (v is DateTime) return v;
  return null;
}

List<String> _strList(dynamic v) =>
    v is List ? [for (final e in v) e.toString()] : <String>[];

/// The class id is the parent document of a class subcollection.
String _classIdOf(DocumentSnapshot<Map<String, dynamic>> d) =>
    d.reference.parent.parent?.id ?? _s(d.data()?['classId']);

/// The student id is the parent document of a student subcollection.
String _studentIdOf(DocumentSnapshot<Map<String, dynamic>> d) =>
    d.reference.parent.parent?.id ?? _s(d.data()?['studentId']);

const List<String> kSubjects = [
  'English',
  'Maths',
  'EVS',
  'Hindi',
  'Marathi',
  'Rhymes',
  'Art & Craft',
  'General',
];

// ---------------------------------------------------------------------
// LESSONS (video / animation)
// ---------------------------------------------------------------------
class AdminLesson {
  const AdminLesson({
    required this.id,
    required this.classId,
    required this.subject,
    required this.chapter,
    required this.title,
    required this.type,
    required this.url,
    required this.description,
    required this.durationMin,
    required this.viewedBy,
    this.createdAt,
  });

  final String id;
  final String classId;
  final String subject;
  final String chapter;
  final String title;
  final String type; // 'Video' | 'Animation'
  final String url;
  final String description;
  final int durationMin;
  final List<String> viewedBy; // student ids
  final DateTime? createdAt;

  factory AdminLesson.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final x = d.data();
    return AdminLesson(
      id: d.id,
      classId: _classIdOf(d),
      subject: _s(x['subject']),
      chapter: _s(x['chapter']),
      title: _s(x['title']),
      type: x['type'] == null ? 'Video' : _s(x['type']),
      url: _s(x['url']),
      description: _s(x['description']),
      durationMin: _i(x['durationMin']),
      viewedBy: _strList(x['viewedBy']),
      createdAt: _date(x['createdAt']),
    );
  }
}

// ---------------------------------------------------------------------
// MULTIPLE-CHOICE QUESTION (used by tests and daily practice)
// ---------------------------------------------------------------------
class McqQuestion {
  const McqQuestion({
    required this.question,
    required this.options,
    required this.answerIndex,
  });

  final String question;
  final List<String> options;
  final int answerIndex;

  factory McqQuestion.fromMap(Map<String, dynamic> m) => McqQuestion(
    question: _s(m['question']),
    options: _strList(m['options']),
    answerIndex: _i(m['answerIndex']),
  );

  Map<String, dynamic> toMap() => {
    'question': question,
    'options': options,
    'answerIndex': answerIndex,
  };

  String get answerText =>
      answerIndex >= 0 && answerIndex < options.length ? options[answerIndex] : '';
}

// ---------------------------------------------------------------------
// CHAPTER TESTS
// ---------------------------------------------------------------------
class AdminTest {
  const AdminTest({
    required this.id,
    required this.classId,
    required this.subject,
    required this.chapter,
    required this.title,
    required this.questions,
    required this.published,
    this.dueDate,
    this.createdAt,
  });

  final String id;
  final String classId;
  final String subject;
  final String chapter;
  final String title;
  final List<McqQuestion> questions;
  final bool published;
  final DateTime? dueDate;
  final DateTime? createdAt;

  factory AdminTest.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final x = d.data();
    final raw = x['questions'] is List ? x['questions'] as List : const [];
    return AdminTest(
      id: d.id,
      classId: _classIdOf(d),
      subject: _s(x['subject']),
      chapter: _s(x['chapter']),
      title: _s(x['title']),
      questions: [
        for (final q in raw)
          if (q is Map) McqQuestion.fromMap(Map<String, dynamic>.from(q)),
      ],
      published: x['published'] != false,
      dueDate: _date(x['dueDate']),
      createdAt: _date(x['createdAt']),
    );
  }
}

class TestResult {
  const TestResult({
    required this.studentId,
    required this.testId,
    required this.classId,
    required this.score,
    required this.total,
    this.submittedAt,
  });

  final String studentId;
  final String testId;
  final String classId;
  final int score;
  final int total;
  final DateTime? submittedAt;

  int get percent => total == 0 ? 0 : score * 100 ~/ total;

  factory TestResult.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final x = d.data();
    return TestResult(
      studentId: _studentIdOf(d),
      testId: x['testId'] == null ? d.id : _s(x['testId']),
      classId: _s(x['classId']),
      score: _i(x['score']),
      total: _i(x['total']),
      submittedAt: _date(x['submittedAt']),
    );
  }
}

// ---------------------------------------------------------------------
// DAILY PRACTICE
// ---------------------------------------------------------------------
class PracticeQuestion {
  const PracticeQuestion({
    required this.id,
    required this.classId,
    required this.day,
    required this.subject,
    required this.mcq,
  });

  final String id;
  final String classId;
  final String day; // '2026-12-16'
  final String subject;
  final McqQuestion mcq;

  factory PracticeQuestion.fromDoc(
      QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final x = d.data();
    return PracticeQuestion(
      id: d.id,
      classId: _classIdOf(d),
      day: _s(x['day']),
      subject: _s(x['subject']),
      mcq: McqQuestion.fromMap(x),
    );
  }
}

class PracticeAttempt {
  const PracticeAttempt({
    required this.studentId,
    required this.questionId,
    required this.day,
    required this.correct,
    this.chosen = -1,
  });

  final String studentId;
  final String questionId;
  final String day;
  final bool correct;
  final int chosen; // option index the child picked (-1 if unknown)

  factory PracticeAttempt.fromDoc(
      QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final x = d.data();
    return PracticeAttempt(
      studentId: _studentIdOf(d),
      questionId: x['questionId'] == null ? d.id : _s(x['questionId']),
      day: _s(x['day']),
      correct: x['correct'] == true,
      chosen: x['chosen'] is num ? (x['chosen'] as num).toInt() : -1,
    );
  }
}

// ---------------------------------------------------------------------
// HOMEWORK
// ---------------------------------------------------------------------
class AdminHomework {
  const AdminHomework({
    required this.id,
    required this.classId,
    required this.subject,
    required this.title,
    required this.details,
    required this.completedBy,
    this.chapter = '',
    this.dueDate,
    this.assignedAt,
  });

  final String id;
  final String classId;
  final String subject;
  final String title;
  final String details;
  // NEW: optional chapter (number or name, same as in Syllabus) - Parent
  // Syllabus screen मध्ये हा homework त्या chapter खाली दिसतो.
  final String chapter;
  final List<String> completedBy; // student ids
  final DateTime? dueDate;
  final DateTime? assignedAt;

  factory AdminHomework.fromDoc(
      QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final x = d.data();
    return AdminHomework(
      id: d.id,
      classId: _classIdOf(d),
      subject: _s(x['subject']),
      title: _s(x['title']),
      details: _s(x['details']),
      chapter: _s(x['chapter']),
      completedBy: _strList(x['completedBy']),
      dueDate: _date(x['dueDate']),
      assignedAt: _date(x['assignedAt']),
    );
  }
}

// ---------------------------------------------------------------------
// PROGRESS REPORTS (sent to parents)
// ---------------------------------------------------------------------
class ProgressReport {
  const ProgressReport({
    required this.id,
    required this.studentId,
    required this.classId,
    required this.period,
    required this.testAvg,
    required this.homeworkPct,
    required this.attendancePct,
    required this.practicePct,
    required this.lessonsViewed,
    required this.overall,
    required this.grade,
    required this.remarks,
    required this.readByParent,
    this.sentAt,
  });

  final String id;
  final String studentId;
  final String classId;
  final String period;
  final int? testAvg;
  final int? homeworkPct;
  final int? attendancePct;
  final int? practicePct;
  final int lessonsViewed;
  final int? overall;
  final String grade;
  final String remarks;
  final bool readByParent;
  final DateTime? sentAt;

  static int? _opt(dynamic v) => v is num ? v.toInt() : null;

  factory ProgressReport.fromDoc(
      QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final x = d.data();
    return ProgressReport(
      id: d.id,
      studentId: _studentIdOf(d),
      classId: _s(x['classId']),
      period: _s(x['period']),
      testAvg: _opt(x['testAvg']),
      homeworkPct: _opt(x['homeworkPct']),
      attendancePct: _opt(x['attendancePct']),
      practicePct: _opt(x['practicePct']),
      lessonsViewed: _i(x['lessonsViewed']),
      overall: _opt(x['overall']),
      grade: _s(x['grade']),
      remarks: _s(x['remarks']),
      readByParent: x['readByParent'] == true,
      sentAt: _date(x['sentAt']),
    );
  }
}

/// Computed learning summary of one student (or a whole class).
class LearningSummary {
  const LearningSummary({
    required this.testAvg,
    required this.testsTaken,
    required this.homeworkPct,
    required this.homeworkDone,
    required this.homeworkTotal,
    required this.attendancePct,
    required this.practicePct,
    required this.practiceAttempts,
    required this.lessonsViewed,
    required this.lessonsTotal,
  });

  final int? testAvg;
  final int testsTaken;
  final int? homeworkPct;
  final int homeworkDone;
  final int homeworkTotal;
  final int? attendancePct;
  final int? practicePct;
  final int practiceAttempts;
  final int lessonsViewed;
  final int lessonsTotal;

  /// Weighted overall score out of 100 (only uses parts that have data).
  int? get overall {
    final parts = <(int, int)>[
      if (testAvg != null) (testAvg!, 40),
      if (homeworkPct != null) (homeworkPct!, 25),
      if (practicePct != null) (practicePct!, 20),
      if (attendancePct != null) (attendancePct!, 15),
    ];
    if (parts.isEmpty) return null;
    final w = parts.fold<int>(0, (a, p) => a + p.$2);
    final sum = parts.fold<int>(0, (a, p) => a + p.$1 * p.$2);
    return sum ~/ w;
  }

  String get grade => gradeFor(overall);

  static String gradeFor(int? pct) {
    if (pct == null) return '—';
    if (pct >= 90) return 'A+';
    if (pct >= 75) return 'A';
    if (pct >= 60) return 'B';
    if (pct >= 45) return 'C';
    return 'Needs support';
  }
}