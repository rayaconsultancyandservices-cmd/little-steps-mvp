import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../state/app_state.dart';
import '../widgets/page_app_bar.dart';

/// Teacher app · Circulars (READ ONLY)
///
/// Circulars फक्त Admin पाठवतो / बदलतो / काढतो. Teacher इथे फक्त
/// Admin ने पाठवलेले circulars वाचू शकते (Firestore rules नुसार).
/// - Send / Edit / Delete / Draft / Reuse सगळं काढलं आहे.
/// - Filter (All / Important / Action) + details sheet.
/// - Attachment असेल तर "Open" दाबून उघडता येतो.
class CircularScreen extends StatefulWidget {
  const CircularScreen({super.key, this.onBack});

  final VoidCallback? onBack;

  @override
  State<CircularScreen> createState() => _CircularScreenState();
}

enum _Filter { all, important, action }

class _CircularScreenState extends State<CircularScreen> {
  static const Color _primary = Color(0xFF2F8877);
  static const Color _dark = Color(0xFF24313D);
  static const Color _muted = Color(0xFF7B8794);
  static const Color _danger = Color(0xFFE5484D);
  static const Color _purple = Color(0xFF8066C8);

  static const Map<String, IconData> _categoryIcons = {
    'Notice': Icons.campaign_rounded,
    'Holiday': Icons.beach_access_rounded,
    'Meeting': Icons.groups_rounded,
    'Event': Icons.event_rounded,
    'Celebration': Icons.celebration_rounded,
  };

  static const Map<String, Color> _categoryColors = {
    'Notice': Color(0xFF4786C7),
    'Holiday': Color(0xFFE39A3A),
    'Meeting': Color(0xFF8066C8),
    'Event': Color(0xFF2F8877),
    'Celebration': Color(0xFFE47778),
  };

  _Filter _filter = _Filter.all;

  void _showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  // ---------------------------------------------------------------
  // DATA
  // ---------------------------------------------------------------
  List<CircularRecord> _filtered(List<CircularRecord> all) {
    return [
      for (final c in all)
        if (_filter == _Filter.all ||
            (_filter == _Filter.important && c.important) ||
            (_filter == _Filter.action && c.needsAck))
          c,
    ];
  }

  Future<void> _openAttachment(CircularRecord c) async {
    final url = c.attachmentUrl;
    if (url == null || url.isEmpty) {
      _showMessage('The school has not uploaded this file yet.');
      return;
    }
    try {
      final ok =
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!ok && mounted) _showMessage('Could not open the attachment.');
    } catch (_) {
      if (mounted) _showMessage('Could not open the attachment.');
    }
  }

  // ---------------------------------------------------------------
  // DETAILS SHEET
  // ---------------------------------------------------------------
  void _openDetails(CircularRecord c) {
    final s = AppState.instance;
    final total = s.students.length;
    final read = c.readBy.length;
    final acked = c.ackedBy.length;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.7,
          minChildSize: 0.4,
          maxChildSize: 0.92,
          expand: false,
          builder: (_, controller) {
            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SafeArea(
                top: false,
                child: ListView(
                  controller: controller,
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
                  children: [
                    Center(
                      child: Container(
                        height: 4,
                        width: 40,
                        decoration: BoxDecoration(
                          color: const Color(0xFFDDE5E1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        _categoryBadge(c.category),
                        if (c.important) ...[
                          const SizedBox(width: 7),
                          _pill('Important', _danger),
                        ],
                        if (c.needsAck) ...[
                          const SizedBox(width: 7),
                          _pill('Acknowledgement', _purple),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      c.title,
                      style: const TextStyle(
                        color: _dark,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F8F6),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        c.message.isEmpty ? 'No additional message.' : c.message,
                        style: const TextStyle(
                          color: _dark,
                          fontSize: 13,
                          height: 1.55,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _info(Icons.groups_outlined, 'Audience',
                        c.audience.isEmpty ? 'Your class' : c.audience),
                    const SizedBox(height: 9),
                    _info(Icons.schedule_rounded, 'Sent',
                        '${AppState.dateLabel(c.sentAt)} · ${AppState.timeLabel(c.sentAt)}'),
                    if (c.eventDate != null) ...[
                      const SizedBox(height: 9),
                      _info(Icons.calendar_month_rounded, 'Date',
                          AppState.dateLabel(c.eventDate!)),
                    ],
                    const SizedBox(height: 9),
                    _info(Icons.visibility_outlined, 'Read by parents',
                        '$read of $total families'),
                    if (c.needsAck) ...[
                      const SizedBox(height: 9),
                      _info(Icons.fact_check_outlined, 'Acknowledged',
                          '$acked of $total families'),
                    ],
                    if (c.attachment != null) ...[
                      const SizedBox(height: 9),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE7EEEA)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.attach_file_rounded,
                                size: 18, color: _primary),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                c.attachment!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: _dark,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => _openAttachment(c),
                              child: const Text(
                                'Open',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ---------------------------------------------------------------
  // BUILD
  // ---------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F8F6),
      appBar: buildPageAppBar(
        title: 'Circulars',
        subtitle: 'Sent by the school admin',
        onBack: widget.onBack,
      ),
      body: AnimatedBuilder(
        animation: AppState.instance,
        builder: (context, _) {
          // visibleCirculars = Admin ने पाठवलेले (scheduled भविष्यातले वगळून), नवीन आधी.
          final all = AppState.instance.visibleCirculars;
          final list = _filtered(all);

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              _filterChips(all),
              const SizedBox(height: 12),
              if (list.isEmpty)
                _empty(all.isEmpty)
              else
                for (final c in list) _card(c),
            ],
          );
        },
      ),
    );
  }

  Widget _filterChips(List<CircularRecord> all) {
    final important = all.where((c) => c.important).length;
    final action = all.where((c) => c.needsAck).length;

    Widget chip(String label, _Filter f) {
      final selected = _filter == f;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) => setState(() => _filter = f),
          selectedColor: _primary,
          backgroundColor: Colors.white,
          side: BorderSide(
            color: selected ? _primary : const Color(0xFFE7EEEA),
          ),
          labelStyle: TextStyle(
            color: selected ? Colors.white : _dark,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
          showCheckmark: false,
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          chip('All (${all.length})', _Filter.all),
          chip('Important ($important)', _Filter.important),
          chip('Action ($action)', _Filter.action),
        ],
      ),
    );
  }

  Widget _card(CircularRecord c) {
    final color = _categoryColors[c.category] ?? _primary;
    final icon = _categoryIcons[c.category] ?? Icons.description;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: const Color(0xFFE7EEEA)),
      ),
      child: InkWell(
        onTap: () => _openDetails(c),
        borderRadius: BorderRadius.circular(15),
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 43,
                width: 43,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 21),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _dark,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      c.message.isEmpty ? c.category : c.message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 10,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: [
                        _pill(c.category, color),
                        if (c.important) _pill('Important', _danger),
                        if (c.needsAck) _pill('Acknowledgement', _purple),
                        if (c.eventDate != null)
                          _pill(AppState.shortDate(c.eventDate!),
                              const Color(0xFFE39A3A)),
                      ],
                    ),
                    if (c.attachment != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(Icons.attach_file_rounded,
                              size: 12, color: _primary),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              c.attachment!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: _primary, fontSize: 9),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    AppState.timeLabel(c.sentAt),
                    style: const TextStyle(color: _muted, fontSize: 9),
                  ),
                  const SizedBox(height: 8),
                  const Icon(Icons.chevron_right_rounded,
                      color: _muted, size: 20),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _empty(bool noCircularsAtAll) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 25, horizontal: 15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE7EEEA)),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.mark_email_unread_outlined,
            size: 34,
            color: Color(0xFF9BAAA4),
          ),
          const SizedBox(height: 9),
          Text(
            noCircularsAtAll ? 'No circulars yet' : 'No matching circulars',
            style: const TextStyle(
              color: _dark,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            noCircularsAtAll
                ? 'Circulars sent by the school admin will appear here.'
                : 'Try a different filter.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: _muted, fontSize: 10),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------
  // SMALL WIDGETS
  // ---------------------------------------------------------------
  Widget _info(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: _primary),
        const SizedBox(width: 9),
        SizedBox(
          width: 110,
          child: Text(
            label,
            style: const TextStyle(color: _muted, fontSize: 11),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              color: _dark,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _pill(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _categoryBadge(String category) {
    final color = _categoryColors[category] ?? _primary;
    final icon = _categoryIcons[category] ?? Icons.description;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            category,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}