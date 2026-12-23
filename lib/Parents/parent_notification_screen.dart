import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'parent_home_screen.dart' show ParentColors;

/// One notification row shown on the Parent notification screen.
class ParentNotifItem {
  const ParentNotifItem(this.icon, this.text, this.tab, {String? id})
      : _id = id;

  final String? _id;

  /// ही notification ओळखण्यासाठीची key. नवीन माहिती आली की key बदलते.
  String get id => _id ?? '$tab|$text';

  final IconData icon;
  final String text;

  /// Bottom tab to open when tapped:
  /// 0 Home, 1 Photos, 2 Diary, 3 Circulars, 4 Fees
  final int tab;
}

/// वाचलेल्या / काढलेल्या notifications phone वर save करतो,
/// म्हणजे screen किंवा app पुन्हा उघडल्यावरही त्या unread होत नाहीत.
class ParentNotifStore extends ChangeNotifier {
  ParentNotifStore._();
  static final ParentNotifStore instance = ParentNotifStore._();

  static const _readKey = 'parent_notif_read';
  static const _removedKey = 'parent_notif_removed';

  final Set<String> _read = {};
  final Set<String> _removed = {};
  Future<void>? _loading;
  bool loaded = false;

  bool isRead(String id) => _read.contains(id);
  bool isRemoved(String id) => _removed.contains(id);

  /// Home वरच्या bell badge साठी.
  int unreadCount(List<ParentNotifItem> items) => !loaded
      ? 0
      : items.where((n) => !isRead(n.id) && !isRemoved(n.id)).length;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _read.addAll(prefs.getStringList(_readKey) ?? const []);
      _removed.addAll(prefs.getStringList(_removedKey) ?? const []);
    } catch (_) {
      // Storage वाचता आलं नाही तरी screen चालू राहतो.
    }
    loaded = true;
    notifyListeners();
  }

  void markRead(Iterable<String> ids) {
    _read.addAll(ids);
    _changed();
  }

  void remove(Iterable<String> ids) {
    _removed.addAll(ids);
    _changed();
  }

  void restore(Iterable<String> ids) {
    _removed.removeAll(ids.toList());
    _changed();
  }

  void _changed() {
    notifyListeners();
    _save();
  }

  Future<void> _save() async {
    // फक्त शेवटच्या 200 keys ठेवतो.
    List<String> last(Set<String> v) =>
        v.skip(v.length > 200 ? v.length - 200 : 0).toList();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_readKey, last(_read));
      await prefs.setStringList(_removedKey, last(_removed));
    } catch (_) {}
  }
}

/// Parent app · Notifications screen (opened from the bell icon on Home).
///
/// Features:
///  - साधी, phone च्या notification list सारखी रचना
///  - New / Earlier गट, unread साठी छोटा निळा dot
///  - डावीकडे swipe करून काढा (Undo सह) किंवा "Clear all"
///  - वर "mark all read" आणि "clear all" buttons
///  - Tap केल्यावर संबंधित screen उघडतो
class ParentNotificationScreen extends StatefulWidget {
  const ParentNotificationScreen({
    super.key,
    required this.items,
    required this.onOpenTab,
  });

  final List<ParentNotifItem> items;

  /// Called with the tab index after this screen is closed.
  final ValueChanged<int> onOpenTab;

  @override
  State<ParentNotificationScreen> createState() =>
      _ParentNotificationScreenState();
}

/// Notification चा प्रकार (कोणता tab उघडतो त्यावरून).
const Map<int, String> _labels = {
  1: 'Photos',
  2: 'Class diary',
  3: 'Circulars',
  4: 'Fees',
};

class _ParentNotificationScreenState extends State<ParentNotificationScreen> {
  final ParentNotifStore _store = ParentNotifStore.instance;

  @override
  void initState() {
    super.initState();
    _store.load();
  }

  // ---------- helpers ----------
  String _label(int tab) => _labels[tab] ?? 'Update';

  Iterable<int> get _alive sync* {
    for (var i = 0; i < widget.items.length; i++) {
      if (!_store.isRemoved(widget.items[i].id)) yield i;
    }
  }

  int get _unreadCount => _alive.where((i) => !_isRead(i)).length;

  bool _isRead(int i) => _store.isRead(widget.items[i].id);

  void _markAllRead() {
    _store.markRead([for (final i in _alive) widget.items[i].id]);
  }

  void _snackUndo(String text, VoidCallback undo) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(label: 'Undo', onPressed: undo),
        ),
      );
  }

  void _dismiss(int index) {
    final id = widget.items[index].id;
    _store.remove([id]);
    _snackUndo('Notification removed', () => _store.restore([id]));
  }

  void _clearAll() {
    final removed = [for (final i in _alive) widget.items[i].id];
    if (removed.isEmpty) return;
    _store.remove(removed);
    _snackUndo('Cleared ${removed.length} notifications',
            () => _store.restore(removed));
  }

  void _open(int index) {
    final n = widget.items[index];
    _store.markRead([n.id]);
    Navigator.pop(context);
    widget.onOpenTab(n.tab);
  }

  // ---------- build ----------
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _store,
      builder: (context, _) => _page(context),
    );
  }

  Widget _page(BuildContext context) {
    final all = _alive.toList();
    final fresh = all.where((i) => !_isRead(i)).toList();
    final earlier = all.where(_isRead).toList();

    return Scaffold(
      backgroundColor: ParentColors.pageBg,
      body: SafeArea(
        child: Column(
          children: [
            _header(context),
            Expanded(
              child: all.isEmpty
                  ? _empty()
                  : ListView(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
                children: [
                  if (fresh.isNotEmpty) ..._group('New', fresh, true),
                  if (earlier.isNotEmpty)
                    ..._group('Earlier', earlier, false),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- header (back arrow + title + actions) ----------
  Widget _roundBtn(IconData icon, VoidCallback? onTap, {String? tooltip}) {
    final enabled = onTap != null;
    final btn = GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Opacity(
        opacity: enabled ? 1 : .45,
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: ParentColors.border),
            boxShadow: const [
              BoxShadow(
                color: Color(0x142B8FDB),
                blurRadius: 8,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Icon(icon, size: 16, color: ParentColors.dark),
        ),
      ),
    );
    return tooltip == null ? btn : Tooltip(message: tooltip, child: btn);
  }

  Widget _header(BuildContext context) {
    final unread = _unreadCount;
    final hasAny = _alive.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      child: Row(
        children: [
          _roundBtn(
            Icons.arrow_back_ios_new_rounded,
                () => Navigator.maybePop(context),
            tooltip: 'Back',
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Notifications',
                  style: TextStyle(
                    fontSize: 19,
                    height: 1.1,
                    fontWeight: FontWeight.w900,
                    color: ParentColors.dark,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  !hasAny
                      ? 'No notifications'
                      : unread == 0
                      ? 'All read'
                      : '$unread new',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: ParentColors.muted,
                  ),
                ),
              ],
            ),
          ),
          _roundBtn(
            Icons.done_all_rounded,
            unread == 0 ? null : _markAllRead,
            tooltip: 'Mark all read',
          ),
          const SizedBox(width: 8),
          _roundBtn(
            Icons.delete_sweep_outlined,
            _alive.isEmpty ? null : _clearAll,
            tooltip: 'Clear all',
          ),
        ],
      ),
    );
  }

  // ---------- group (New / Earlier) ----------
  List<Widget> _group(String title, List<int> ids, bool unread) {
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
        child: Text(
          title,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: ParentColors.muted,
          ),
        ),
      ),
      for (final i in ids) _tile(i, unread),
    ];
  }

  // ---------- one notification ----------
  Widget _tile(int index, bool unread) {
    final n = widget.items[index];
    // प्रत्येक notification चं स्वतंत्र card.
    final radius = BorderRadius.circular(18);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Dismissible(
        key: ValueKey('notif_${n.id}'),
        direction: DismissDirection.endToStart,
        onDismissed: (_) => _dismiss(index),
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          decoration: BoxDecoration(
            color: ParentColors.danger,
            borderRadius: radius,
          ),
          child: const Icon(Icons.delete_outline_rounded,
              color: Colors.white, size: 22),
        ),
        child: Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: const BorderSide(color: ParentColors.border),
          ),
          child: InkWell(
            borderRadius: radius,
            onTap: () => _open(index),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 19,
                    backgroundColor: ParentColors.tint,
                    child: Icon(n.icon, size: 19, color: ParentColors.primary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _label(n.tab),
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: ParentColors.muted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          n.text,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.35,
                            fontWeight:
                            unread ? FontWeight.w700 : FontWeight.w500,
                            color: ParentColors.dark,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (unread)
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.only(left: 10),
                      decoration: const BoxDecoration(
                        color: ParentColors.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---------- empty state ----------
  Widget _empty() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.notifications_none_rounded,
              size: 48, color: ParentColors.muted),
          SizedBox(height: 10),
          Text('No notifications',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: ParentColors.muted)),
        ],
      ),
    );
  }
}