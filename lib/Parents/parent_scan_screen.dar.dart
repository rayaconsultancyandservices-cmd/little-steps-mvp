import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

import '../state/app_state.dart';
import 'parent_home_screen.dart' show ParentColors;

/// Parent · Scan & Learn (कोणताही QR स्कॅन करतो)
///
///  - QR मध्ये web link असेल (http / https / www.) तर ती थेट browser मध्ये उघडते.
///  - QR मध्ये धड्याचा कोड असेल (ls:c4-eng-01) तर app मधली lesson screen उघडते.
///  - इतर मजकूर असेल तर तो दाखवतो (Copy / Search on web).
///  - कोड Firestore मधल्या `lessons` collection मध्ये `code` field वर शोधला जातो
///    (`ls:c4-eng-01` किंवा `c4-eng-01` दोन्ही प्रकारे साठवलेला चालतो)
///  - धडा सापडला की [onLesson] ला दिला जातो. तो दिला नसेल तर पूर्ण धड्याची
///    screen उघडते (Read + Listen).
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
    required this.audioUrl,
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
      audioUrl: s('audioUrl'),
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
  final String audioUrl;
}

class ParentScanScreen extends StatefulWidget {
  const ParentScanScreen({super.key, this.onBack, this.onLesson});

  final VoidCallback? onBack;

  /// दिला असेल तर धडा सापडल्यावर default Lesson screen ऐवजी हा चालतो.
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

  // तोच QR लगेच पुन्हा उघडू नये म्हणून.
  String? _lastRaw;
  DateTime _lastAt = DateTime.fromMillisecondsSinceEpoch(0);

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
      _lastAt = DateTime.now(); // browser मधून परत आल्यावर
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
    if (raw == _lastRaw &&
        DateTime.now().difference(_lastAt) < const Duration(seconds: 4)) {
      return;
    }
    await _handleCode(raw);
  }

  /// मजकूर web link असेल तर Uri, नाहीतर null.
  Uri? _webLink(String raw) {
    var text = raw.trim();
    // "www.abc.com" किंवा "abc.com/page" ला https:// जोडतो.
    final bare = RegExp(r'^([A-Za-z0-9-]+\.)+[A-Za-z]{2,}([/?#]\S*)?$');
    if (bare.hasMatch(text)) text = 'https://$text';
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty) return null;
    return (uri.scheme == 'http' || uri.scheme == 'https') ? uri : null;
  }

  Future<void> _openInBrowser(Uri uri) async {
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened) _showMessage('Could not open this link.');
  }

  /// link नसलेला आणि धड्याचा कोड नसलेला मजकूर.
  Future<void> _showText(String text) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'QR content',
          style: TextStyle(
            fontWeight: FontWeight.w900,
            color: ParentColors.dark,
          ),
        ),
        content: SingleChildScrollView(child: SelectableText(text)),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            },
            child: const Text('Copy'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              unawaited(_openInBrowser(
                Uri.https('www.google.com', '/search', {'q': text}),
              ));
            },
            child: const Text('Search on web'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  /// 'ls:c4-eng-01' -> 'c4-eng-01'.  चुकीचं असेल तर null.
  String? _parse(String raw, {bool manual = false}) {
    var text = raw.trim();
    if (text.toLowerCase().startsWith(_prefix)) {
      text = text.substring(_prefix.length).trim();
    } else if (!manual) {
      return null; // आपला QR नाही
    }
    // हाताने टाकताना Capital अक्षरं आली तरी चालावीत.
    if (manual) text = text.toLowerCase();
    // code मध्ये school + class + subject असतं, म्हणून तो लांब असू शकतो.
    final ok = RegExp(r'^[A-Za-z0-9._-]{1,200}$').hasMatch(text);
    return ok ? text : null;
  }

  Future<void> _handleCode(String raw, {bool manual = false}) async {
    if (_busy) return;
    _lastRaw = raw;
    setState(() {
      _busy = true;
      _message = null;
    });
    HapticFeedback.mediumImpact();
    await _safeStop(); // तपासत असताना कॅमेरा थांबवतो
    if (!mounted) return;

    // 1) web link -> थेट browser
    final link = _webLink(raw);
    if (link != null) {
      await _openInBrowser(link);
      await _resume(wait: const Duration(milliseconds: 1500));
      return;
    }

    // 2) धड्याचा कोड नसेल -> मजकूर दाखवा
    final code = _parse(raw, manual: manual);
    if (code == null) {
      await _showText(raw.trim());
      await _resume();
      return;
    }

    // 3) धड्याचा कोड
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
      await _openLesson(lesson);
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
    // browser उघडलेला असेल तर कॅमेरा आत्ता सुरू करत नाही; परत आल्यावर होतो.
    final life = WidgetsBinding.instance.lifecycleState;
    if (life == null || life == AppLifecycleState.resumed) {
      await _safeStart();
    }
    if (!mounted) return;
    _lastAt = DateTime.now();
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
                  'Scan any QR code',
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
                'or type the link or code.',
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
  // धडा सापडल्यावर पूर्ण धडा उघडतो
  // ---------------------------------------------------------------
  Future<void> _openLesson(ScannedLesson l) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => _LessonScreen(lesson: l)),
    );
  }
}

/// पूर्ण धडा: वाचा (summary + content) आणि ऐका (audio link).
class _LessonScreen extends StatelessWidget {
  const _LessonScreen({required this.lesson});

  final ScannedLesson lesson;

  Future<void> _listen(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final uri = Uri.tryParse(lesson.audioUrl);
    var opened = false;
    if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
      try {
        opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
    if (!opened) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open the audio.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = lesson;
    final app = AppState.instance;
    final pills = <String>[
      // classId हा लांब कोड आहे; स्वतःच्या वर्गाचा धडा असेल तरच नाव दाखवतो.
      if (l.classLabel == app.classId && app.className.isNotEmpty)
        app.className,
      if (l.subject.isNotEmpty) l.subject,
      if (l.chapterNo.isNotEmpty) 'Chapter ${l.chapterNo}',
    ];

    return Scaffold(
      backgroundColor: ParentColors.pageBg,
      appBar: AppBar(
        backgroundColor: ParentColors.pageBg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: ParentColors.dark,
        title: const Text(
          'Lesson',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          24 + MediaQuery.of(context).padding.bottom,
        ),
        children: [
          Text(
            l.title.isEmpty ? 'Untitled lesson' : l.title,
            style: const TextStyle(
              fontSize: 22,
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
          if (l.audioUrl.isNotEmpty) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _listen(context),
              icon: const Icon(Icons.volume_up_rounded),
              label: const Text('Listen'),
              style: FilledButton.styleFrom(
                backgroundColor: ParentColors.primary,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ],
          if (l.summary.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(
              l.summary,
              style: const TextStyle(
                fontSize: 14,
                height: 1.5,
                fontWeight: FontWeight.w700,
                color: ParentColors.dark,
              ),
            ),
          ],
          const SizedBox(height: 16),
          SelectableText(
            l.content.isEmpty
                ? 'The lesson text has not been added yet.'
                : l.content,
            style: const TextStyle(
              fontSize: 15,
              height: 1.6,
              color: ParentColors.dark,
            ),
          ),
        ],
      ),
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
        'Type link or code',
        style: TextStyle(fontWeight: FontWeight.w900, color: ParentColors.dark),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (v) => Navigator.pop(context, v),
        decoration: InputDecoration(
          hintText: 'e.g. www.example.com',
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