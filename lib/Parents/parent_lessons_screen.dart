import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'parent_home_screen.dart' show ParentColors;
import 'parent_learning_state.dart';
import 'parent_learning_widgets.dart';

/// Video lessons & animations shared by the school, grouped by subject.
/// Opening one launches the link (YouTube / Drive / browser) and marks it
/// as watched.
class ParentLessonsScreen extends StatefulWidget {
  const ParentLessonsScreen({super.key});

  @override
  State<ParentLessonsScreen> createState() => _ParentLessonsScreenState();
}

class _ParentLessonsScreenState extends State<ParentLessonsScreen> {
  String? _subject;

  Future<void> _open(AdminLesson lesson) async {
    final uri = Uri.tryParse(lesson.url);
    if (uri == null) {
      learnSnack(context, 'This lesson link is not valid.', error: true);
      return;
    }
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!mounted) return;
    if (!ok) {
      learnSnack(context, 'Could not open the video.', error: true);
      return;
    }
    try {
      await ParentLearning.instance.markLessonViewed(lesson);
    } catch (_) {
      // Watching still worked; the "watched" tick will just not update.
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ParentLearning.instance,
      builder: (context, _) {
        final l = ParentLearning.instance;
        final subjects = {for (final x in l.lessons) x.subject}.toList()..sort();
        final list = l.lessons
            .where((x) => _subject == null || x.subject == _subject)
            .toList();

        final classId = l.classId;
        if (classId.isEmpty) {
          return const LearnPage(
            title: 'Video Lessons',
            subtitle: 'Videos & animations from school',
            children: [
              LearnEmpty(Icons.ondemand_video_rounded,
                  'No class is linked to this student yet.'),
            ],
          );
        }

        // Read raw lesson documents to show the teacher's chapter-completion
        // metadata without changing the shared AdminLesson model.
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('classes')
              .doc(classId)
              .collection('lessons')
              .snapshots(),
          builder: (context, snapshot) {
            final completionById = <String, Map<String, dynamic>>{
              if (snapshot.hasData)
                for (final doc in snapshot.data!.docs) doc.id: doc.data(),
            };

            return LearnPage(
              title: 'Video Lessons',
              subtitle: 'Videos & animations from school',
              children: [
                LearnError(l.lastError),
                if (subjects.length > 1)
                  SizedBox(
                    height: 40,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        _chip('All', _subject == null,
                                () => setState(() => _subject = null)),
                        for (final s in subjects)
                          _chip(s, _subject == s,
                                  () => setState(() => _subject = s)),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                if (list.isEmpty)
                  const LearnEmpty(Icons.ondemand_video_rounded,
                      'No lessons shared yet.\nNew videos from school will show here.')
                else
                  for (final x in list)
                    _lessonCard(l, x, completionById[x.id] ?? const {}),
              ],
            );
          },
        );
      },
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        selectedColor: ParentColors.tintStrong,
        backgroundColor: Colors.white,
        side: const BorderSide(color: ParentColors.border),
        labelStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: selected ? ParentColors.primary : ParentColors.dark,
        ),
        showCheckmark: false,
      ),
    );
  }

  Widget _lessonCard(
      ParentLearning l,
      AdminLesson x,
      Map<String, dynamic> rawData,
      ) {
    final watched = l.lessonViewed(x);
    final chapterCompleted = rawData['chapterCompleted'] == true;
    final completedByName = (rawData['chapterCompletedByName'] ?? '')
        .toString()
        .trim();
    final completedAtRaw = rawData['chapterCompletedAt'];
    final DateTime? completedAt = completedAtRaw is Timestamp
        ? completedAtRaw.toDate()
        : completedAtRaw is DateTime
        ? completedAtRaw
        : null;
    final isVideo = x.type == 'Video';
    return LearnCard(
      onTap: () => _open(x),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 74,
            height: 56,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isVideo
                    ? const [Color(0xFF4FB3F2), Color(0xFF2B8FDB)]
                    : const [Color(0xFF9A86E0), kLearnPurple],
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              isVideo ? Icons.play_arrow_rounded : Icons.animation_rounded,
              color: Colors.white,
              size: 30,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  x.title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: ParentColors.dark,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    x.subject,
                    if (x.chapter.isNotEmpty) x.chapter,
                    if (x.durationMin > 0) '${x.durationMin} min',
                  ].join(' · '),
                  style: const TextStyle(
                    fontSize: 11,
                    color: ParentColors.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (x.description.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    x.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 11.5, color: ParentColors.dark, height: 1.3),
                  ),
                ],
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    LearnChip(
                      x.type,
                      fg: isVideo ? ParentColors.primary : kLearnPurple,
                      bg: isVideo ? ParentColors.tint : kLearnPurpleBg,
                    ),
                    if (watched)
                      const LearnChip('Watched ✓',
                          fg: kLearnGreen, bg: kLearnGreenBg)
                    else
                      const LearnChip('New', fg: kLearnOrange, bg: kLearnOrangeBg),
                    if (chapterCompleted)
                      const LearnChip('Chapter completed ✓',
                          fg: kLearnGreen, bg: kLearnGreenBg),
                  ],
                ),
                if (chapterCompleted) ...[
                  const SizedBox(height: 5),
                  Text(
                    [
                      if (completedByName.isNotEmpty)
                        'Completed by $completedByName',
                      if (completedAt != null)
                        'on ${completedAt.day}/${completedAt.month}/${completedAt.year}',
                    ].join(' · '),
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: ParentColors.muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
