import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'qr_service.dart';

export 'qr_service.dart';

// =====================================================================
// QR UI: create page, share dialog, list of QR codes.
// Admin panel आणि Teacher app दोन्ही हेच widgets वापरतात.
// =====================================================================

const _dark = Color(0xFF183B45);
const _muted = Color(0xFF7B8794);
const _border = Color(0xFFE3E9EC);
const _red = Color(0xFFE5484D);

/// QR कोण तयार करतोय (Firestore मध्ये save होतं).
class QrCreator {
  const QrCreator({
    required this.uid,
    required this.name,
    required this.role,
    this.schoolName = '',
  });

  final String uid;
  final String name;
  final String role; // 'admin' | 'teacher'
  final String schoolName;
}

void _snack(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? _red : null,
      behavior: SnackBarBehavior.floating,
    ));
}

String _fmtSize(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / 1024).ceil()} KB';
}

String _fmtDate(DateTime? d) {
  if (d == null) return 'Just now';
  const m = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${d.day} ${m[d.month - 1]} ${d.year}';
}

const _mime = {
  'mp3': 'audio/mpeg',
  'm4a': 'audio/mp4',
  'aac': 'audio/aac',
  'wav': 'audio/wav',
  'ogg': 'audio/ogg',
  'oga': 'audio/ogg',
  'opus': 'audio/ogg',
  'amr': 'audio/amr',
  'flac': 'audio/flac',
  'mp4': 'video/mp4',
  'm4v': 'video/mp4',
  'mov': 'video/quicktime',
  'webm': 'video/webm',
  'mkv': 'video/x-matroska',
  '3gp': 'video/3gpp',
  'avi': 'video/x-msvideo',
};

// ---------------------------------------------------------------------
// Open helpers
// ---------------------------------------------------------------------

/// Create page उघडतो; QR तयार झाला तर लगेच share dialog दाखवतो.
Future<void> openQrCreator(
  BuildContext context, {
  required QrCreator creator,
  Color accent = const Color(0xFF2F8877),
}) async {
  final item = await Navigator.of(context).push<QrItem>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => QrCreatePage(creator: creator, accent: accent),
    ),
  );
  if (item != null && context.mounted) {
    await showQrShareDialog(context, item, accent: accent);
  }
}

Future<void> showQrShareDialog(
  BuildContext context,
  QrItem item, {
  Color accent = const Color(0xFF2F8877),
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _QrShareDialog(item: item, accent: accent),
  );
}

// ---------------------------------------------------------------------
// Create page
// ---------------------------------------------------------------------

class QrCreatePage extends StatefulWidget {
  const QrCreatePage({super.key, required this.creator, required this.accent});

  final QrCreator creator;
  final Color accent;

  @override
  State<QrCreatePage> createState() => _QrCreatePageState();
}

class _QrCreatePageState extends State<QrCreatePage> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _text = TextEditingController();
  QrMediaFile? _audio;
  QrMediaFile? _video;
  bool _picking = false;
  bool _saving = false;
  double _progress = 0;

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick({required bool audio}) async {
    if (_picking || _saving) return;
    setState(() => _picking = true);
    try {
      final f = await FilePicker.pickFile(
        type: audio ? FileType.audio : FileType.video,
      );
      if (f == null) return;
      final limit =
          audio ? QrService.maxAudioBytes : QrService.maxVideoBytes;
      final known = f.lengthSync();
      if (known != null && known > limit) {
        if (mounted) {
          _snack(context,
              'File is too large (${_fmtSize(known)}). Limit is ${_fmtSize(limit)}.',
              error: true);
        }
        return;
      }
      final bytes = await f.readAsBytes();
      if (bytes.lengthInBytes > limit) {
        if (mounted) {
          _snack(context,
              'File is too large (${_fmtSize(bytes.lengthInBytes)}). Limit is ${_fmtSize(limit)}.',
              error: true);
        }
        return;
      }
      final ext = (f.extension ?? '').toLowerCase();
      final type = f.xFile.mimeType?.isNotEmpty == true
          ? f.xFile.mimeType!
          : (_mime[ext] ?? (audio ? 'audio/mpeg' : 'video/mp4'));
      final media = QrMediaFile(name: f.name, bytes: bytes, contentType: type);
      setState(() => audio ? _audio = media : _video = media);
    } catch (e) {
      if (mounted) _snack(context, 'Could not open file: $e', error: true);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_text.text.trim().isEmpty && _audio == null && _video == null) {
      _snack(context, 'Add some text, an audio or a video for the QR.',
          error: true);
      return;
    }
    setState(() {
      _saving = true;
      _progress = 0;
    });
    try {
      final c = widget.creator;
      final item = await QrService.instance.create(
        title: _title.text,
        text: _text.text,
        audio: _audio,
        video: _video,
        createdByUid: c.uid,
        createdByName: c.name,
        createdByRole: c.role,
        schoolName: c.schoolName,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (mounted) Navigator.of(context).pop(item);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        _snack(context, 'Could not create QR: $e', error: true);
      }
    }
  }

  Widget _mediaTile({
    required bool audio,
    required QrMediaFile? file,
  }) {
    final color = audio ? const Color(0xFFD18B37) : const Color(0xFF7963C9);
    final light = audio ? const Color(0xFFFFF3E3) : const Color(0xFFF0ECFF);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border),
      ),
      child: Row(
        children: [
          Container(
            height: 44,
            width: 44,
            decoration: BoxDecoration(
              color: light,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              audio ? Icons.audiotrack_rounded : Icons.videocam_rounded,
              color: color,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file?.name ?? (audio ? 'Attach audio' : 'Attach video'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, color: _dark, fontSize: 13),
                ),
                const SizedBox(height: 2),
                Text(
                  file != null
                      ? _fmtSize(file.size)
                      : audio
                          ? 'MP3, M4A, WAV… up to ${_fmtSize(QrService.maxAudioBytes)}'
                          : 'MP4, MOV, WEBM… up to ${_fmtSize(QrService.maxVideoBytes)}',
                  style: const TextStyle(fontSize: 11, color: _muted),
                ),
              ],
            ),
          ),
          if (file != null)
            IconButton(
              tooltip: 'Remove',
              onPressed: _saving
                  ? null
                  : () => setState(() => audio ? _audio = null : _video = null),
              icon: const Icon(Icons.close_rounded, color: _red),
            ),
          TextButton(
            onPressed: _saving || _picking ? null : () => _pick(audio: audio),
            child: Text(file == null ? 'Choose' : 'Change'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    final hasUpload = _audio != null || _video != null;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: const Color(0xFFF4F7F8),
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          title: const Text('Create QR code',
              style: TextStyle(fontWeight: FontWeight.w800, color: _dark)),
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Add text, audio or video. Anyone who scans the QR '
                        'can read the text and play the audio / video on '
                        'their phone, without installing anything.',
                        style: TextStyle(
                            fontSize: 12.5, height: 1.45, color: _muted),
                      ),
                      const SizedBox(height: 18),
                      TextFormField(
                        controller: _title,
                        enabled: !_saving,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Title',
                          hintText: 'e.g. Rhyme of the week',
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Required'
                            : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _text,
                        enabled: !_saving,
                        minLines: 4,
                        maxLines: 10,
                        maxLength: 5000,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Text (optional)',
                          hintText: 'Message, rhyme lyrics, instructions…',
                          alignLabelWithHint: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _mediaTile(audio: true, file: _audio),
                      _mediaTile(audio: false, file: _video),
                      const SizedBox(height: 10),
                      if (_saving) ...[
                        LinearProgressIndicator(
                          value: hasUpload ? _progress : null,
                          color: accent,
                          backgroundColor: accent.withValues(alpha: 0.15),
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          hasUpload
                              ? 'Uploading… ${(_progress * 100).round()}%'
                              : 'Creating QR…',
                          textAlign: TextAlign.center,
                          style:
                              const TextStyle(fontSize: 12, color: _muted),
                        ),
                        const SizedBox(height: 14),
                      ],
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 50),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: _saving ? null : _save,
                        icon: const Icon(Icons.qr_code_2_rounded),
                        label: Text(_saving ? 'Please wait…' : 'Create QR'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Share dialog
// ---------------------------------------------------------------------

/// Share करण्यासाठी PNG: पांढरी background, वर title, मध्ये QR.
Future<Uint8List> buildQrPng(QrItem item) async {
  const w = 1000.0;
  const qrSize = 760.0;
  const top = 150.0;
  const h = top + qrSize + 150;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, w, h));
  canvas.drawRect(
      const Rect.fromLTWH(0, 0, w, h), Paint()..color = Colors.white);

  void text(String s, double y, double size, FontWeight weight, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
            fontSize: size, fontWeight: weight, color: color, height: 1.1),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      maxLines: 2,
      ellipsis: '…',
    )..layout(maxWidth: w - 100);
    tp.paint(canvas, Offset((w - tp.width) / 2, y - tp.height / 2));
  }

  text(item.title, top / 2 + 10, 50, FontWeight.w800, _dark);

  final painter = QrPainter(
    data: item.viewerUrl,
    version: QrVersions.auto,
    errorCorrectionLevel: QrErrorCorrectLevel.M,
    gapless: true,
    eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: _dark),
    dataModuleStyle: const QrDataModuleStyle(
        dataModuleShape: QrDataModuleShape.square, color: _dark),
  );
  canvas.save();
  canvas.translate((w - qrSize) / 2, top);
  painter.paint(canvas, const Size(qrSize, qrSize));
  canvas.restore();

  final parts = [
    if (item.hasText) 'Text',
    if (item.hasAudio) 'Audio',
    if (item.hasVideo) 'Video',
  ].join(' · ');
  text('Scan to open  ·  $parts', top + qrSize + 70, 34, FontWeight.w600,
      _muted);

  final img = await recorder.endRecording().toImage(w.toInt(), h.toInt());
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

String _fileName(QrItem item) {
  final base = item.title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return 'qr-${base.isEmpty ? item.id : base}.png';
}

Future<void> shareQr(BuildContext context, QrItem item) async {
  final box = context.findRenderObject() as RenderBox?;
  try {
    final png = await buildQrPng(item);
    await SharePlus.instance.share(ShareParams(
      title: item.title,
      text: '${item.title}\nScan the QR or open: ${item.viewerUrl}',
      files: [
        XFile.fromData(png, mimeType: 'image/png', name: _fileName(item)),
      ],
      fileNameOverrides: [_fileName(item)],
      sharePositionOrigin:
          box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ));
  } catch (e) {
    if (context.mounted) _snack(context, 'Could not share: $e', error: true);
  }
}

class _QrShareDialog extends StatelessWidget {
  const _QrShareDialog({required this.item, required this.accent});

  final QrItem item;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                item.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w800, color: _dark),
              ),
              const SizedBox(height: 6),
              _ContentChips(item: item, center: true),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: _border),
                ),
                child: QrImageView(
                  data: item.viewerUrl,
                  size: 230,
                  backgroundColor: Colors.white,
                  eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.square, color: _dark),
                  dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: _dark),
                ),
              ),
              const SizedBox(height: 18),
              Builder(
                builder: (btnCtx) => FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => shareQr(btnCtx, item),
                  icon: const Icon(Icons.share_rounded),
                  label: const Text('Share QR'),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                            ClipboardData(text: item.viewerUrl));
                        if (context.mounted) _snack(context, 'Link copied');
                      },
                      icon: const Icon(Icons.link_rounded, size: 18),
                      label: const Text('Copy link'),
                    ),
                  ),
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () => launchUrl(Uri.parse(item.viewerUrl),
                          mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: const Text('Open'),
                    ),
                  ),
                ],
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close', style: TextStyle(color: _muted)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContentChips extends StatelessWidget {
  const _ContentChips({required this.item, this.center = false});

  final QrItem item;
  final bool center;

  @override
  Widget build(BuildContext context) {
    Widget chip(IconData icon, String label, Color color) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: color),
              const SizedBox(width: 4),
              Text(label,
                  style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: color)),
            ],
          ),
        );
    return Wrap(
      alignment: center ? WrapAlignment.center : WrapAlignment.start,
      spacing: 6,
      runSpacing: 6,
      children: [
        if (item.hasText)
          chip(Icons.notes_rounded, 'Text', const Color(0xFF4786C7)),
        if (item.hasAudio)
          chip(Icons.audiotrack_rounded, 'Audio', const Color(0xFFD18B37)),
        if (item.hasVideo)
          chip(Icons.videocam_rounded, 'Video', const Color(0xFF7963C9)),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// List of QR codes
// ---------------------------------------------------------------------

/// QR codes चा grid. [ownerUid] दिला तर फक्त त्या user चे दिसतात.
class QrLibrary extends StatefulWidget {
  const QrLibrary({
    super.key,
    this.ownerUid,
    required this.onCreate,
    this.accent = const Color(0xFF2F8877),
    this.showCreator = false,
    this.padding = EdgeInsets.zero,
    this.shrinkWrap = false,
  });

  final String? ownerUid;
  final VoidCallback onCreate;
  final Color accent;
  final bool showCreator;
  final EdgeInsets padding;
  final bool shrinkWrap;

  @override
  State<QrLibrary> createState() => _QrLibraryState();
}

class _QrLibraryState extends State<QrLibrary> {
  late Stream<List<QrItem>> _stream;

  @override
  void initState() {
    super.initState();
    _stream = QrService.instance.watch(ownerUid: widget.ownerUid);
  }

  @override
  void didUpdateWidget(QrLibrary old) {
    super.didUpdateWidget(old);
    if (old.ownerUid != widget.ownerUid) {
      _stream = QrService.instance.watch(ownerUid: widget.ownerUid);
    }
  }

  Future<void> _delete(QrItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete QR?'),
        content: Text(
            '"${item.title}" and its files will be deleted. Anyone who '
            'scans this QR will no longer see it.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await QrService.instance.delete(item);
      if (mounted) _snack(context, 'QR deleted');
    } catch (e) {
      if (mounted) _snack(context, 'Could not delete: $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<QrItem>>(
      stream: _stream,
      builder: (context, snap) {
        if (snap.hasError) {
          return Padding(
            padding: widget.padding,
            child: Text('Could not load QR codes: ${snap.error}',
                style: const TextStyle(color: _red)),
          );
        }
        if (!snap.hasData) {
          return const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final list = snap.data!;
        if (list.isEmpty) return _empty();

        return LayoutBuilder(builder: (context, c) {
          final cols = (c.maxWidth / 300).floor().clamp(1, 4);
          return GridView.builder(
            padding: widget.padding,
            shrinkWrap: widget.shrinkWrap,
            physics: widget.shrinkWrap
                ? const NeverScrollableScrollPhysics()
                : null,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              mainAxisExtent: 128,
            ),
            itemCount: list.length,
            itemBuilder: (_, i) => _card(list[i]),
          );
        });
      },
    );
  }

  Widget _empty() {
    return Padding(
      padding: widget.padding,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _border),
        ),
        child: Column(
          children: [
            Icon(Icons.qr_code_2_rounded, size: 54, color: widget.accent),
            const SizedBox(height: 10),
            const Text('No QR codes yet',
                style: TextStyle(
                    fontWeight: FontWeight.w800, fontSize: 15, color: _dark)),
            const SizedBox(height: 4),
            const Text(
              'Create a QR with text, audio or video and share it.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: _muted),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: widget.accent),
              onPressed: widget.onCreate,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Create QR'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card(QrItem item) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => showQrShareDialog(context, item, accent: widget.accent),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _border),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _border),
                ),
                child: QrImageView(
                  data: item.viewerUrl,
                  size: 88,
                  padding: EdgeInsets.zero,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                            color: _dark)),
                    const SizedBox(height: 6),
                    _ContentChips(item: item),
                    const SizedBox(height: 6),
                    Text(
                      widget.showCreator && item.createdByName.isNotEmpty
                          ? '${item.createdByName} · ${_fmtDate(item.createdAt)}'
                          : _fmtDate(item.createdAt),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10.5, color: _muted),
                    ),
                  ],
                ),
              ),
              Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Builder(
                    builder: (btnCtx) => IconButton(
                      tooltip: 'Share',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => shareQr(btnCtx, item),
                      icon: Icon(Icons.share_rounded,
                          size: 19, color: widget.accent),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Delete',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _delete(item),
                    icon: const Icon(Icons.delete_outline_rounded,
                        size: 19, color: _red),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
