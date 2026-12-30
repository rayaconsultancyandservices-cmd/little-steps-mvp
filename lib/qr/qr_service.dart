import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../config/app_config.dart';

// =====================================================================
// QR CODES  (Admin panel + Teacher app दोन्हीकडे वापरलं जातं)
//
// Firestore:  qr_codes/{id}
//   title, text, audioUrl, audioName, audioPath, videoUrl, videoName,
//   videoPath, createdByUid, createdByName, createdByRole, schoolName,
//   createdAt
// Storage:    qr_media/{uid}/{id}/audio_<name>  |  video_<name>
//
// QR मध्ये web viewer चा link असतो:  <publicWebBaseUrl>/q.html?id=<id>
// तो page (web/q.html) text दाखवतो आणि audio / video play करतो.
// =====================================================================

String _s(dynamic v) => v == null ? '' : v.toString();

class QrItem {
  const QrItem({
    required this.id,
    required this.title,
    required this.text,
    required this.audioUrl,
    required this.audioName,
    required this.audioPath,
    required this.videoUrl,
    required this.videoName,
    required this.videoPath,
    required this.createdByUid,
    required this.createdByName,
    required this.createdByRole,
    this.createdAt,
  });

  final String id;
  final String title;
  final String text;
  final String audioUrl;
  final String audioName;
  final String audioPath;
  final String videoUrl;
  final String videoName;
  final String videoPath;
  final String createdByUid;
  final String createdByName;
  final String createdByRole;
  final DateTime? createdAt;

  bool get hasText => text.trim().isNotEmpty;
  bool get hasAudio => audioUrl.isNotEmpty;
  bool get hasVideo => videoUrl.isNotEmpty;

  /// QR मध्ये encode होणारा link.
  String get viewerUrl => QrService.viewerUrlFor(id);

  factory QrItem.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final x = d.data() ?? const <String, dynamic>{};
    final t = x['createdAt'];
    return QrItem(
      id: d.id,
      title: _s(x['title']),
      text: _s(x['text']),
      audioUrl: _s(x['audioUrl']),
      audioName: _s(x['audioName']),
      audioPath: _s(x['audioPath']),
      videoUrl: _s(x['videoUrl']),
      videoName: _s(x['videoName']),
      videoPath: _s(x['videoPath']),
      createdByUid: _s(x['createdByUid']),
      createdByName: _s(x['createdByName']),
      createdByRole: _s(x['createdByRole']),
      createdAt: t is Timestamp ? t.toDate() : null,
    );
  }
}

/// Upload साठी निवडलेली file (bytes memory मध्ये).
class QrMediaFile {
  const QrMediaFile({
    required this.name,
    required this.bytes,
    required this.contentType,
  });

  final String name;
  final Uint8List bytes;
  final String contentType;

  int get size => bytes.lengthInBytes;
}

class QrService {
  QrService._();
  static final QrService instance = QrService._();

  static const int maxAudioBytes = 20 * 1024 * 1024; // 20 MB
  static const int maxVideoBytes = 100 * 1024 * 1024; // 100 MB

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection('qr_codes');

  static String viewerUrlFor(String id) =>
      '${AppConfig.publicWebBaseUrl}/q.html?id=${Uri.encodeQueryComponent(id)}';

  /// [ownerUid] दिला तर फक्त त्याचे QR (Teacher), नाहीतर सर्व (Admin).
  Stream<List<QrItem>> watch({String? ownerUid}) {
    Query<Map<String, dynamic>> q = _col;
    if (ownerUid != null) q = q.where('createdByUid', isEqualTo: ownerUid);
    return q.snapshots().map((snap) {
      final list = [for (final d in snap.docs) QrItem.fromDoc(d)];
      list.sort((a, b) => (b.createdAt ?? DateTime(2100))
          .compareTo(a.createdAt ?? DateTime(2100)));
      return list;
    });
  }

  /// Files upload करून नवीन QR document तयार करतो.
  /// [onProgress] ला 0..1 मिळतं (सर्व files मिळून).
  Future<QrItem> create({
    required String title,
    required String text,
    QrMediaFile? audio,
    QrMediaFile? video,
    required String createdByUid,
    required String createdByName,
    required String createdByRole,
    String schoolName = '',
    void Function(double progress)? onProgress,
  }) async {
    final doc = _col.doc();
    final total = (audio?.size ?? 0) + (video?.size ?? 0);
    var doneBefore = 0;
    final uploaded = <String>[];

    Future<({String url, String path})> upload(
        QrMediaFile f, String kind) async {
      final path =
          'qr_media/$createdByUid/${doc.id}/${kind}_${_safeName(f.name)}';
      final task = _storage.ref(path).putData(
            f.bytes,
            SettableMetadata(contentType: f.contentType),
          );
      final sub = task.snapshotEvents.listen((e) {
        if (total > 0) {
          onProgress?.call((doneBefore + e.bytesTransferred) / total);
        }
      });
      try {
        await task;
      } finally {
        await sub.cancel();
      }
      uploaded.add(path);
      doneBefore += f.size;
      final url = await _storage.ref(path).getDownloadURL();
      return (url: url, path: path);
    }

    try {
      final a = audio == null ? null : await upload(audio, 'audio');
      final v = video == null ? null : await upload(video, 'video');

      await doc.set({
        'title': title.trim(),
        'text': text.trim(),
        'audioUrl': a?.url ?? '',
        'audioName': audio?.name ?? '',
        'audioPath': a?.path ?? '',
        'videoUrl': v?.url ?? '',
        'videoName': video?.name ?? '',
        'videoPath': v?.path ?? '',
        'createdByUid': createdByUid,
        'createdByName': createdByName,
        'createdByRole': createdByRole,
        'schoolName': schoolName,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // अर्धवट upload झालेल्या files काढून टाका.
      for (final p in uploaded) {
        unawaited(_storage.ref(p).delete().catchError((_) {}));
      }
      rethrow;
    }

    onProgress?.call(1);
    return QrItem.fromDoc(await doc.get());
  }

  Future<void> delete(QrItem item) async {
    for (final p in [item.audioPath, item.videoPath]) {
      if (p.isEmpty) continue;
      try {
        await _storage.ref(p).delete();
      } on FirebaseException catch (e) {
        if (e.code != 'object-not-found') rethrow;
      }
    }
    await _col.doc(item.id).delete();
  }

  static String _safeName(String name) {
    final clean = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    return clean.isEmpty ? 'file' : clean;
  }
}
