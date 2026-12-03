import 'package:flutter/material.dart';

/// Building blocks for list-style screens (Me, Settings, Premium, Sign in).
///
/// Each of those screens used to define its own card, header and row, with
/// slightly different radii, paddings and icon colours. They all come from
/// here now so the screens read as one app.

const double kGroupRadius = 16;

/// Small uppercase label above a group.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Rounded, bordered surface. Material-backed so ListTile ink renders.
class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding,
    this.highlighted = false,
    this.tone,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;

  /// Tints the card with the primary colour, for the one thing on a screen
  /// that wants attention.
  final bool highlighted;

  /// Overrides [highlighted] with a specific accent (e.g. the error colour).
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = tone ?? (highlighted ? cs.primary : null);
    return Material(
      color: accent != null
          ? accent.withValues(alpha: 0.07)
          : cs.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kGroupRadius),
        side: BorderSide(
          color: accent != null ? accent.withValues(alpha: 0.35) : cs.outline,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
  }
}

/// A card of rows separated by hairline dividers.
class GroupCard extends StatelessWidget {
  const GroupCard({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const GroupDivider(),
            children[i],
          ],
        ],
      ),
    );
  }
}

class GroupDivider extends StatelessWidget {
  const GroupDivider({super.key});

  @override
  Widget build(BuildContext context) => Divider(
        height: 1,
        indent: 56,
        color: Theme.of(context).colorScheme.outline,
      );
}

/// A tappable row: icon, title, optional subtitle, chevron.
class GroupTile extends StatelessWidget {
  const GroupTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
    this.destructive = false,
    this.showChevron = true,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool destructive;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = destructive ? cs.error : cs.primary;
    return ListTile(
      onTap: onTap,
      leading: Icon(icon, color: accent),
      title: Text(
        title,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: destructive ? cs.error : null,
        ),
      ),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: trailing ??
          (showChevron && onTap != null
              ? Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant)
              : null),
    );
  }
}

/// An on/off row matching [GroupTile].
class GroupSwitchTile extends StatelessWidget {
  const GroupSwitchTile({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SwitchListTile(
      secondary: Icon(icon, color: cs.primary),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: subtitle == null ? null : Text(subtitle!),
      value: value,
      onChanged: onChanged,
    );
  }
}

/// Muted explanatory text under a group.
class GroupFootnote extends StatelessWidget {
  const GroupFootnote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
      child: Text(
        text,
        style: Theme.of(context)
            .textTheme
            .bodySmall
            ?.copyWith(color: cs.onSurfaceVariant),
      ),
    );
  }
}

/// Vertical gap between groups.
class GroupGap extends StatelessWidget {
  const GroupGap({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox(height: 24);
}
