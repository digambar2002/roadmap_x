import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/ai/ai_access.dart';
import '../../../core/gamification/gamification_service.dart';
import '../../../core/layout/adaptive_page.dart';
import '../../../core/layout/breakpoints.dart';
import '../../../core/services/local_changes.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/services/shared_preferences_provider.dart';
import '../../../core/services/sound_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../shared/widgets/confirmation_dialog.dart';
import '../../../shared/widgets/grouped_list.dart';
import '../../goals/data/goal_repository.dart';
import '../../premium/providers/premium_provider.dart';
import '../../ritual/data/ritual_settings.dart';
import '../../share/data/weekly_recap_settings.dart';
import '../../schedule/data/schedule_repository.dart';
import '../../tasks/data/task_repository.dart';
import '../../ai_coach/presentation/coach_ui.dart';
import '../providers/settings_provider.dart';

/// The app's own preferences. Account, Premium and sign-out live on the Me
/// tab; nothing here needs an account.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final settingsAsync = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        title: Text('Settings',
            style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        backgroundColor: cs.surface,
        elevation: 0,
        centerTitle: false,
      ),
      body: AdaptivePage(
        child: settingsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('Error: $e')),
          data: (settings) => ListView(
            padding: EdgeInsets.fromLTRB(
              context.pageGutter,
              8,
              context.pageGutter,
              60,
            ),
            children: [
              // ── Appearance ───────────────────────────────
              const SectionLabel('Appearance'),
              GroupCard(
                children: [
                  _ThemeRow(
                    current: settings.themeMode,
                    onChanged: notifier.setThemeMode,
                  ),
                  if (settings.themeMode != 'light')
                    _DarkModeStyleRows(
                      current: settings.darkModeStyle,
                      onChanged: notifier.setDarkModeStyle,
                    ),
                  const _SoundSwitch(),
                ],
              ),

              const GroupGap(),

              // ── Reminders ────────────────────────────────
              const SectionLabel('Reminders'),
              const _NotificationStatusBanner(),
              GroupCard(
                children: [
                  GroupSwitchTile(
                    icon: Icons.notifications_outlined,
                    title: 'Daily reminder',
                    subtitle: 'A nudge to check on your goals',
                    value: settings.dailyReminderEnabled,
                    onChanged: (v) => _toggleDailyReminder(context, ref, v),
                  ),
                  GroupSwitchTile(
                    icon: Icons.task_alt_rounded,
                    title: 'Task due alerts',
                    subtitle: 'When tasks are due or overdue',
                    value: settings.taskDueNotificationsEnabled,
                    onChanged: (value) async {
                      await notifier.setTaskDueNotificationsEnabled(value);
                      final tasks = await TaskRepository.instance.getAll();
                      await NotificationService.instance
                          .syncTaskDueNotifications(
                        tasks,
                        enabled: value,
                        interactive: true,
                        reminderHour: settings.dailyReminderHour,
                        reminderMinute: settings.dailyReminderMinute,
                      );
                    },
                  ),
                  if (settings.dailyReminderEnabled ||
                      settings.taskDueNotificationsEnabled)
                    _TimeTile(
                      icon: Icons.access_time_rounded,
                      title: 'Reminder time',
                      subtitle: 'Daily nudge and due-today alerts',
                      minutes: settings.dailyReminderHour * 60 +
                          settings.dailyReminderMinute,
                      onPicked: (m) async {
                        final hour = m ~/ 60, minute = m % 60;
                        await notifier.setDailyReminderTime(hour, minute);
                        if (settings.dailyReminderEnabled) {
                          await NotificationService.instance
                              .scheduleDailyReminder(
                            hour: hour,
                            minute: minute,
                            interactive: true,
                          );
                        }
                      },
                    ),
                  const _RitualRows(),
                  const _WeeklyRecapSwitch(),
                  const _CompanionReminderSwitch(),
                ],
              ),
              if (kDebugMode) ...[
                const SizedBox(height: 12),
                const _NotificationTestButtons(),
              ],

              const GroupGap(),

              // ── AI ───────────────────────────────────────
              const SectionLabel('AI coach'),
              const SurfaceCard(child: _AiUsage()),

              const GroupGap(),

              // ── Data ─────────────────────────────────────
              const SectionLabel('Data'),
              GroupCard(
                children: [
                  GroupTile(
                    icon: Icons.delete_forever_outlined,
                    title: 'Clear all data',
                    subtitle: 'Delete every goal, milestone, task and '
                        'schedule item',
                    destructive: true,
                    showChevron: false,
                    onTap: () => _clearAll(context, ref),
                  ),
                ],
              ),
              const _DataFootnote(),

              const GroupGap(),

              // ── About ────────────────────────────────────
              const SectionLabel('About'),
              const _AboutCard(),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _clearAll(BuildContext context, WidgetRef ref) async {
    final ok1 = await ConfirmationDialog.show(
      context,
      title: 'Clear all data?',
      message: 'This permanently deletes all your goals, milestones, tasks '
          'and schedule items. This cannot be undone.',
      confirmLabel: 'Delete all',
    );
    if (!ok1 || !context.mounted) return;

    final ok2 = await ConfirmationDialog.show(
      context,
      title: 'Are you absolutely sure?',
      message: 'All data will be erased permanently.',
      confirmLabel: 'Yes, delete everything',
    );
    if (!ok2) return;

    // Soft deletes, not clear(): a hard wipe never reaches the server or
    // other devices, so with sync on everything came straight back.
    for (final goal in await GoalRepository.instance.getAll()) {
      await GoalRepository.instance.delete(goal.id);
    }
    for (final item in await ScheduleRepository.instance.getAll()) {
      await ScheduleRepository.instance.delete(item.id);
    }
    await LocalChanges.instance.notify();

    // Drop notifications scheduled for the records that no longer exist.
    await NotificationService.instance.syncScheduleNotifications(const []);
    await NotificationService.instance
        .syncTaskDueNotifications(const [], enabled: false);

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('All data cleared.')),
      );
    }
  }

  Future<void> _toggleDailyReminder(
    BuildContext context,
    WidgetRef ref,
    bool enabled,
  ) async {
    final notifier = ref.read(settingsProvider.notifier);
    final settings = ref.read(settingsProvider).valueOrNull;

    if (enabled) {
      final granted = await NotificationService.instance.requestPermission();
      if (!granted) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Notification permission is required.'),
            ),
          );
        }
        await notifier.setDailyReminderEnabled(false);
        return;
      }

      await NotificationService.instance.scheduleDailyReminder(
        hour: settings?.dailyReminderHour ?? 9,
        minute: settings?.dailyReminderMinute ?? 0,
        interactive: true,
      );
      await notifier.setDailyReminderEnabled(true);
      return;
    }

    await NotificationService.instance.cancelDailyReminder();
    await notifier.setDailyReminderEnabled(false);
  }
}

// ── Appearance ────────────────────────────────────────────

class _ThemeRow extends StatelessWidget {
  const _ThemeRow({required this.current, required this.onChanged});
  final String current;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final picker = SegmentedButton<String>(
      showSelectedIcon: false,
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      segments: const [
        ButtonSegment(
          value: 'light',
          icon: Icon(Icons.light_mode_outlined, size: 18),
          tooltip: 'Light',
        ),
        ButtonSegment(
          value: 'dark',
          icon: Icon(Icons.dark_mode_outlined, size: 18),
          tooltip: 'Dark',
        ),
        ButtonSegment(
          value: 'system',
          icon: Icon(Icons.brightness_auto_outlined, size: 18),
          tooltip: 'System',
        ),
      ],
      selected: {current},
      onSelectionChanged: (s) => onChanged(s.first),
    );
    final label = Row(
      children: [
        Icon(Icons.palette_outlined, color: cs.primary),
        const SizedBox(width: 16),
        const Expanded(
          child: Text(
            'Theme',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      // Side by side when there is room; on a narrow or zoomed screen the
      // picker moves under the label instead of crushing it.
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth >= 300
            ? Row(children: [Expanded(child: label), picker])
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label,
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.only(left: 40),
                    child: picker,
                  ),
                ],
              ),
      ),
    );
  }
}

class _DarkModeStyleRows extends StatelessWidget {
  const _DarkModeStyleRows({required this.current, required this.onChanged});
  final String current;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    final styles = [
      (
        style: DarkModeStyle.charcoal,
        swatch: AppColors.charcoalDarkBackground,
        border: AppColors.charcoalDarkBorder,
      ),
      (
        style: DarkModeStyle.classic,
        swatch: AppColors.classicDarkBackground,
        border: AppColors.classicDarkBorder,
      ),
      (
        style: DarkModeStyle.oled,
        swatch: AppColors.oledDarkBackground,
        border: AppColors.oledDarkBorder,
      ),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(56, 10, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Dark style',
            style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final item in styles) ...[
                Expanded(
                  child: _SwatchChoice(
                    label: item.style.shortLabel,
                    swatch: item.swatch,
                    border: item.border,
                    selected: current == item.style.key,
                    onTap: () => onChanged(item.style.key),
                  ),
                ),
                if (item != styles.last) const SizedBox(width: 8),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _SwatchChoice extends StatelessWidget {
  const _SwatchChoice({
    required this.label,
    required this.swatch,
    required this.border,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color swatch;
  final Color border;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? cs.primary : cs.outline,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: swatch,
                shape: BoxShape.circle,
                border: Border.all(color: border, width: 2),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// On/off for every sound effect in the app.
class _SoundSwitch extends StatefulWidget {
  const _SoundSwitch();

  @override
  State<_SoundSwitch> createState() => _SoundSwitchState();
}

class _SoundSwitchState extends State<_SoundSwitch> {
  bool _enabled = SoundService.instance.enabled;

  @override
  Widget build(BuildContext context) {
    return GroupSwitchTile(
      icon: Icons.volume_up_outlined,
      title: 'Sound effects',
      subtitle: 'Pet sounds, coins and celebrations',
      value: _enabled,
      onChanged: (value) async {
        setState(() => _enabled = value);
        await SoundService.instance.setEnabled(value);
      },
    );
  }
}

// ── Reminders ─────────────────────────────────────────────

/// A row that opens a time picker; shows the time on the right.
class _TimeTile extends StatelessWidget {
  const _TimeTile({
    required this.icon,
    required this.title,
    required this.minutes,
    required this.onPicked,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final int minutes;
  final ValueChanged<int> onPicked;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final time = TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
    return GroupTile(
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailing: Text(
        time.format(context),
        style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700),
      ),
      onTap: () async {
        final picked =
            await showTimePicker(context: context, initialTime: time);
        if (picked != null) onPicked(picked.hour * 60 + picked.minute);
      },
    );
  }
}

/// Morning "plan your day" and evening "wrap up" reminders.
class _RitualRows extends ConsumerStatefulWidget {
  const _RitualRows();

  @override
  ConsumerState<_RitualRows> createState() => _RitualRowsState();
}

class _RitualRowsState extends ConsumerState<_RitualRows> {
  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(sharedPreferencesProvider);
    final morningOn = RitualSettings.morningEnabled(prefs);
    final eveningOn = RitualSettings.eveningEnabled(prefs);
    final morningAt = RitualSettings.morningAt(prefs);
    final eveningAt = RitualSettings.eveningAt(prefs);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GroupSwitchTile(
          icon: Icons.wb_sunny_outlined,
          title: 'Morning plan',
          subtitle: 'Pick your top 3 for the day',
          value: morningOn,
          onChanged: (v) async {
            await RitualSettings.setMorning(prefs, enabled: v);
            setState(() {});
          },
        ),
        if (morningOn)
          _TimeTile(
            icon: Icons.schedule_rounded,
            title: 'Morning time',
            minutes: morningAt,
            onPicked: (m) async {
              await RitualSettings.setMorning(prefs, minutes: m);
              setState(() {});
            },
          ),
        const GroupDivider(),
        GroupSwitchTile(
          icon: Icons.nightlight_outlined,
          title: 'Evening wrap-up',
          subtitle: 'Close the day and plan tomorrow',
          value: eveningOn,
          onChanged: (v) async {
            await RitualSettings.setEvening(prefs, enabled: v);
            setState(() {});
          },
        ),
        if (eveningOn)
          _TimeTile(
            icon: Icons.schedule_rounded,
            title: 'Evening time',
            minutes: eveningAt,
            onPicked: (m) async {
              await RitualSettings.setEvening(prefs, minutes: m);
              setState(() {});
            },
          ),
      ],
    );
  }
}

/// Sunday-evening "week in review" reminder that opens the share card.
class _WeeklyRecapSwitch extends ConsumerStatefulWidget {
  const _WeeklyRecapSwitch();

  @override
  ConsumerState<_WeeklyRecapSwitch> createState() => _WeeklyRecapSwitchState();
}

class _WeeklyRecapSwitchState extends ConsumerState<_WeeklyRecapSwitch> {
  late bool _enabled =
      WeeklyRecapSettings.enabled(ref.read(sharedPreferencesProvider));

  @override
  Widget build(BuildContext context) {
    return GroupSwitchTile(
      icon: Icons.insights_rounded,
      title: 'Weekly recap',
      subtitle: 'Sunday evening: your week in review, ready to share',
      value: _enabled,
      onChanged: (value) async {
        setState(() => _enabled = value);
        await WeeklyRecapSettings.setEnabled(
            ref.read(sharedPreferencesProvider), value);
      },
    );
  }
}

/// On/off for the pet's reminder when a need is about to run low.
class _CompanionReminderSwitch extends ConsumerStatefulWidget {
  const _CompanionReminderSwitch();

  @override
  ConsumerState<_CompanionReminderSwitch> createState() =>
      _CompanionReminderSwitchState();
}

class _CompanionReminderSwitchState
    extends ConsumerState<_CompanionReminderSwitch> {
  late bool _enabled = ref
          .read(sharedPreferencesProvider)
          .getBool(GamificationService.remindersKey) ??
      true;

  @override
  Widget build(BuildContext context) {
    return GroupSwitchTile(
      icon: Icons.pets_outlined,
      title: 'Pet reminders',
      subtitle: 'When your pet is about to get hungry, thirsty or bored',
      value: _enabled,
      onChanged: (value) async {
        setState(() => _enabled = value);
        await ref
            .read(sharedPreferencesProvider)
            .setBool(GamificationService.remindersKey, value);
        await GamificationService.instance.syncNudge();
      },
    );
  }
}

/// Surfaces the two OS-level states that silently break reminders:
/// notifications disabled for the app, and (Android 12+) exact alarms denied.
class _NotificationStatusBanner extends StatefulWidget {
  const _NotificationStatusBanner();

  @override
  State<_NotificationStatusBanner> createState() =>
      _NotificationStatusBannerState();
}

class _NotificationStatusBannerState extends State<_NotificationStatusBanner>
    with WidgetsBindingObserver {
  NotificationStatus? _status;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The user may have just come back from the system settings page.
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    try {
      final status = await NotificationService.instance.status();
      if (mounted) setState(() => _status = status);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    if (status == null || !status.supported) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;

    final Widget tile;
    final Color tone;
    if (!status.enabled) {
      tone = cs.error;
      tile = ListTile(
        leading: Icon(Icons.notifications_off_outlined, color: cs.error),
        title: const Text('Notifications are blocked'),
        subtitle: const Text('None of the reminders below can arrive.'),
        trailing: FilledButton.tonal(
          onPressed: () async {
            await NotificationService.instance.requestPermission();
            await _refresh();
          },
          child: const Text('Allow'),
        ),
      );
    } else if (!status.exactAlarms) {
      tone = cs.tertiary;
      tile = ListTile(
        leading: Icon(Icons.alarm_off_outlined, color: cs.tertiary),
        title: const Text('Exact timing is off'),
        subtitle: const Text('Reminders may arrive late.'),
        trailing: FilledButton.tonal(
          onPressed: () async {
            await NotificationService.instance.openExactAlarmSettings();
            await _refresh();
          },
          child: const Text('Fix'),
        ),
      );
    } else {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SurfaceCard(tone: tone, child: tile),
    );
  }
}

/// Fire-a-notification-now buttons for checking the platform setup. Debug
/// builds only: to a user they read as broken features.
class _NotificationTestButtons extends StatelessWidget {
  const _NotificationTestButtons();

  Future<void> _run(
    BuildContext context,
    Future<bool> Function() send,
    String okMessage,
  ) async {
    String message;
    try {
      message = await send()
          ? okMessage
          : 'Notifications are disabled for RoadmapX in system settings.';
    } catch (e) {
      message = 'Test failed: $e';
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _run(
              context,
              NotificationService.instance.showTestNotification,
              'Test notification sent.',
            ),
            icon: const Icon(Icons.bug_report_outlined, size: 18),
            label: const Text('Test now'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _run(
              context,
              NotificationService.instance.showTestScheduledNotification,
              'Scheduled — it should appear in 10 seconds.',
            ),
            icon: const Icon(Icons.timer_outlined, size: 18),
            label: const Text('Test in 10s'),
          ),
        ),
      ],
    );
  }
}

// ── AI coach ──────────────────────────────────────────────

/// What the coach costs this account: requests used today and this month,
/// against the limits the admin set. No key to manage — AI runs on the app's
/// server.
class _AiUsage extends ConsumerWidget {
  const _AiUsage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    if (ref.watch(aiAccessProvider) == AiAccess.none) {
      return GroupTile(
        icon: Icons.auto_awesome_outlined,
        title: 'AI coach',
        subtitle: 'Daily briefings, weekly reviews and AI plans — Premium',
        trailing: const ProBadge(),
        onTap: () => showCoachUnlockSheet(context),
      );
    }

    final premium = ref.watch(aiAccessProvider) == AiAccess.premium;
    final status = ref.watch(aiUsageStatusProvider);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CoachHeader(
            title: premium ? 'AI coach' : 'AI plans',
            subtitle: premium
                ? 'Included with Premium'
                : 'Free with your account. The coach is Premium',
            trailing: premium
                ? null
                : IconButton(
                    tooltip: 'About the AI coach',
                    onPressed: () => showCoachUnlockSheet(context),
                    icon: const ProBadge(),
                  ),
          ),
          const SizedBox(height: 14),
          status.when(
            loading: () => const LinearProgressIndicator(minHeight: 6),
            error: (_, __) => Text(
              'Could not load your AI usage. Pull to refresh later.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            data: (s) {
              if (s == null) return const SizedBox.shrink();
              if (!s.enabled) {
                return Text(
                  'AI is switched off for now.',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                );
              }
              // Free accounts have a monthly allowance only.
              final used = s.isPremium ? s.usedToday : s.usedMonth;
              final limit = s.isPremium ? s.dailyLimit : s.monthlyLimit;
              final ratio = limit == 0 ? 1.0 : (used / limit).clamp(0.0, 1.0);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(s.isPremium ? 'Today' : 'This month',
                            style: tt.labelLarge
                                ?.copyWith(fontWeight: FontWeight.w600)),
                      ),
                      Text(
                        s.isPremium
                            ? '$used of $limit requests'
                            : '$used of $limit plans',
                        style:
                            tt.labelLarge?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 6,
                      color: ratio >= 1 ? cs.error : cs.primary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    s.isPremium
                        ? 'This month: ${s.usedMonth} of ${s.monthlyLimit}. '
                            'Daily requests reset at midnight UTC.'
                        : 'Free AI plans renew on the 1st of each month.',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

// ── Data & about ──────────────────────────────────────────

/// Where the data lives, and how to get it backed up — replaces the old
/// local backup files.
class _DataFootnote extends ConsumerWidget {
  const _DataFootnote();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final available = ref.watch(syncAvailableProvider);
    final isPremium = ref.watch(isPremiumProvider);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    if (!available) {
      return const GroupFootnote('Your data is stored on this device.');
    }
    if (isPremium) {
      return const GroupFootnote(
        'Your data is backed up to your account and synced across devices.',
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Your data is stored only on this device. ',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          InkWell(
            onTap: () => context.push('/premium'),
            child: Text(
              'Back it up with Premium',
              style: tt.bodySmall?.copyWith(
                color: cs.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AboutCard extends StatelessWidget {
  const _AboutCard();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.asset(
              'assets/icon/app_icon.png',
              width: 44,
              height: 44,
              errorBuilder: (_, __, ___) => Icon(
                Icons.map_outlined,
                size: 32,
                color: cs.primary,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('RoadmapX',
                    style:
                        tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                Text('Version 1.0.0 · Personal goal & milestone tracker',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
