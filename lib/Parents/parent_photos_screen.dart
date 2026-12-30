import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:url_launcher/url_launcher.dart';

import '../state/app_state.dart';
import '../widgets/parent_widgets.dart';
import 'parent_home_screen.dart' show ParentColors;

bool _isLink(String? url) => url != null && url.startsWith('https://');

/// Teacher ची एक पाठवणी (या tab मध्ये दिसणाऱ्या फोटो / link सह).
class _Post {
  const _Post(this.batch, this.photos, this.links);

  final PhotoBatch batch;
  final List<SharedPhoto> photos;
  final List<SharedPhoto> links;
}

/// P2 · Photos  (My child / Class photos)
class ParentPhotosScreen extends StatefulWidget {
  const ParentPhotosScreen({super.key, this.onBack});

  /// Back arrow action.
  final VoidCallback? onBack;

  @override
  State<ParentPhotosScreen> createState() => _ParentPhotosScreenState();
}

class _ParentPhotosScreenState extends State<ParentPhotosScreen> {
  int _tab = 0; // 0 = My child, 1 = Class photos

  static const int _maxTiles = 6; // एका पाठवणीत स्क्रीनवर जास्तीत जास्त

  List<_Post> _posts(AppState s) {
    final out = <_Post>[];
    for (final b in s.photoBatches) {
      final list = _tab == 0
          ? b.photos.where((p) => s.child.matches(p.tags)).toList()
          : (b.wholeClass ? b.photos : <SharedPhoto>[]);
      if (list.isEmpty) continue;
      out.add(_Post(
        b,
        list.where((p) => !_isLink(p.url)).toList(),
        list.where((p) => _isLink(p.url)).toList(),
      ));
    }
    return out;
  }

  String _dayTitle(DateTime d) {
    final now = DateTime.now();
    if (AppState.sameDay(d, now)) return 'Today';
    if (AppState.sameDay(d, DateTime(now.year, now.month, now.day - 1))) {
      return 'Yesterday';
    }
    return AppState.dateLabel(d);
  }

  Future<void> _openLink(String url) async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
    if (!opened && mounted) showSnack(context, 'Could not open the link.');
  }

  void _openViewer(_Post post, int index) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _PhotoViewer(
          photos: post.photos,
          initial: index,
          caption: post.batch.caption,
          date: _dayTitle(post.batch.sentAt),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppState.instance,
      builder: (context, _) {
        final s = AppState.instance;
        final posts = _posts(s);

        return Column(
          children: [
            _header(s),
            _tabs(),
            Expanded(
              child: posts.isEmpty
                  ? _empty(s)
                  : ListView.builder(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
                itemCount: posts.length,
                itemBuilder: (context, i) {
                  final day = posts[i].batch.sentAt;
                  final newDay = i == 0 ||
                      !AppState.sameDay(posts[i - 1].batch.sentAt, day);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (newDay)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(2, 8, 2, 8),
                          child: Text(
                            _dayTitle(day),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              color: ParentColors.dark,
                            ),
                          ),
                        ),
                      _postCard(posts[i]),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _header(AppState s) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: widget.onBack ?? () => Navigator.maybePop(context),
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 18,
              color: ParentColors.dark,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Photos',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: ParentColors.dark,
                  ),
                ),
                Text(
                  '${s.child.firstName} · ${s.className}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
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

  Widget _tabs() {
    Widget tab(String label, int value) {
      final on = _tab == value;
      return Expanded(
        child: InkWell(
          onTap: () => setState(() => _tab = value),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: on ? ParentColors.primary : ParentColors.border,
                  width: on ? 2.5 : 1,
                ),
              ),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: on ? ParentColors.primary : ParentColors.muted,
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(children: [tab('My child', 0), tab('Class photos', 1)]),
    );
  }

  Widget _postCard(_Post post) {
    final count = post.photos.length;
    final shown = count > _maxTiles ? _maxTiles : count;
    final caption = post.batch.caption.trim();

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ParentColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (caption.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
              child: Text(
                caption,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: ParentColors.dark,
                ),
              ),
            ),
          if (count > 0)
            GridView.builder(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: shown,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                // १ फोटो मोठा, २-४ असतील तर २ कॉलम, जास्त असतील तर ३
                crossAxisCount: count == 1 ? 1 : (count <= 4 ? 2 : 3),
                childAspectRatio: count == 1 ? 4 / 3 : 1,
                crossAxisSpacing: 5,
                mainAxisSpacing: 5,
              ),
              itemBuilder: (context, i) => GestureDetector(
                onTap: () => _openViewer(post, i),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _PhotoImage(url: post.photos[i].url),
                      if (i == shown - 1 && count > shown)
                        ColoredBox(
                          color: Colors.black54,
                          child: Center(
                            child: Text(
                              '+${count - shown}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          for (final link in post.links) ...[
            if (count > 0) const SizedBox(height: 8),
            _linkRow(link.url!),
          ],
        ],
      ),
    );
  }

  Widget _linkRow(String url) {
    return Material(
      color: ParentColors.tint,
      borderRadius: BorderRadius.circular(12),
      child: ListTile(
        dense: true,
        onTap: () => _openLink(url),
        leading: const Icon(
          Icons.photo_library_rounded,
          color: ParentColors.primary,
        ),
        title: const Text(
          'Open photo album',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: ParentColors.dark,
          ),
        ),
        subtitle: Text(
          Uri.tryParse(url)?.host == 'drive.google.com'
              ? 'Google Drive'
              : 'Google Photos',
          style: const TextStyle(fontSize: 11, color: ParentColors.muted),
        ),
        trailing: const Icon(
          Icons.open_in_new_rounded,
          size: 18,
          color: ParentColors.primary,
        ),
      ),
    );
  }

  Widget _empty(AppState s) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.photo_library_outlined,
              size: 42,
              color: ParentColors.muted,
            ),
            const SizedBox(height: 12),
            Text(
              _tab == 0
                  ? 'No photos of ${s.child.firstName} yet.'
                  : 'No class photos yet.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: ParentColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// base64 (Spark plan) फोटो एकदाच decode करतो.
class _PhotoImage extends StatelessWidget {
  const _PhotoImage({required this.url, this.fit = BoxFit.cover});

  final String? url;
  final BoxFit fit;

  static final Map<String, Uint8List> _cache = {};

  @override
  Widget build(BuildContext context) {
    const broken = ColoredBox(
      color: ParentColors.tint,
      child: Icon(Icons.image_not_supported_outlined,
          color: ParentColors.muted),
    );

    final u = url;
    if (u == null || !u.startsWith('data:')) return broken;

    var bytes = _cache[u];
    if (bytes == null) {
      try {
        bytes = UriData.parse(u).contentAsBytes();
      } catch (_) {
        return broken;
      }
      if (_cache.length >= 100) _cache.remove(_cache.keys.first);
      _cache[u] = bytes;
    }
    return Image.memory(
      bytes,
      fit: fit,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => broken,
    );
  }
}

/// पूर्ण स्क्रीन: swipe आणि zoom.
class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({
    required this.photos,
    required this.initial,
    required this.caption,
    required this.date,
  });

  final List<SharedPhoto> photos;
  final int initial;
  final String caption;
  final String date;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final PageController _page =
  PageController(initialPage: widget.initial);
  late int _index = widget.initial;
  bool _saving = false;

  // सध्याचा फोटो phone च्या Gallery मध्ये save करतो.
  Future<void> _download() async {
    final url = widget.photos[_index].url;
    if (_saving || url == null || !url.startsWith('data:')) return;
    setState(() => _saving = true);

    var message = 'Photo saved to your gallery.';
    try {
      final allowed = await Gal.hasPermission() || await Gal.requestPermission();
      if (allowed) {
        await Gal.putImageBytes(
          UriData.parse(url).contentAsBytes(),
          name: 'school_photo_${DateTime.now().millisecondsSinceEpoch}',
        );
      } else {
        message = 'Please allow gallery permission to save photos.';
      }
    } catch (_) {
      message = 'Could not save the photo. Please try again.';
    }

    if (!mounted) return;
    setState(() => _saving = false);
    showSnack(context, message);
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final caption = widget.caption.trim();

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        centerTitle: true,
        title: Text(
          '${_index + 1} of ${widget.photos.length}',
          style: const TextStyle(fontSize: 14),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _page,
              itemCount: widget.photos.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (context, i) => InteractiveViewer(
                maxScale: 4,
                child: _PhotoImage(
                  url: widget.photos[i].url,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    [
                      if (caption.isNotEmpty) caption,
                      '${widget.date} · ${AppState.instance.teacherName}',
                    ].join('\n'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      height: 1.6,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: _saving ? null : _download,
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: Text(_saving ? 'Saving...' : 'Download'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: ParentColors.dark,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}