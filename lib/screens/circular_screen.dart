import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/page_app_bar.dart';

/// Teacher: Admin ने पाठवलेले circulars आणि events फक्त पाहण्यासाठी.
/// इथून काहीही पाठवता, बदलता किंवा delete करता येत नाही.
class CircularScreen extends StatelessWidget {
  const CircularScreen({super.key, this.onBack});

  final VoidCallback? onBack;

  static const Color _primary = Color(0xFF2F8877);
  static const Color _dark = Color(0xFF24313D);
  static const Color _muted = Color(0xFF7B8794);
  static const Color _danger = Color(0xFFE5484D);

  static IconData _icon(String category) {
    switch (category) {
      case 'Holiday':
        return Icons.beach_access_rounded;
      case 'Meeting':
        return Icons.groups_rounded;
      case 'Event':
        return Icons.event_rounded;
      case 'Celebration':
        return Icons.celebration_rounded;
      default:
        return Icons.campaign_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: const Color(0xFFF4F7F8), // Home screen सारखा
        appBar: buildPageAppBar(
          title: 'Circulars',
          subtitle: 'From School Admin',
          onBack: onBack,
        ),
        body: Column(
          children: [
            // tabs header चाच भाग दिसावेत म्हणून cream रंग.
            const ColoredBox(
              color: AppColors.background,
              child: TabBar(
                labelColor: _primary,
                unselectedLabelColor: _muted,
                indicatorColor: _primary,
                tabs: [Tab(text: 'Circulars'), Tab(text: 'Events')],
              ),
            ),
            Expanded(
              child: AnimatedBuilder(
                animation: AppState.instance,
                builder: (context, _) => TabBarView(
                  children: [
                    _circulars(context),
                    _events(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------- Circulars ----------------
  Widget _circulars(BuildContext context) {
    final list = AppState.instance.visibleCirculars;
    if (list.isEmpty) return _empty('No circulars yet.');

    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: list.length,
      itemBuilder: (context, i) {
        final c = list[i];
        final date = c.eventDate == null
            ? ''
            : ' · For ${AppState.shortDate(c.eventDate!)}';
        return _tile(
          icon: _icon(c.category),
          title: c.title,
          subtitle: c.message,
          footer: '${c.category}$date · Sent ${AppState.shortDate(c.sentAt)}',
          important: c.important,
          onTap: () => _open(context, c),
        );
      },
    );
  }

  void _open(BuildContext context, CircularRecord c) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: _dark,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${c.category} · ${AppState.dateLabel(c.sentAt)}, '
                      '${AppState.timeLabel(c.sentAt)}\nSent to ${c.audience}',
                  style: const TextStyle(
                      fontSize: 12, color: _muted, height: 1.5),
                ),
                const SizedBox(height: 14),
                Text(
                  c.message,
                  style: const TextStyle(
                      fontSize: 14, color: _dark, height: 1.5),
                ),
                if (c.eventDate != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    'Event date: ${AppState.dateLabel(c.eventDate!)}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: _primary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------- Events ----------------
  Widget _events() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final all = AppState.instance.events;
    final upcoming = all.where((e) => !e.date.isBefore(today)).toList();
    final past =
    all.where((e) => e.date.isBefore(today)).toList().reversed.toList();

    if (all.isEmpty) return _empty('No events yet.');

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (upcoming.isNotEmpty) _heading('Upcoming'),
        for (final e in upcoming) _eventTile(e),
        if (past.isNotEmpty) _heading('Past'),
        for (final e in past) _eventTile(e),
      ],
    );
  }

  Widget _eventTile(SchoolEvent e) => _tile(
    icon: _icon(e.category),
    title: e.title,
    subtitle: e.note,
    footer: '${e.category} · ${AppState.dateLabel(e.date)}',
  );

  // ---------------- common ----------------
  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w800,
        color: _dark,
      ),
    ),
  );

  Widget _empty(String text) => Center(
    child: Text(text, style: const TextStyle(color: _muted, fontSize: 13)),
  );

  Widget _tile({
    required IconData icon,
    required String title,
    required String subtitle,
    required String footer,
    bool important = false,
    VoidCallback? onTap,
  }) {
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: important ? _danger : const Color(0xFFE5E9EC),
        ),
      ),
      child: ListTile(
        onTap: onTap,
        contentPadding:
        const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: CircleAvatar(
          backgroundColor: const Color(0xFFE3F2EE),
          child: Icon(icon, color: _primary, size: 20),
        ),
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: _dark,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (subtitle.isNotEmpty)
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: _muted),
              ),
            const SizedBox(height: 4),
            Text(
              footer,
              style: const TextStyle(fontSize: 11, color: _primary),
            ),
          ],
        ),
      ),
    );
  }
}