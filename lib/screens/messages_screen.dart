import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../widgets/page_app_bar.dart';

class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key, this.onBack});

  final VoidCallback? onBack;

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

const Color _chatPrimary = Color(0xFF2F8877);
const Color _chatDark = Color(0xFF24313D);
const Color _chatMuted = Color(0xFF7B8794);

String _parentNameOf(ChildInfo s) =>
    s.parentName.isNotEmpty ? s.parentName : 'Parent of ${s.name}';

/// Confirm करून पूर्ण chat (सगळे messages + thread) दोघांसाठी delete करतो.
/// true = delete झाला.
Future<bool> _deleteChat(
    BuildContext context, String studentId, String name) async {
  final messenger = ScaffoldMessenger.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete chat?',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      content: Text(
        'All messages with $name will be deleted for you and the parent. '
            'This cannot be undone.',
        style: const TextStyle(fontSize: 13),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Delete', style: TextStyle(color: Colors.red)),
        ),
      ],
    ),
  );
  if (ok != true) return false;

  try {
    final db = FirebaseFirestore.instance;
    final thread = db.collection('threads').doc(studentId);
    // एका batch मध्ये जास्तीत जास्त 500 deletes, म्हणून टप्प्याटप्प्याने.
    while (true) {
      final page = await thread.collection('messages').limit(400).get();
      if (page.docs.isEmpty) break;
      final batch = db.batch();
      for (final d in page.docs) {
        batch.delete(d.reference);
      }
      await batch.commit();
    }
    await thread.delete();
    messenger.showSnackBar(const SnackBar(content: Text('Chat deleted')));
    return true;
  } catch (e) {
    messenger
        .showSnackBar(SnackBar(content: Text('Could not delete chat: $e')));
    return false;
  }
}

/// Avatar + नाव + शेवटचा message, chat app सारखी एक ओळ.
Widget _chatRow({
  required String name,
  required String subtitle,
  required VoidCallback onTap,
  VoidCallback? onLongPress,
  String time = '',
  int unread = 0,
}) {
  final initials = name
      .split(' ')
      .where((p) => p.isNotEmpty)
      .map((p) => p[0])
      .take(2)
      .join()
      .toUpperCase();

  return ListTile(
    onTap: onTap,
    onLongPress: onLongPress,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
    leading: CircleAvatar(
      radius: 25,
      backgroundColor: const Color(0xFFDDF2EC),
      child: Text(
        initials,
        style: const TextStyle(
            color: _chatDark, fontSize: 12, fontWeight: FontWeight.w800),
      ),
    ),
    title: Row(
      children: [
        Expanded(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: _chatDark, fontSize: 13, fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          time,
          style: TextStyle(
              color: unread > 0 ? _chatPrimary : _chatMuted, fontSize: 9.5),
        ),
      ],
    ),
    subtitle: Row(
      children: [
        Expanded(
          child: Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: unread > 0 ? _chatDark : _chatMuted,
              fontSize: 11,
              fontWeight: unread > 0 ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ),
        // Unread messages ची लहान संख्या, उजव्या बाजूला.
        if (unread > 0)
          Container(
            margin: const EdgeInsets.only(left: 8),
            constraints: const BoxConstraints(minWidth: 18),
            height: 18,
            padding: const EdgeInsets.symmetric(horizontal: 5),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _chatPrimary,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(
              unread > 99 ? '99+' : '$unread',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
      ],
    ),
  );
}

InputDecoration _searchBox(String hint) => InputDecoration(
  hintText: hint,
  hintStyle: const TextStyle(fontSize: 12, color: _chatMuted),
  prefixIcon: const Icon(Icons.search_rounded, color: _chatMuted),
  filled: true,
  fillColor: const Color(0xFFF0F3F2),
  contentPadding: const EdgeInsets.symmetric(vertical: 10),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(28),
    borderSide: BorderSide.none,
  ),
);

void _openChat(BuildContext context, ChildInfo s) {
  // unread असेल तरच mark करा; नवीन chat मध्ये अजून thread नसतो.
  if ((AppState.instance.metaFor(s.id)?.teacherUnread ?? 0) > 0) {
    AppState.instance.markThreadRead(s.id);
  }
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => ChatScreen(
        studentId: s.id,
        parentName: _parentNameOf(s),
        childLabel: 'Parent of ${s.name}',
      ),
    ),
  );
}

class _MessagesScreenState extends State<MessagesScreen> {
  String _query = '';

  // ज्या मुलांचे जुने chat एकदा तपासून झाले आहेत.
  final Set<String> _checked = {};

  /// Messages आहेत पण thread summary नाही (किंवा जुन्या class ची आहे),
  /// म्हणून list मध्ये न दिसणारे chats परत आणतो.
  Future<void> _restoreMissingChats(AppState app) async {
    if (app.classId.isEmpty) return;
    final missing = app.students
        .where((s) =>
    (app.metaFor(s.id)?.lastText ?? '').isEmpty && _checked.add(s.id))
        .toList();

    for (final s in missing) {
      try {
        final thread =
        FirebaseFirestore.instance.collection('threads').doc(s.id);
        final last = await thread
            .collection('messages')
            .orderBy('at', descending: true)
            .limit(1)
            .get();
        if (last.docs.isEmpty) continue;

        final m = last.docs.first.data();
        await thread.set({
          'classId': app.classId,
          'studentName': s.name,
          'parentName': s.parentName,
          'lastText': m['text'] ?? '',
          'lastAt': m['at'],
        }, SetOptions(merge: true));
      } catch (e) {
        _checked.remove(s.id); // पुढच्या वेळी पुन्हा प्रयत्न
        debugPrint('Chat restore failed for ${s.id}: $e');
      }
    }
  }

  /// "New chat": वर्गातील कोणत्याही parent ला पहिला message पाठवण्यासाठी.
  void _newChat() {
    var query = '';
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => StatefulBuilder(
          builder: (context, setPage) {
            final list = AppState.instance.students.where((s) =>
                '${_parentNameOf(s)} ${s.name}'.toLowerCase().contains(query));
            return Scaffold(
              backgroundColor: Colors.white,
              appBar: buildPageAppBar(
                title: 'New chat',
                subtitle: 'Select a parent',
                onBack: () => Navigator.pop(context),
              ),
              body: ListView(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      style: const TextStyle(fontSize: 12),
                      decoration: _searchBox('Search parent or child'),
                      onChanged: (v) =>
                          setPage(() => query = v.trim().toLowerCase()),
                    ),
                  ),
                  for (final s in list)
                    _chatRow(
                      name: _parentNameOf(s),
                      subtitle: 'Parent of ${s.name}',
                      onTap: () => _openChat(context, s),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  String _when(DateTime? at) {
    if (at == null) return '';
    final days = DateUtils.dateOnly(DateTime.now())
        .difference(DateUtils.dateOnly(at))
        .inDays;
    if (days == 0) return AppState.timeLabel(at);
    if (days == 1) return 'Yesterday';
    return '${at.day}/${at.month}/${at.year}';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppState.instance,
      builder: (context, _) {
        final app = AppState.instance;
        final students = {for (final s in app.students) s.id: s};
        _restoreMissingChats(app);

        // फक्त ज्यांच्याशी message झाले आहेत; नवीन message सर्वात वर.
        final chats = app.threadList.where((m) {
          final s = students[m.studentId];
          if (s == null) return false;
          return '${_parentNameOf(s)} ${s.name} ${m.lastText}'
              .toLowerCase()
              .contains(_query);
        }).toList();

        return Scaffold(
          backgroundColor: Colors.white,
          appBar: buildPageAppBar(
            title: 'Messages',
            subtitle: 'Parents of ${app.className}',
            onBack: widget.onBack,
          ),
          floatingActionButton: FloatingActionButton(
            heroTag: 'newChat',
            backgroundColor: _chatPrimary,
            tooltip: 'New chat',
            onPressed: _newChat,
            child: const Icon(Icons.add_comment_rounded, color: Colors.white),
          ),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 90),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                child: TextField(
                  style: const TextStyle(fontSize: 12),
                  decoration: _searchBox('Search'),
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                ),
              ),
              if (chats.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Text(
                    'No chats to show.\nTap the button below to start a new chat.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _chatMuted, fontSize: 11),
                  ),
                ),
              for (final m in chats) ...[
                _chatRow(
                  name: _parentNameOf(students[m.studentId]!),
                  subtitle: m.lastText,
                  time: _when(m.lastAt),
                  unread: m.teacherUnread,
                  onTap: () => _openChat(context, students[m.studentId]!),
                  onLongPress: () => _deleteChat(context, m.studentId,
                      _parentNameOf(students[m.studentId]!)),
                ),
                const Divider(
                    height: 1,
                    indent: 82,
                    endIndent: 16,
                    color: Color(0xFFECEFEE)),
              ],
            ],
          ),
        );
      },
    );
  }
}


class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.studentId,
    required this.parentName,
    this.childLabel = '',
  });

  final String studentId; // thread key
  final String parentName;
  final String childLabel;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  static const Color _primary = Color(0xFF2F8877);
  static const Color _dark = Color(0xFF24313D);
  static const Color _muted = Color(0xFF7B8794);

  final TextEditingController _controller =
  TextEditingController();

  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // नवीन message आला की unread 0 होतो आणि list खाली जाते.
    AppState.instance.addListener(_onStateChange);
    _scrollToBottom();
  }

  int _seen = 0;

  // chat उघडी असताना नवीन parent message आला तर तो लगेच "read" होतो.
  void _onStateChange() {
    final n = AppState.instance.thread(widget.studentId).length;
    if (n != _seen) {
      _seen = n;
      // chat delete झाल्यावर (n = 0) रिकामा thread पुन्हा बनवू नये.
      if (n == 0) return;
      AppState.instance.markThreadRead(widget.studentId);
      _scrollToBottom();
    }
  }

  @override
  void dispose() {
    AppState.instance.removeListener(_onStateChange);
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    AppState.instance.sendMessage(widget.studentId, text, fromTeacher: true);
    _controller.clear();
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;

      _scroll.animateTo(
        0, // reverse list: 0 म्हणजे सर्वात खाली
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7F8), // Home screen सारखा background
      appBar: buildPageAppBar(
        title: widget.parentName,
        subtitle: widget.childLabel.isEmpty ? null : widget.childLabel,
        onBack: () => Navigator.pop(context),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: _muted),
            onSelected: (_) async {
              final deleted = await _deleteChat(
                  context, widget.studentId, widget.parentName);
              if (deleted && context.mounted) Navigator.pop(context);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'delete', child: Text('Delete chat')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: AnimatedBuilder(
              animation: AppState.instance,
              builder: (context, _) {
                final messages = AppState.instance.thread(widget.studentId);
                // reverse: नवीन message नेहमी खाली, input जवळ.
                // messages कमी असतील तर वर (नावाखाली) दिसतात;
                // जास्त झाले की नवीन message खाली दिसून list scroll होते.
                return Align(
                  alignment: Alignment.topCenter,
                  child: ListView.builder(
                    shrinkWrap: true,
                    controller: _scroll,
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final i = messages.length - 1 - index;
                      final m = messages[i];
                      final at = m.at ?? DateTime.now();
                      final newDay = i == 0 ||
                          !DateUtils.isSameDay(at, messages[i - 1].at);
                      return Column(
                        children: [
                          if (newDay) _dateChip(at),
                          _messageBubble(m),
                        ],
                      );
                    },
                  ),
                );
              },
            ),
          ),
          _composer(),
        ],
      ),
    );
  }

  Widget _dateChip(DateTime at) {
    final days = DateUtils.dateOnly(DateTime.now())
        .difference(DateUtils.dateOnly(at))
        .inDays;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        days == 0
            ? 'Today'
            : days == 1
            ? 'Yesterday'
            : '${at.day}/${at.month}/${at.year}',
        style: const TextStyle(color: _muted, fontSize: 12),
      ),
    );
  }

  Widget _messageBubble(ChatMessage message) {
    final mine = message.fromTeacher;
    const r = Radius.circular(12);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.fromLTRB(10, 7, 8, 5),
        decoration: BoxDecoration(
          color: mine ? const Color(0xFFD9FDD3) : Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: mine ? r : Radius.zero,
            topRight: mine ? Radius.zero : r,
            bottomLeft: r,
            bottomRight: r,
          ),
        ),
        // लहान message असेल तर वेळ त्याच ओळीत बसते.
        child: Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 8,
          children: [
            Text(
              message.text,
              style: const TextStyle(color: _dark, fontSize: 15, height: 1.35),
            ),
            Text(
              message.time,
              style: const TextStyle(color: _muted, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _composer() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                minLines: 1,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                style: const TextStyle(fontSize: 15),
                decoration: InputDecoration(
                  hintText: 'Message',
                  hintStyle: const TextStyle(color: _muted, fontSize: 15),
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            IconButton.filled(
              onPressed: _send,
              style: IconButton.styleFrom(
                backgroundColor: _primary,
                foregroundColor: Colors.white,
                fixedSize: const Size(46, 46),
              ),
              icon: const Icon(Icons.send_rounded, size: 20),
            ),
          ],
        ),
      ),
    );
  }
}