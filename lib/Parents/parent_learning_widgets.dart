import 'package:flutter/material.dart';

import 'parent_home_screen.dart' show ParentColors, ParentPageBackground;

// =====================================================================
// Shared UI for the parent learning screens.
// =====================================================================

const Color kLearnGreen = Color(0xFF2F8877);
const Color kLearnGreenBg = Color(0xFFDDF2EC);
const Color kLearnOrange = Color(0xFFD9822B);
const Color kLearnOrangeBg = Color(0xFFFFF0D9);
const Color kLearnRed = Color(0xFFD9564F);
const Color kLearnRedBg = Color(0xFFFFE7E5);
const Color kLearnPurple = Color(0xFF7761C5);
const Color kLearnPurpleBg = Color(0xFFEDE8FB);

Color learnPctColor(int? pct) {
  if (pct == null) return ParentColors.muted;
  if (pct >= 75) return kLearnGreen;
  if (pct >= 50) return kLearnOrange;
  return kLearnRed;
}

String learnPct(int? pct) => pct == null ? '—' : '$pct%';

/// Pushed learning page: cream background, back button, title, subtitle.
class LearnPage extends StatelessWidget {
  const LearnPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.children,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ParentPageBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                child: Row(
                  children: [
                    LearnRoundButton(
                      icon: Icons.arrow_back_ios_new_rounded,
                      tooltip: 'Back',
                      onTap: () => Navigator.maybePop(context),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 19,
                              height: 1.1,
                              fontWeight: FontWeight.w900,
                              color: ParentColors.dark,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: ParentColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ?trailing,
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  children: children,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LearnRoundButton extends StatelessWidget {
  const LearnRoundButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final btn = Material(
      color: Colors.white,
      shape: const CircleBorder(side: BorderSide(color: ParentColors.border)),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, size: 17, color: ParentColors.dark),
        ),
      ),
    );
    return tooltip == null ? btn : Tooltip(message: tooltip!, child: btn);
  }
}

/// White rounded card with a soft blue shadow.
class LearnCard extends StatelessWidget {
  const LearnCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(14),
    this.color = Colors.white,
    this.margin = const EdgeInsets.only(bottom: 10),
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: margin,
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Ink(
            padding: padding,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: ParentColors.border),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x142B8FDB),
                  blurRadius: 12,
                  offset: Offset(0, 5),
                ),
              ],
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class LearnChip extends StatelessWidget {
  const LearnChip(this.label, {super.key, required this.fg, required this.bg});

  final String label;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: fg),
      ),
    );
  }
}

/// Icon in a tinted rounded square.
class LearnIconBox extends StatelessWidget {
  const LearnIconBox(
      this.icon, {
        super.key,
        this.fg = ParentColors.primary,
        this.bg = ParentColors.tint,
        this.size = 40,
      });

  final IconData icon;
  final Color fg;
  final Color bg;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(icon, color: fg, size: size * 0.5),
    );
  }
}

class LearnSectionTitle extends StatelessWidget {
  const LearnSectionTitle(this.text, {super.key, this.count});

  final String text;
  final int? count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 8, 2, 10),
      child: Text(
        count == null ? text : '$text ($count)',
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w800,
          color: ParentColors.dark,
        ),
      ),
    );
  }
}

class LearnEmpty extends StatelessWidget {
  const LearnEmpty(this.icon, this.text, {super.key});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return LearnCard(
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
      child: Column(
        children: [
          Icon(icon, size: 34, color: ParentColors.border),
          const SizedBox(height: 8),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: ParentColors.muted),
          ),
        ],
      ),
    );
  }
}

/// Labelled progress bar: label · bar · percent.
class LearnBar extends StatelessWidget {
  const LearnBar({
    super.key,
    required this.label,
    required this.pct,
    this.detail,
  });

  final String label;
  final int? pct;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final c = learnPctColor(pct);
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: ParentColors.dark,
                  ),
                ),
              ),
              if (detail != null)
                Text(
                  '$detail  ',
                  style:
                  const TextStyle(fontSize: 10.5, color: ParentColors.muted),
                ),
              Text(
                learnPct(pct),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  color: c,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: pct == null ? 0 : pct!.clamp(0, 100) / 100,
              minHeight: 8,
              backgroundColor: ParentColors.tint,
              color: c,
            ),
          ),
        ],
      ),
    );
  }
}

/// Big circular score with the grade underneath.
class LearnScoreRing extends StatelessWidget {
  const LearnScoreRing({
    super.key,
    required this.pct,
    required this.label,
    this.size = 92,
  });

  final int? pct;
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = learnPctColor(pct);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CircularProgressIndicator(
            value: pct == null ? 0 : pct!.clamp(0, 100) / 100,
            strokeWidth: 9,
            strokeCap: StrokeCap.round,
            backgroundColor: ParentColors.tint,
            color: c,
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  learnPct(pct),
                  style: TextStyle(
                    fontSize: size * 0.22,
                    fontWeight: FontWeight.w900,
                    color: ParentColors.dark,
                  ),
                ),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: size * 0.11,
                    fontWeight: FontWeight.w800,
                    color: c,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Error line shown at the top of a learning page.
class LearnError extends StatelessWidget {
  const LearnError(this.message, {super.key});

  final String? message;

  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox.shrink();
    return LearnCard(
      color: kLearnRedBg,
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, color: kLearnRed, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message!,
              style: const TextStyle(fontSize: 12, color: kLearnRed),
            ),
          ),
        ],
      ),
    );
  }
}

void learnSnack(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text),
      behavior: SnackBarBehavior.floating,
      backgroundColor: error ? kLearnRed : ParentColors.dark,
    ));
}

/// '16 Dec'
String learnShortDate(DateTime? d) {
  if (d == null) return '';
  const m = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${d.day} ${m[d.month - 1]}';
}