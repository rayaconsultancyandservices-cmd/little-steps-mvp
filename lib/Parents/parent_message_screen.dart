import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/app_state.dart';
import '../widgets/parent_widgets.dart';
import 'parent_home_screen.dart' show ParentColors;

/// P7 · Message Teacher
/// Teacher app च्या ChatScreen शी एकच thread share करतो (AppState.thread).
///
/// Features:
///  - साधा chat header (back arrow + teacher चं नाव)
///  - तारखेप्रमाणे Today / Yesterday / तारीख
///  - एकामागून एक आलेले messages group होतात
///  - Ticks: करडा = पाठवला, निळा = teacher ने वाचला
///  - Long-press करून message copy
///  - Quick replies, "Jump to latest" button
class ParentMessageScreen extends StatefulWidget {
  const ParentMessageScreen({super.key, this.onBack});

  /// Back arrow action. By default it closes this screen.
  final VoidCallback? onBack;

  @override
  State<ParentMessageScreen> createState() => _ParentMessageScreenState();
}

class _ParentMessageScreenState extends State<ParentMessageScreen> {
  // मुलाचं खरं नाव वापरतो (dummy 'Aarav' काढला).
  List<String> get _quickReplies {
    final n = AppState.instance.child.firstName;
    return [
      'Thank you ma’am!',
      'Please call me when free',
      'Running late for pickup',
      'Is there any homework today?',
      if (n.isNotEmpty) '$n will be absent tomorrow',
    ];
  }

  final _controller = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();

  bool _showJump = false;

  /// Teacher ने अजून न वाचलेले आपले messages (tick च्या रंगासाठी).
  /// null = अजून माहिती नाही.
  int? _teacherUnread;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _threadSub;

  String get _key => AppState.instance.child.parentName;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
    _scroll.addListener(_onScroll);
    _watchThread();
  }

  @override
  void dispose() {
    _threadSub?.cancel();
    _controller.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  // ---------- helpers ----------
  void _watchThread() {
    final id = AppState.instance.child.id;
    if (id.isEmpty) return;
    _threadSub = FirebaseFirestore.instance
        .collection('threads')
        .doc(id)
        .snapshots()
        .listen((d) {
      final data = d.data();
      if (!mounted) return;
      // Teacher ने chat delete केला: जुने tick status विसरतो.
      if (data == null) {
        setState(() => _teacherUnread = null);
        return;
      }
      setState(() {
        _teacherUnread = (data['teacherUnread'] as num?)?.toInt() ?? 0;
      });
      // Chat उघडा आहे, म्हणजे teacher चे messages वाचले.
      if (((data['parentUnread'] as num?) ?? 0) > 0) {
        AppState.instance.markThreadRead(_key).catchError((_) {});
      }
    }, onError: (_) {});
  }

  // List उलटी (reverse) आहे, म्हणून offset 0 म्हणजे सगळ्यात खाली.
  void _onScroll() {
    if (!_scroll.hasClients) return;
    final away = _scroll.offset > 160;
    if (away != _showJump) setState(() => _showJump = away);
  }

  void _toBottom() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    _controller.clear();
    _toBottom();
    try {
      await AppState.instance.sendMessage(_key, text, fromTeacher: false);
    } catch (_) {
      if (!mounted) return;
      if (_controller.text.isEmpty) _controller.text = text;
      showSnack(context, 'Message not sent. Please try again.');
    }
  }

  void _useQuickReply(String text) {
    _controller.text = text;
    _controller.selection = TextSelection.collapsed(offset: text.length);
    _focus.requestFocus();
  }

  Future<void> _copyMessage(ChatMessage m) async {
    await Clipboard.setData(ClipboardData(text: m.text));
    if (mounted) showSnack(context, 'Message copied');
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _dayText(DateTime d) {
    final now = DateTime.now();
    if (_sameDay(d, now)) return 'Today';
    if (_sameDay(d, DateTime(now.year, now.month, now.day - 1))) {
      return 'Yesterday';
    }
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final year = d.year == now.year ? '' : ' ${d.year}';
    return '${d.day} ${months[d.month - 1]}$year';
  }

  // ---------- build ----------
  @override
  Widget build(BuildContext context) {
    final s = AppState.instance;
    final hasText = _controller.text.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: ParentColors.pageBg,
      body: SafeArea(
        bottom: false,
        child: AnimatedBuilder(
          animation: s,
          builder: (context, _) => Column(
            children: [
              _header(s),
              Expanded(child: _messages(s)),
              if (!hasText) _quickReplyRow(),
              _inputBar(hasText),
            ],
          ),
        ),
      ),
    );
  }

  Widget _messages(AppState s) {
    final msgs = s.thread(_key);
    if (msgs.isEmpty) return _emptyState(s);

    // कोणते parent messages teacher ने वाचले ते ठरवतो.
    final read = <int>{};
    var unread = _teacherUnread;
    if (unread != null) {
      for (var i = msgs.length - 1; i >= 0; i--) {
        if (msgs[i].fromTeacher) continue;
        if (unread! > 0) {
          unread--;
        } else {
          read.add(i);
        }
      }
    }

    return Stack(
      children: [
        ListView.builder(
          controller: _scroll,
          reverse: true,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          itemCount: msgs.length,
          itemBuilder: (_, index) {
            final i = msgs.length - 1 - index;
            final m = msgs[i];
            final at = m.at ?? DateTime.now();
            final prev = i > 0 ? msgs[i - 1] : null;
            final newDay =
                prev == null || !_sameDay(prev.at ?? DateTime.now(), at);
            final firstInGroup =
                newDay || prev?.fromTeacher != m.fromTeacher;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (newDay) _dayLabel(_dayText(at)),
                _bubble(m, firstInGroup: firstInGroup, read: read.contains(i)),
              ],
            );
          },
        ),
        if (_showJump)
          Positioned(
            right: 14,
            bottom: 10,
            child: FloatingActionButton.small(
              heroTag: null,
              onPressed: _toBottom,
              backgroundColor: Colors.white,
              foregroundColor: ParentColors.primary,
              child: const Icon(Icons.keyboard_arrow_down_rounded),
            ),
          ),
      ],
    );
  }

  // ---------- header (back arrow + teacher) ----------
  Widget _header(AppState s) {
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 6, 16, 6),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: ParentColors.border)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: widget.onBack ?? () => Navigator.maybePop(context),
            icon: const Icon(Icons.arrow_back_ios_new_rounded,
                size: 19, color: ParentColors.dark),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.teacherName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: ParentColors.dark,
                  ),
                ),
                Text(
                  'Class teacher · ${s.className}',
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

  // ---------- messages ----------
  Widget _dayLabel(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: ParentColors.border),
          ),
          child: Text(text,
              style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: ParentColors.muted)),
        ),
      ),
    );
  }

  Widget _emptyState(AppState s) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: const BoxDecoration(
                color: ParentColors.tintStrong,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.chat_bubble_outline_rounded,
                  size: 32, color: ParentColors.primary),
            ),
            const SizedBox(height: 14),
            const Text('No messages yet',
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: ParentColors.dark)),
            const SizedBox(height: 4),
            Text('Say hello to ${s.teacherName}.',
                textAlign: TextAlign.center,
                style:
                const TextStyle(fontSize: 12.5, color: ParentColors.muted)),
          ],
        ),
      ),
    );
  }

  /// Parent चे message उजवीकडे (निळे), teacher चे डावीकडे (पांढरे).
  Widget _bubble(ChatMessage m,
      {required bool firstInGroup, required bool read}) {
    final mine = !m.fromTeacher;
    const r = Radius.circular(14);
    const tail = Radius.circular(3);
    final sub = mine ? const Color(0xFFE3F1FC) : ParentColors.muted;

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: () => _copyMessage(m),
        child: Container(
          margin: EdgeInsets.only(top: firstInGroup ? 8 : 2),
          constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.78),
          padding: const EdgeInsets.fromLTRB(12, 8, 10, 6),
          decoration: BoxDecoration(
            color: mine ? ParentColors.primary : Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: !mine && firstInGroup ? tail : r,
              topRight: mine && firstInGroup ? tail : r,
              bottomLeft: r,
              bottomRight: r,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x1414375A),
                blurRadius: 3,
                offset: Offset(0, 1),
              ),
            ],
          ),
          // छोट्या message ला वेळ त्याच ओळीत, मोठ्याला खाली उजवीकडे.
          child: Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 8,
            runSpacing: 2,
            children: [
              Text(m.text,
                  style: TextStyle(
                      fontSize: 14.5,
                      height: 1.35,
                      color: mine ? Colors.white : ParentColors.dark)),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(m.time, style: TextStyle(fontSize: 10, color: sub)),
                  if (mine) ...[
                    const SizedBox(width: 3),
                    Icon(
                      read ? Icons.done_all_rounded : Icons.done_rounded,
                      size: 14,
                      color: read ? const Color(0xFF9FF0FF) : sub,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------- quick replies ----------
  Widget _quickReplyRow() {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        itemCount: _quickReplies.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final t = _quickReplies[i];
          return GestureDetector(
            onTap: () => _useQuickReply(t),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: ParentColors.border),
              ),
              child: Text(t,
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: ParentColors.primary)),
            ),
          );
        },
      ),
    );
  }

  // ---------- input ----------
  Widget _inputBar(bool hasText) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: ParentColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: ParentColors.pageBg,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: ParentColors.border),
                  ),
                  child: TextField(
                    controller: _controller,
                    focusNode: _focus,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 500,
                    textCapitalization: TextCapitalization.sentences,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    style: const TextStyle(
                        fontSize: 14, color: ParentColors.dark),
                    decoration: const InputDecoration(
                      hintText: 'Type a message...',
                      hintStyle:
                      TextStyle(fontSize: 14, color: ParentColors.muted),
                      counterText: '',
                      filled: false,
                      isDense: true,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),

              ),

              const SizedBox(width: 8),
              GestureDetector(
                onTap: hasText ? _send : null,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: hasText ? ParentColors.primary : ParentColors.tintStrong,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.send_rounded,
                      size: 19,
                      color: hasText ? Colors.white : ParentColors.muted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}