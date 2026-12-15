import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'parent_home_screen.dart' show ParentColors;

/// Parent · Scan & Learn (पुस्तकातल्या धड्यावरचा QR स्कॅन करतो)
///
///  - QR मध्ये फक्त एक छोटा कोड असतो:  ls:c4-eng-01
///    (ls: ने सुरू न होणारे QR नाकारले जातात — बनावट link कधीच उघडत नाही)
///  - कोड Firestore मधल्या `lessons` collection मध्ये `code` field वर शोधला जातो
///    (`ls:c4-eng-01` किंवा `c4-eng-01` दोन्ही प्रकारे साठवलेला चालतो)
///  - धडा सापडला की [onLesson] ला दिला जातो. तो दिला नसेल तर धड्याची
///    छोटी माहिती (class / subject / chapter / नाव) bottom sheet मध्ये दिसते.
///    पुढच्या टप्प्यात Lesson screen इथे जोडली जाईल.
///  - कॅमेरा चालत नसेल तर कोड हाताने टाकायची सोय आहे.

/// स्कॅन करून सापडलेल्या धड्याची माहिती (Lesson screen ला देण्यासाठी).
class ScannedLesson {
  const ScannedLesson({
    required this.id,
    required this.code,
    required this.title,
    required this.subject,
    required this.bookName,
    required this.chapterNo,
    required this.classLabel,
    required this.summary,
    required this.content,
  });

  factory ScannedLesson.fromMap(String id, Map<String, dynamic> m) {
    String s(String key) => (m[key] ?? '').toString().trim();
    return ScannedLesson(
      id: id,
      code: s('code'),
      title: s('title'),
      subject: s('subject'),
      bookName: s('bookName'),
      chapterNo: s('chapterNo'),
      classLabel: s('classId'),
      summary: s('summary'),
      content: s('content'),
    );
  }

  final String id;
  final String code;
  final String title;
  final String subject;
  final String bookName;
  final String chapterNo;
  final String classLabel;
  final String summary;
  final String content;
}

class ParentScanScreen extends StatefulWidget {
  const ParentScanScreen({super.key, this.onBack, this.onLesson});

  final VoidCallback? onBack;

  /// धडा सापडल्यावर हा चालतो. (पुढच्या टप्प्यात Lesson screen उघडायला वापरा.)
  final Future<void> Function(ScannedLesson lesson)? onLesson;

  @override
  State<ParentScanScreen> createState() => _ParentScanScreenState();
}

class _ParentScanScreenState extends State<ParentScanScreen>
    with WidgetsBindingObserver {
  static const String _prefix = 'ls:';

  final MobileScannerController _camera = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    facing: CameraFacing.back,
    formats: const [BarcodeFormat.qrCode],
  );

  bool _busy = false; // कोड तपासत असताना पुन्हा स्कॅन होऊ नये
  bool _torchOn = false;
  String? _message;
  Timer? _messageTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _messageTimer?.cancel();
    unawaited(_camera.dispose());
    super.dispose();
  }

  // App background ला गेला की कॅमेरा बंद, परत आला की सुरू.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!_busy) unawaited(_safeStart());
    } else {
      unawaited(_safeStop());
    }
  }

  Future<void> _safeStart() async {
    try {
      await _camera.start();
    } catch (_) {}
  }

  Future<void> _safeStop() async {
    try {
      await _camera.stop();
    } catch (_) {}
  }

  // ---------------------------------------------------------------
  // SCAN LOGIC
  // ---------------------------------------------------------------
  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy) return;
    String? raw;
    for (final b in capture.barcodes) {
      final v = b.rawValue;
      if (v != null && v.trim().isNotEmpty) {
        raw = v.trim();
        break;
      }
    }
    if (raw == null) return;
    await _handleCode(raw);
  }

  /// 'ls:c4-eng-01' -> 'c4-eng-01'.  चुकीचं असेल तर null.
  String? _parse(String raw, {bool manual = false}) {
    var text = raw.trim();
    if (text.toLowerCase().startsWith(_prefix)) {
      text = text.substring(_prefix.length).trim();
    } else if (!manual) {
      return null; // आपला QR नाही
    }
    final ok = RegExp(r'^[A-Za-z0-9._-]{1,60}$').hasMatch(text);
    return ok ? text : null;
  }

  Future<void> _handleCode(String raw, {bool manual = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    HapticFeedback.mediumImpact();
    await _safeStop(); // तपासत असताना कॅमेरा थांबवतो

    final code = _parse(raw, manual: manual);
    if (code == null) {
      _showMessage('This is not a Little Steps lesson QR code.');
      await _resume(wait: const Duration(milliseconds: 1500));
      return;
    }

    final (lesson, problem) = await _find(code);
    if (!mounted) return;
    if (lesson == null) {
      _showMessage(problem ?? 'Lesson not found.');
      await _resume(wait: const Duration(milliseconds: 1500));
      return;
    }

    final callback = widget.onLesson;
    if (callback != null) {
      await callback(lesson);
    } else {
      await _showPreview(lesson);
    }
    await _resume();
  }

  /// Firestore मध्ये धडा शोधतो. (धडा, समस्येचा मजकूर)
  Future<(ScannedLesson?, String?)> _find(String code) async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('lessons')
          .where('code', whereIn: ['$_prefix$code', code])
          .limit(1)
          .get()
          .timeout(const Duration(seconds: 12));

      if (snap.docs.isEmpty) {
        return (null, 'Lesson not found. Please ask your teacher.');
      }
      final d = snap.docs.first;
      final m = d.data();
      if (m['active'] == false) {
        return (null, 'This lesson is not available right now.');
      }
      return (ScannedLesson.fromMap(d.id, m), null);
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        return (null, 'No permission to open lessons yet. Please contact school.');
      }
      return (null, 'Could not load the lesson. Check your internet.');
    } catch (_) {
      return (null, 'Could not load the lesson. Check your internet.');
    }
  }

  Future<void> _resume({Duration wait = Duration.zero}) async {
    if (wait > Duration.zero) await Future<void>.delayed(wait);
    if (!mounted) return;
    await _safeStart();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _torchOn = false;
    });
  }

  void _showMessage(String text) {
    if (!mounted) return;
    setState(() => _message = text);
    _messageTimer?.cancel();
    _messageTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _message = null);
    });
  }

  Future<void> _toggleTorch() async {
    try {
      await _camera.toggleTorch();
      if (mounted) setState(() => _torchOn = !_torchOn);
    } catch (_) {
      _showMessage('Flashlight is not available on this phone.');
    }
  }

  Future<void> _typeCode() async {
    if (_busy) return;
    final text = await showDialog<String>(
      context: context,
      builder: (_) => const _CodeDialog(),
    );
    if (text == null || text.trim().isEmpty || !mounted) return;
    await _handleCode(text, manual: true);
  }

  // ---------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ParentColors.pageBg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _header(),
            Expanded(child: _cameraCard()),
            _messageBanner(),
            _controls(),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Row(
        children: [
          _roundBtn(
            Icons.arrow_back_ios_new_rounded,
            widget.onBack ?? () => Navigator.maybePop(context),
            'Back',
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Scan & Learn',
                  style: TextStyle(
                    fontSize: 20,
                    height: 1.1,
                    fontWeight: FontWeight.w900,
                    color: ParentColors.dark,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Scan the QR code printed in the book',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: ParentColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _roundBtn(IconData icon, VoidCallback onTap, String tooltip) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white,
        shape: const CircleBorder(
          side: BorderSide(color: ParentColors.border),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(icon, size: 18, color: ParentColors.dark),
          ),
        ),
      ),
    );
  }

  Widget _cameraCard() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Container(
          color: ParentColors.dark,
          child: Stack(
            fit: StackFit.expand,
            children: [
              MobileScanner(controller: _camera, onDetect: _onDetect),

              // स्कॅन करायची चौकट
              IgnorePointer(
                child: Center(
                  child: Container(
                    width: 230,
                    height: 230,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(color: Colors.white, width: 3),
                    ),
                  ),
                ),
              ),

              // तपासत असताना
              if (_busy)
                const ColoredBox(
                  color: Color(0x99000000),
                  child: Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  ),
                ),

              // कॅमेरा परवानगी / कॅमेरा त्रुटी
              ValueListenableBuilder<MobileScannerState>(
                valueListenable: _camera,
                builder: (context, state, _) {
                  if (state.error == null) return const SizedBox.shrink();
                  return _cameraProblem();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cameraProblem() {
    return Container(
      color: ParentColors.dark,
      padding: const EdgeInsets.all(28),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.no_photography_rounded,
              size: 48, color: Colors.white),
          const SizedBox(height: 14),
          const Text(
            'Camera is not available',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w900,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Please allow camera permission in the phone Settings, '
                'or type the code printed below the QR.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: Color(0xFFD3E6F5),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _safeStart,
            style: FilledButton.styleFrom(
              backgroundColor: ParentColors.primary,
            ),
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }

  Widget _messageBanner() {
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      child: _message == null
          ? const SizedBox(width: double.infinity)
          : Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFFDECE8),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFF4C3BA)),
        ),
        child: Row(
          children: [
            const Icon(Icons.info_outline_rounded,
                size: 18, color: ParentColors.danger),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _message!,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: ParentColors.dark,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _controls() {
    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        12 + MediaQuery.of(context).padding.bottom,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: ParentColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _toggleTorch,
              icon: Icon(
                _torchOn
                    ? Icons.flashlight_off_rounded
                    : Icons.flashlight_on_rounded,
                size: 18,
              ),
              label: Text(_torchOn ? 'Light off' : 'Light on'),
              style: OutlinedButton.styleFrom(
                foregroundColor: ParentColors.dark,
                side: const BorderSide(color: ParentColors.border),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton.icon(
              onPressed: _typeCode,
              icon: const Icon(Icons.keyboard_rounded, size: 18),
              label: const Text('Type code'),
              style: FilledButton.styleFrom(
                backgroundColor: ParentColors.primary,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------
  // धडा सापडल्यावर दिसणारी छोटी माहिती (Lesson screen येईपर्यंत)
  // ---------------------------------------------------------------
  Future<void> _showPreview(ScannedLesson l) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final pills = <String>[
          if (l.classLabel.isNotEmpty) 'Class ${l.classLabel}',
          if (l.subject.isNotEmpty) l.subject,
          if (l.chapterNo.isNotEmpty) 'Chapter ${l.chapterNo}',
        ];
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            20 + MediaQuery.of(ctx).padding.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: ParentColors.border,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: const BoxDecoration(
                      color: ParentColors.tintStrong,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.check_rounded,
                        color: ParentColors.primary),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'Lesson found',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: ParentColors.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                l.title.isEmpty ? 'Untitled lesson' : l.title,
                style: const TextStyle(
                  fontSize: 20,
                  height: 1.2,
                  fontWeight: FontWeight.w900,
                  color: ParentColors.dark,
                ),
              ),
              if (l.bookName.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  l.bookName,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: ParentColors.muted,
                  ),
                ),
              ],
              if (pills.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [for (final p in pills) _Pill(p)],
                ),
              ],
              if (l.summary.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  l.summary,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: ParentColors.dark,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              const Text(
                'The full lesson (Read + Listen) will open here soon.',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: ParentColors.muted,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: FilledButton.styleFrom(
                    backgroundColor: ParentColors.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: const Text(
                    'Scan another',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: ParentColors.tint,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: ParentColors.dark,
        ),
      ),
    );
  }
}

/// कोड हाताने टाकायचा dialog. (स्वतःचा controller सांभाळतो.)
class _CodeDialog extends StatefulWidget {
  const _CodeDialog();

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: const Text(
        'Type lesson code',
        style: TextStyle(fontWeight: FontWeight.w900, color: ParentColors.dark),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (v) => Navigator.pop(context, v),
        decoration: InputDecoration(
          hintText: 'e.g. c4-eng-01',
          filled: true,
          fillColor: ParentColors.tint,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(
            'Cancel',
            style: TextStyle(color: ParentColors.muted),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text(
            'Open',
            style: TextStyle(
              color: ParentColors.primary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}