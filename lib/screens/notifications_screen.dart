import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../widgets/app_card.dart';
import '../widgets/page_app_bar.dart';
import 'leave_requests_screen.dart';
import 'messages_screen.dart';

/// Teacher साठी सगळ्या notifications एकाच ठिकाणी:
/// parent messages, leave requests, circulars आणि पुढील events.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, required this.onNavigate});

  /// Bottom tab उघडण्यासाठी (4 = Circulars).
  final ValueChanged<int> onNavigate;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final _pendingLeaves =
  teacherLeavesRef().where('status', isEqualTo: 'pending').snapshots();

  void _openChat(String studentId, String parentName, String childName) {
    AppState.instance.markThreadRead(studentId);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatScreen(
          studentId: studentId,
          parentName: parentName,
          childLabel: 'Parent of $childName',
        ),
      ),
    );
  }

  void _openCirculars() {
    Navigator.of(context).pop();
    widget.onNavigate(4);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7F8),
      appBar: buildPageAppBar(
        title: 'Notifications',
        subtitle: AppState.instance.className,
        onBack: () => Navigator.of(context).pop(),
      ),
      body: StreamBuilder(
        stream: _pendingLeaves,
        builder: (context, leaveSnap) => AnimatedBuilder(
          animation: AppState.instance,
          builder: (context, _) {
            final app = AppState.instance;
            final today = DateUtils.dateOnly(DateTime.now());

            final messages =
            app.threadList.where((m) => m.teacherUnread > 0).toList();
            final leaves = leaveSnap.data?.docs ?? [];
            // मागच्या 30 दिवसांतील circulars.
            final circulars = app.visibleCirculars
                .where((c) => DateTime.now().difference(c.sentAt).inDays <= 30)
                .toList();
            final events = app.events
                .where((e) => !e.date.isBefore(today))
                .toList()
              ..sort((a, b) => a.date.compareTo(b.date));

            final children = <Widget>[
              if (leaveSnap.hasError)
                const _Heading('Could not load leave requests.'),
              if (messages.isNotEmpty) const _Heading('New messages'),
              for (final m in messages)
                _item(
                  icon: Icons.chat_bubble_rounded,
                  color: const Color(0xFFCA6B91),
                  title: m.parentName.isEmpty
                      ? 'Parent of ${m.studentName}'
                      : m.parentName,
                  body: m.lastText,
                  time: _when(m.lastAt),
                  count: m.teacherUnread,
                  onTap: () => _openChat(
                    m.studentId,
                    m.parentName.isEmpty
                        ? 'Parent of ${m.studentName}'
                        : m.parentName,
                    m.studentName,
                  ),
                ),
              if (leaves.isNotEmpty) const _Heading('Leave requests'),
              for (final d in leaves)
                _item(
                  icon: Icons.event_busy_rounded,
                  color: const Color(0xFFD18B37),
                  title:
                  '${d.data()['studentName'] ?? 'Student'} applied for leave',
                  body: '${d.data()['reason'] ?? ''}',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const LeaveRequestsScreen(),
                    ),
                  ),
                ),
              if (circulars.isNotEmpty) const _Heading('Circulars'),
              for (final c in circulars)
                _item(
                  icon: Icons.campaign_rounded,
                  color: const Color(0xFF2F8877),
                  title: c.title,
                  body: c.message,
                  time: _when(c.sentAt),
                  onTap: _openCirculars,
                ),
              if (events.isNotEmpty) const _Heading('Upcoming events'),
              for (final e in events)
                _item(
                  icon: Icons.event_rounded,
                  color: const Color(0xFF7761C5),
                  title: e.title,
                  body: e.note.isEmpty ? e.category : e.note,
                  time: AppState.dateLabel(e.date),
                ),
            ];

            if (children.isEmpty) {
              if (!leaveSnap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              return const Center(
                child: Text(
                  'No notifications right now.',
                  style: TextStyle(fontSize: 13, color: Color(0xFF7B8794)),
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
              children: children,
            );
          },
        ),
      ),
    );
  }

  String _when(DateTime? at) {
    if (at == null) return '';
    return DateUtils.isSameDay(at, DateTime.now())
        ? AppState.timeLabel(at)
        : AppState.dateLabel(at);
  }

  Widget _item({
    required IconData icon,
    required Color color,
    required String title,
    required String body,
    String time = '',
    int count = 0,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AppCard(
        padding: const EdgeInsets.all(12),
        margin: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: color.withValues(alpha: 0.14),
              child: Icon(icon, size: 18, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF24313D),
                    ),
                  ),
                  if (body.isNotEmpty)
                    Text(
                      body,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF7B8794),
                      ),
                    ),
                  if (time.isNotEmpty)
                    Text(
                      time,
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xFF7B8794),
                      ),
                    ),
                ],
              ),
            ),
            if (count > 0) ...[
              const SizedBox(width: 8),
              Badge(label: Text('$count')),
            ],
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 10, 2, 8),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w800,
        color: Color(0xFF183B45),
      ),
    ),
  );
}