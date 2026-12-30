import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

import '../state/app_state.dart';
import '../widgets/page_app_bar.dart';
import 'attendance_history_screen.dart';

// Attendance status codes
const String _kPresent = 'P';
const String _kAbsent = 'A';
const String _kLate = 'L';

class _Student {
  _Student(this.id, this.name);

  final String id; // Firestore student id
  final String name;
  bool touched = false; // Teacher ने या session मध्ये स्वतः mark केलं का
  String? status;
  String? reason; // absence reason
  int? aiConfidence;
  bool aiUnsure = false;
  bool notSeen = false;
}

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key, this.onBack});

  final VoidCallback? onBack;

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  static const Color green = Color(0xFF269B73);
  static const Color red = Color(0xFFE36B61);
  static const Color orange = Color(0xFFD99437);
  static const Color dark = Color(0xFF183B45);
  static const Color primary = Color(0xFF168C80);
  static const Color muted = Color(0xFF84918D);

  static const List<String> _reasons = [
    'Sick / Fever',
    'Family function',
    'Travelling',
    'Informed by parent',
    'Not informed',
  ];

  final TextEditingController searchController = TextEditingController();

  // Firestore मधील खरी students list (AppState.students) इथे mark सह ठेवली जाते.
  final List<_Student> students = [];

  int selectedFilter = 0;
  bool aiScanned = false;
  bool isScanning = false;
  bool isSaving = false;
  String searchQuery = '';

  // ---------------------------------------------------------------
  // COUNTS
  // ---------------------------------------------------------------
  int get lateCount => students.where((s) => s.status == _kLate).length;

  /// Present includes late students (they are in class).
  int get present =>
      students.where((s) => s.status == _kPresent || s.status == _kLate).length;

  int get absent => students.where((s) => s.status == _kAbsent).length;

  int get notMarked => students.where((s) => s.status == null).length;

  int get total => students.length;

  @override
  void initState() {
    super.initState();
    _rebuildStudents();
    AppState.instance.addListener(_sync);
  }

  @override
  void dispose() {
    AppState.instance.removeListener(_sync);
    searchController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------
  // REAL STUDENTS (Firestore)
  // ---------------------------------------------------------------
  /// AppState.students मधून list बनवतो. Teacher ने आधी केलेले marks तसेच राहतात;
  /// आज आधीच save केलेला attendance असेल तर तो दिसतो.
  void _rebuildStudents() {
    final app = AppState.instance;
    final old = {for (final x in students) x.id: x};
    final next = <_Student>[];

    for (final c in app.students) {
      final st = old[c.id] ?? _Student(c.id, c.name);
      // Teacher ने आत्ता बदललं नसेल तर save झालेली नोंद (leave सुद्धा) घेतो.
      if (!st.touched) {
        final saved = app.attendanceStatuses[c.id];
        if (saved != null && saved.isNotEmpty) {
          st.status = saved;
          st.reason = app.attendanceReasons[c.id];
          st.aiUnsure = false;
          st.notSeen = false;
        }
      }
      next.add(st);
    }

    students
      ..clear()
      ..addAll(next);
  }

  void _sync() {
    if (!mounted) return;
    setState(_rebuildStudents);
  }

  // ---------------------------------------------------------------
  // ACTIONS
  // ---------------------------------------------------------------
  void markStudent(_Student student, String status) {
    HapticFeedback.selectionClick();
    setState(() {
      student.touched = true;
      // Tap the same button again to un-mark.
      if (student.status == status) {
        student.status = null;
      } else {
        student.status = status;
      }
      if (student.status != _kAbsent) student.reason = null;
      student.aiConfidence = null;
      student.aiUnsure = false;
      student.notSeen = false;
    });
  }

  Future<void> _pickReason(_Student student) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  height: 4,
                  width: 40,
                  decoration: BoxDecoration(
                    color: const Color(0xFFDDE5E2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Absence reason',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: dark,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                student.name,
                style: const TextStyle(fontSize: 11, color: muted),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _reasons.map((r) {
                  final selected = student.reason == r;
                  return ChoiceChip(
                    label: Text(r),
                    selected: selected,
                    showCheckmark: false,
                    selectedColor: red,
                    backgroundColor: const Color(0xFFFFF1EF),
                    side: BorderSide.none,
                    labelStyle: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : red,
                    ),
                    onSelected: (_) => Navigator.pop(ctx, r),
                  );
                }).toList(),
              ),
              if (student.reason != null) ...[
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, ''),
                  child: const Text('Remove reason'),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    if (picked == null) return;
    setState(() {
      student.touched = true;
      student.reason = picked.isEmpty ? null : picked;
    });
  }

  // ---------------------------------------------------------------
  // AI ATTENDANCE SCAN
  // बटण -> camera -> वर्गातले चेहरे विद्यार्थ्यांच्या profile photo शी जुळवतो.
  // सगळं phone वरच होतं.
  // ---------------------------------------------------------------
  static const String _modelAsset = 'assets/models/mobilefacenet.tflite';

  // Model ला लागणारी pixel range: (mean, scale), value = (p - mean) / scale.
  // (0, 255) = 0..1 आणि (127.5, 128) = -1..1. पहिलीने चेहरे वेगळे ओळखता
  // आले नाहीत तर दुसरी वापरून बघतो.
  static const List<(double, double)> _pixelRanges = [(0, 255), (127.5, 128)];
  (double, double) _range = _pixelRanges.first;

  // दोन वेगळ्या मुलांचा score यापेक्षा जास्त = AI ला फरक कळत नाही.
  static const double _tooSimilar = 0.9;

  static const double _sureScore = 0.62; // यापेक्षा जास्त = Present
  static const double _unsureScore = 0.48; // मधला = Teacher ने तपासावं

  /// studentId + range -> (profile photo, त्याचा signature). Photo बदलला तर पुन्हा काढतो.
  final Map<String, (String, List<double>)> _profiles = {};

  Future<void> scanWithCamera() async {
    if (isScanning || isSaving) return;
    if (students.isEmpty) {
      _snack('No students yet. Please contact the Admin.');
      return;
    }

    setState(() => isScanning = true);
    FaceDetector? detector;
    Interpreter? model;
    XFile? shot;
    try {
      final photos = await _profilePhotos();
      if (photos.isEmpty) {
        _snack('No profile pictures yet. Ask the Admin to add them.');
        return;
      }

      shot = await ImagePicker().pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.rear,
        maxWidth: 2400,
        imageQuality: 92,
      );
      if (shot == null || !mounted) return;

      detector = FaceDetector(
        options: FaceDetectorOptions(
          performanceMode: FaceDetectorMode.accurate,
          minFaceSize: 0.05,
        ),
      );
      model = await Interpreter.fromAsset(_modelAsset);

      // Profile photos चे signatures. योग्य pixel range निवडतो.
      var known = <String, List<double>>{};
      var closest = (score: double.infinity, a: '', b: '');
      var bestRange = _pixelRanges.first;
      for (final range in _pixelRanges) {
        _range = range;
        final signs = await _profileSigns(photos, detector, model);
        final pair = _closestPair(signs);
        debugPrint('AI scan range $range: closest score ${pair.score}');
        if (pair.score < closest.score) {
          known = signs;
          closest = pair;
          bestRange = range;
        }
        if (pair.score <= _tooSimilar) break;
      }
      _range = bestRange; // वर्गाच्या फोटोसाठी तीच range.

      if (known.isEmpty) {
        _snack('No clear face in the profile pictures. Ask the Admin to '
            'upload front-face photos.');
        return;
      }

      // एकमेकांसारख्या दिसणाऱ्या मुलांना आपोआप mark करायचं नाही.
      final alike = <String>{};
      final ids = known.keys.toList();
      for (var i = 0; i < ids.length; i++) {
        for (var j = i + 1; j < ids.length; j++) {
          if (_similarity(known[ids[i]]!, known[ids[j]]!) > _tooSimilar) {
            alike.addAll([ids[i], ids[j]]);
          }
        }
      }
      if (alike.length == known.length && alike.isNotEmpty) {
        String nameOf(String id) =>
            students.where((s) => s.id == id).map((s) => s.name).join();
        _snack('AI cannot tell the profile pictures apart '
            '(${nameOf(closest.a)} and ${nameOf(closest.b)}: '
            '${closest.score.toStringAsFixed(2)}). Nothing was marked. '
            'Please mark attendance by hand.');
        return;
      }

      final seen = await _facesIn(await shot.readAsBytes(), detector, model);
      if (!mounted) return;
      if (seen.isEmpty) {
        _snack('No face found. Take a clearer, closer photo.');
        return;
      }

      // सर्व चेहरा-विद्यार्थी जोड्या, जास्त score आधी. एक चेहरा = एक मूल.
      final pairs = <(double, int, _Student)>[];
      var top = 0.0; // सर्वात जास्त जुळलेला score (तपासणीसाठी).
      for (var f = 0; f < seen.length; f++) {
        for (final s in students) {
          final sign = known[s.id];
          if (sign == null) continue;
          final score = _similarity(seen[f], sign);
          if (score > top) top = score;
          debugPrint('AI scan: face $f, ${s.name}: $score');
          if (score >= _unsureScore) pairs.add((score, f, s));
        }
      }
      pairs.sort((a, b) => b.$1.compareTo(a.$1));

      final usedFaces = <int>{};
      final matched = <String, double>{};
      for (final (score, f, s) in pairs) {
        if (usedFaces.contains(f) || matched.containsKey(s.id)) continue;
        usedFaces.add(f);
        matched[s.id] = score;
      }

      var marked = 0;
      setState(() {
        aiScanned = true;
        for (final s in students) {
          // Teacher ने किंवा आधीच्या scan ने mark केलेलं बदलत नाही.
          if (s.status != null) continue;
          final score = matched[s.id];
          s.aiUnsure = false;
          s.notSeen = false;
          if (score == null) {
            s.notSeen = matched.isNotEmpty;
          } else if (alike.contains(s.id)) {
            s.aiUnsure = true; // Teacher ने स्वतः तपासावं.
          } else if (score >= _sureScore) {
            s.status = _kPresent;
            s.touched = true;
            s.aiConfidence = (score * 100).round().clamp(0, 100).toInt();
            marked++;
          } else {
            s.aiUnsure = true;
          }
        }
      });
      final noPhoto = students.length - known.length;
      _snack(matched.isEmpty
          ? 'No student matched (faces found: ${seen.length}, best score: '
          '${top.toStringAsFixed(2)}). Please mark attendance by hand.'
          : '$marked marked present.'
          '${noPhoto > 0 ? ' $noPhoto without a usable profile picture.' : ''}'
          '${alike.isNotEmpty ? ' ${alike.length} look alike, check them.' : ''}'
          ' Please verify before saving.');
    } catch (e) {
      if (mounted) _snack('Scan failed: $e');
    } finally {
      await detector?.close();
      model?.close();
      if (shot != null) {
        try {
          await File(shot.path).delete();
        } catch (_) {}
      }
      if (mounted) setState(() => isScanning = false);
    }
  }

  /// प्रत्येक profile photo मध्ये एकच चेहरा असेल तर त्याचा signature.
  Future<Map<String, List<double>>> _profileSigns(
      Map<String, String> photos,
      FaceDetector detector,
      Interpreter model,
      ) async {
    final signs = <String, List<double>>{};
    for (final entry in photos.entries) {
      final key = '${entry.key}|${_range.$2}';
      final cached = _profiles[key];
      if (cached != null && cached.$1 == entry.value) {
        signs[entry.key] = cached.$2;
        continue;
      }
      final faces = await _facesIn(base64Decode(entry.value), detector, model);
      if (faces.length == 1) {
        signs[entry.key] = faces.first;
        _profiles[key] = (entry.value, faces.first);
      }
    }
    return signs;
  }

  /// सर्वात जास्त एकसारखे दिसणारे दोन students.
  ({double score, String a, String b}) _closestPair(
      Map<String, List<double>> signs,
      ) {
    var best = (score: 0.0, a: '', b: '');
    final ids = signs.keys.toList();
    for (var i = 0; i < ids.length; i++) {
      for (var j = i + 1; j < ids.length; j++) {
        final score = _similarity(signs[ids[i]]!, signs[ids[j]]!);
        if (score > best.score) best = (score: score, a: ids[i], b: ids[j]);
      }
    }
    // एकही चेहरा नसेल तर ही range निवडली जाऊ नये.
    if (signs.isEmpty) best = (score: 2.0, a: '', b: '');
    return best;
  }

  /// Admin ने student record मध्ये ठेवलेले profile photos (base64).
  Future<Map<String, String>> _profilePhotos() async {
    final snap = await FirebaseFirestore.instance
        .collection('students')
        .where('classId', isEqualTo: AppState.instance.classId)
        .get();
    return {
      for (final d in snap.docs)
        if ((d.data()['profilePhoto'] ?? '').toString().isNotEmpty)
          d.id: d.data()['profilePhoto'].toString(),
    };
  }

  /// फोटोतल्या प्रत्येक चेहऱ्याचा signature.
  Future<List<List<double>>> _facesIn(
      Uint8List bytes,
      FaceDetector detector,
      Interpreter model,
      ) async {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return [];
    final photo = img.bakeOrientation(decoded);

    final dir = await getTemporaryDirectory();
    final temp = File('${dir.path}/attendance_scan.jpg');
    await temp.writeAsBytes(img.encodeJpg(photo));
    try {
      final found =
      await detector.processImage(InputImage.fromFilePath(temp.path));
      final result = <List<double>>[];
      for (final face in found) {
        final box = face.boundingBox;
        final x = box.left.round().clamp(0, photo.width - 1).toInt();
        final y = box.top.round().clamp(0, photo.height - 1).toInt();
        final w = box.width.round().clamp(1, photo.width - x).toInt();
        final h = box.height.round().clamp(1, photo.height - y).toInt();
        final crop = img.copyCrop(photo, x: x, y: y, width: w, height: h);
        result.add(_signature(model, crop));
      }
      return result;
    } finally {
      try {
        await temp.delete();
      } catch (_) {}
    }
  }

  List<double> _signature(Interpreter model, img.Image face) {
    final inputs = <Object>[];
    // काही models ना दोन inputs असतात; दोन्हीला तोच चेहरा देतो.
    for (final tensor in model.getInputTensors()) {
      final shape = tensor.shape;
      final channelsFirst = shape[1] == 3; // [1,3,112,112] की [1,112,112,3]
      final height = channelsFirst ? shape[2] : shape[1];
      final width = channelsFirst ? shape[3] : shape[2];
      final small = img.copyResize(face, width: width, height: height);

      double value(int x, int y, int c) {
        final p = small.getPixel(x, y);
        final raw = c == 0 ? p.r : (c == 1 ? p.g : p.b);
        return (raw - _range.$1) / _range.$2;
      }

      final Object one = channelsFirst
          ? List.generate(
        3,
            (c) => List.generate(height,
                (y) => List.generate(width, (x) => value(x, y, c))),
      )
          : List.generate(
        height,
            (y) => List.generate(width,
                (x) => List.generate(3, (c) => value(x, y, c))),
      );
      inputs.add([one]);
    }

    final outputs = <int, Object>{};
    final tensors = model.getOutputTensors();
    for (var i = 0; i < tensors.length; i++) {
      final shape = tensors[i].shape;
      if (shape.length != 2 || shape[1] < 64) {
        throw 'This model does not give a face signature (output $shape).';
      }
      outputs[i] = List.generate(
          shape[0], (_) => List<double>.filled(shape[1], 0));
    }
    model.runForMultipleInputs(inputs, outputs);

    final v = (outputs[0] as List<List<double>>).first;
    final length = math.sqrt(v.fold<double>(0, (sum, n) => sum + n * n));
    return [for (final n in v) length == 0 ? 0.0 : n / length];
  }

  double _similarity(List<double> a, List<double> b) {
    if (a.length != b.length) return 0;
    var sum = 0.0;
    for (var i = 0; i < a.length; i++) {
      sum += a[i] * b[i];
    }
    return sum;
  }

  // ---------------------------------------------------------------
  // SAVE
  // ---------------------------------------------------------------
  Future<void> saveAttendance() async {
    if (isSaving) return;

    if (students.isEmpty) {
      _snack('No students yet. Please contact the Admin.');
      return;
    }

    if (notMarked > 0) {
      final result = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text(
            'Incomplete Attendance',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          content: Text(
            '$notMarked students are still not marked. '
                'Would you like to mark them Absent and continue?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Review'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Mark Absent'),
            ),
          ],
        ),
      );

      if (result != true || !mounted) return;

      setState(() {
        for (final student in students) {
          if (student.status == null) {
            student.touched = true;
            student.status = _kAbsent;
            student.aiUnsure = false;
            student.notSeen = false;
          }
        }
      });
    }

    setState(() => isSaving = true);

    // प्रत्येक मुलाची खरी स्थिती (P / A / L) आणि absence reason Firestore मध्ये
    // save होते; Parent app ला फक्त त्याच्या मुलाची स्थिती दिसते.
    final statuses = <String, String?>{
      for (final s in students) s.id: s.status,
    };
    final reasons = <String, String>{
      for (final s in students)
        if (s.reason != null) s.id: s.reason!,
    };

    try {
      await AppState.instance.saveAttendance(
        present: present,
        absent: absent,
        statuses: statuses,
        reasons: reasons,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => isSaving = false);
      _snack('Could not save attendance: $e');
      return;
    }

    if (!mounted) return;
    setState(() {
      isSaving = false;
      // Save झाल्यावर आलेली leave approval पण screen वर दिसावी.
      for (final s in students) {
        s.touched = false;
      }
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Attendance saved: $present Present'
              '${lateCount > 0 ? ' ($lateCount Late)' : ''}, $absent Absent.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ---------------------------------------------------------------
  // FILTERING
  // ---------------------------------------------------------------
  List<_Student> get visibleStudents {
    return students.where((student) {
      final matchesSearch =
      student.name.toLowerCase().contains(searchQuery.toLowerCase());

      bool matchesFilter;

      switch (selectedFilter) {
        case 1:
          matchesFilter =
              student.status == _kPresent || student.status == _kLate;
          break;
        case 2:
          matchesFilter = student.status == _kAbsent;
          break;
        case 3:
          matchesFilter = student.status == _kLate;
          break;
        case 4:
          matchesFilter = student.status == null;
          break;
        default:
          matchesFilter = true;
      }

      return matchesSearch && matchesFilter;
    }).toList();
  }

  String initials(String name) {
    return name.split(' ').where((w) => w.isNotEmpty).map((w) => w[0]).take(2).join();
  }

  // ---------------------------------------------------------------
  // BUILD
  // ---------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final list = visibleStudents;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F8F7),
      appBar: buildPageAppBar(
        title: 'Attendance',
        subtitle:
        '${AppState.instance.className} · ${AppState.dateLabel(DateTime.now())}',
        onBack: widget.onBack,
        actions: [
          IconButton(
            tooltip: 'Previous attendance',
            icon: const Icon(Icons.history_rounded),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const AttendanceHistoryScreen(),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              children: [
                // AI SCAN
                _buildScanCard(),

                const SizedBox(height: 6),

                // SEARCH
                _buildSearch(),

                const SizedBox(height: 11),

                // FILTER CHIPS
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _filterChip('All', 0, total),
                      _filterChip('Present', 1, present),
                      _filterChip('Absent', 2, absent),
                      _filterChip('Late', 3, lateCount),
                      _filterChip('Pending', 4, notMarked),
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // STUDENT LIST
                Container(
                  decoration: _cardDecoration(),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 15,
                          vertical: 11,
                        ),
                        color: const Color(0xFFF8FAF9),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'STUDENTS',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: muted,
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ),
                            const _LegendDot('P', green),
                            const SizedBox(width: 9),
                            const _LegendDot('A', red),
                            const SizedBox(width: 9),
                            const _LegendDot('L', orange),
                          ],
                        ),
                      ),
                      if (list.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(28),
                          child: Column(
                            children: [
                              Icon(
                                total == 0
                                    ? Icons.groups_rounded
                                    : Icons.search_off_rounded,
                                color: const Color(0xFFADB8B4),
                                size: 35,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                total == 0
                                    ? 'No students yet'
                                    : 'No students found',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: dark,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                total == 0
                                    ? 'Students are added by the school Admin.'
                                    : 'Try another name or filter.',
                                textAlign: TextAlign.center,
                                style:
                                const TextStyle(fontSize: 11, color: muted),
                              ),
                            ],
                          ),
                        )
                      else
                        ...List.generate(list.length, (index) {
                          return Column(
                            children: [
                              _studentRow(list[index]),
                              if (index != list.length - 1)
                                const Divider(
                                  height: 1,
                                  indent: 15,
                                  endIndent: 15,
                                  color: Color(0xFFEDF1EF),
                                ),
                            ],
                          );
                        }),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // SAVE SECTION (appears after the last student)
                _buildSaveSection(),
              ],
            ),
          ),

        ],
      ),
    );
  }

  // ---------------------------------------------------------------
  // WIDGETS
  // ---------------------------------------------------------------

  // Save summary + button, shown at the end of the scrolling list
  Widget _buildSaveSection() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _cardDecoration(),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                height: 38,
                width: 38,
                decoration: BoxDecoration(
                  color: notMarked == 0
                      ? const Color(0xFFE5F5ED)
                      : const Color(0xFFFFF4E4),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  notMarked == 0
                      ? Icons.task_alt_rounded
                      : Icons.pending_actions_rounded,
                  color: notMarked == 0 ? green : orange,
                  size: 21,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$present / $total present',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: dark,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      notMarked == 0 ? 'All marked' : '$notMarked pending',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: notMarked == 0 ? green : orange,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                AppState.dateLabel(DateTime.now()),
                style: const TextStyle(
                  fontSize: 10,
                  color: muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              onPressed: isSaving ? null : saveAttendance,
              icon: isSaving
                  ? const SizedBox(
                height: 16,
                width: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
                  : const Icon(Icons.check_circle_rounded, size: 18),
              label: Text(
                isSaving ? 'Saving...' : 'Save Attendance',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
                disabledBackgroundColor: muted,
                disabledForegroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // AI scan button
  Widget _buildScanCard() {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton.icon(
            onPressed: isScanning ? null : scanWithCamera,
            icon: isScanning
                ? const SizedBox(
              height: 16,
              width: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
                : const Icon(Icons.center_focus_strong_rounded, size: 19),
            label: Text(
              isScanning
                  ? 'Please wait...'
                  : (aiScanned ? 'Scan Again' : 'AI Attendance Scan'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSearch() {
    return TextField(
      controller: searchController,
      onChanged: (value) => setState(() => searchQuery = value),
      decoration: InputDecoration(
        hintText: 'Search student by name...',
        hintStyle: const TextStyle(color: Color(0xFFA1ADA8), fontSize: 12),
        prefixIcon: const Icon(Icons.search_rounded, color: primary),
        suffixIcon: searchQuery.isNotEmpty
            ? IconButton(
          onPressed: () {
            searchController.clear();
            setState(() => searchQuery = '');
          },
          icon: const Icon(Icons.close_rounded),
        )
            : null,
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFE5ECE9)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFE5ECE9)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: primary, width: 1.4),
        ),
      ),
    );
  }

  Widget _filterChip(String label, int index, int count) {
    final selected = selectedFilter == index;

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => setState(() => selectedFilter = index),
        backgroundColor: Colors.white,
        selectedColor: primary,
        visualDensity: VisualDensity.compact,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? primary : const Color(0xFFE5ECE9),
          ),
        ),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                color: selected ? Colors.white : dark,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              '$count',
              style: TextStyle(
                color: selected ? Colors.white70 : muted,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _studentRow(_Student student) {
    final isPresent = student.status == _kPresent;
    final isAbsent = student.status == _kAbsent;
    final isLate = student.status == _kLate;

    String subtitle = 'Not marked';
    Color subtitleColor = const Color(0xFF98A49F);
    Color ring = const Color(0xFFE4F3EF);
    Color avatarText = primary;

    if (isPresent) {
      subtitle = student.aiConfidence != null
          ? 'Present · AI ${student.aiConfidence}%'
          : 'Present';
      subtitleColor = green;
      ring = green;
    } else if (isLate) {
      subtitle = 'Late arrival';
      subtitleColor = orange;
      ring = orange;
    } else if (isAbsent) {
      subtitle = student.reason != null
          ? 'Absent · ${student.reason}'
          : 'Absent · Add reason';
      subtitleColor = red;
      ring = red;
    } else if (student.aiUnsure) {
      subtitle = 'AI unsure — please verify';
      subtitleColor = orange;
    } else if (student.notSeen) {
      subtitle = 'Not detected in scan';
      subtitleColor = orange;
    }

    if (student.status == null) avatarText = primary;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      color: isAbsent
          ? const Color(0xFFFFFAF9)
          : isLate
          ? const Color(0xFFFFFCF6)
          : Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: student.status == null
                    ? Colors.transparent
                    : ring.withValues(alpha: 0.7),
                width: 2,
              ),
            ),
            child: CircleAvatar(
              radius: 19,
              backgroundColor: student.status == null
                  ? const Color(0xFFE4F3EF)
                  : ring.withValues(alpha: 0.13),
              child: Text(
                initials(student.name),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: student.status == null ? avatarText : ring,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  student.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: dark,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: isAbsent ? () => _pickReason(student) : null,
                  child: Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9.5,
                      color: subtitleColor,
                      fontWeight: FontWeight.w700,
                      decoration: isAbsent && student.reason == null
                          ? TextDecoration.underline
                          : null,
                      decorationColor: subtitleColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          _statusButton('P', isPresent, green,
                  () => markStudent(student, _kPresent)),
          const SizedBox(width: 6),
          _statusButton(
              'A', isAbsent, red, () => markStudent(student, _kAbsent)),
          const SizedBox(width: 6),
          _statusButton(
              'L', isLate, orange, () => markStudent(student, _kLate)),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------
  // MESSAGES
  // ---------------------------------------------------------------
  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
      );
  }

  Widget _statusButton(
      String label,
      bool selected,
      Color color,
      VoidCallback onTap,
      ) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 32,
        width: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? color : const Color(0xFFF3F6F5),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? color : const Color(0xFFE5ECE9),
          ),
          boxShadow: selected
              ? [
            BoxShadow(
              color: color.withValues(alpha: 0.3),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : muted,
            fontWeight: FontWeight.w800,
            fontSize: 11.5,
          ),
        ),
      ),
    );
  }

  BoxDecoration _cardDecoration() {
    return BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xFFE8EEEB)),
      boxShadow: [
        BoxShadow(
          color: dark.withValues(alpha: 0.025),
          blurRadius: 14,
          offset: const Offset(0, 4),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final text = switch (label) {
      'P' => 'Present',
      'A' => 'Absent',
      _ => 'Late',
    };

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          height: 7,
          width: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 3),
        Text(
          text,
          style: const TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w700,
            color: Color(0xFF84918D),
          ),
        ),
      ],
    );
  }
}