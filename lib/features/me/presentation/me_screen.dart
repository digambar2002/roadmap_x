import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/ads/ad_service.dart';
import '../../../core/layout/adaptive_page.dart';
import '../../../core/layout/breakpoints.dart';
import '../../../core/subscription/entitlements.dart';
import '../../../core/sync/account_service.dart';
import '../../../core/sync/sync_service.dart';
import '../../../shared/widgets/confirmation_dialog.dart';
import '../../../shared/widgets/grouped_list.dart';
import '../../admin/providers/admin_provider.dart';
import '../../habits/providers/habit_provider.dart';
import '../../premium/providers/premium_provider.dart';
import '../../settings/providers/settings_provider.dart';
import '../../companion/presentation/rewards_sheet.dart';
import '../../companion/providers/companion_provider.dart';
import '../../../shared/widgets/walkthrough.dart';
import '../../walkthrough/tours.dart';
import '../../../core/services/shared_preferences_provider.dart';
import '../../../shared/widgets/text_input_dialog.dart';

/// The "Me" tab: one place for who you are and everything about the app.
///
/// Order is the order people look for things: identity and plan first, then
/// the tools, then the app's settings, and the account itself (with the only
/// sign-out button in the app) last.
class MeScreen extends ConsumerWidget {
  const MeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final isAdmin = ref.watch(isAdminProvider).valueOrNull ?? false;
    final account = ref.watch(accountProvider).valueOrNull;
    final signedIn = account?.isSignedIn ?? false;

    return WalkthroughTrigger(
      flow: Tours.me,
      steps: Tours.meSteps,
      child: Scaffold(
        backgroundColor: cs.surface,
        body: AdaptivePage(
          child: SafeArea(
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                context.pageGutter,
                20,
                context.pageGutter,
                40,
              ),
              children: [
                Text(
                  'Me',
                  style:
                      tt.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                if (account?.needsNewPassword ?? false) ...[
                  const _NewPasswordCard(),
                  const SizedBox(height: 12),
                ],
                const WalkTarget(id: 'me.profile', child: _ProfileCard()),
                const SizedBox(height: 12),
                const WalkTarget(id: 'me.plan', child: _PlanCard()),
                const GroupGap(),
                const SectionLabel('Plan & progress'),
                WalkTarget(
                  id: 'me.tools',
                  child: GroupCard(
                    children: [
                      GroupTile(
                        icon: Icons.insights_rounded,
                        title: 'Insights',
                        subtitle: 'Streaks, completion and goal progress',
                        onTap: () => context.push('/analytics'),
                      ),
                      GroupTile(
                        icon: Icons.calendar_month_rounded,
                        title: 'Schedule & routines',
                        subtitle: 'Your weekly time blocks',
                        onTap: () => context.push('/schedule'),
                      ),
                    ],
                  ),
                ),
                const GroupGap(),
                const SectionLabel('App'),
                WalkTarget(
                  id: 'me.app',
                  child: GroupCard(
                    children: [
                      GroupTile(
                        icon: Icons.settings_outlined,
                        title: 'Settings',
                        subtitle: 'Appearance, reminders, AI coach',
                        onTap: () => context.push('/settings'),
                      ),
                      if (isAdmin)
                        GroupTile(
                          icon: Icons.admin_panel_settings_outlined,
                          title: 'Manage subscriptions',
                          subtitle: 'Activate or revoke accounts',
                          onTap: () => context.push('/admin'),
                        ),
                      GroupTile(
                        icon: Icons.tour_outlined,
                        title: 'Replay app tour',
                        subtitle: 'See the tips for every screen again',
                        onTap: () => _replayTour(context, ref),
                      ),
                      GroupTile(
                        icon: Icons.help_outline_rounded,
                        title: 'Help & feedback',
                        subtitle: 'Email the developer',
                        onTap: () => _emailSupport(context),
                      ),
                      GroupTile(
                        icon: Icons.privacy_tip_outlined,
                        title: 'Privacy policy',
                        subtitle:
                            'What we collect and why, and the terms of use',
                        onTap: () =>
                            _openPage(context, Entitlements.privacyPolicyUrl),
                      ),
                      // Only where the ad consent rules apply (EEA, UK...).
                      ValueListenableBuilder<bool>(
                        valueListenable:
                            AdService.instance.privacyOptionsRequired,
                        builder: (context, required, _) => required
                            ? GroupTile(
                                icon: Icons.ads_click_rounded,
                                title: 'Ad privacy choices',
                                subtitle: 'Change how ads use your data',
                                onTap: AdService.instance.showPrivacyOptions,
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
                if (signedIn) ...[
                  const GroupGap(),
                  const SectionLabel('Account'),
                  GroupCard(
                    children: [
                      GroupTile(
                        icon: Icons.alternate_email_rounded,
                        title: account?.email ?? 'Signed in',
                        subtitle: 'Signed in',
                      ),
                      GroupTile(
                        icon: Icons.logout_rounded,
                        title: 'Sign out',
                        subtitle: 'Sync stops. Your data stays on this device',
                        destructive: true,
                        showChevron: false,
                        onTap: () => _signOut(context),
                      ),
                      GroupTile(
                        icon: Icons.person_remove_outlined,
                        title: 'Delete account',
                        subtitle: 'Remove your account and all synced data',
                        destructive: true,
                        showChevron: false,
                        onTap: () => _deleteAccount(context, account?.email),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _replayTour(BuildContext context, WidgetRef ref) async {
    await Walkthrough.resetAll(ref.read(sharedPreferencesProvider));
    if (context.mounted) context.go('/today');
  }

  Future<void> _emailSupport(BuildContext context) async {
    final uri = Uri.parse(
      'mailto:${Entitlements.supportEmail}?subject=RoadmapX%20feedback',
    );
    final ok = await launchUrl(uri);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Email ${Entitlements.supportEmail}')),
      );
    }
  }

  Future<void> _openPage(BuildContext context, String url) async {
    final ok =
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Open $url')));
    }
  }

  /// Deletion is done by us on request (the server needs the service role),
  /// so this prepares the request email the public deletion page describes.
  Future<void> _deleteAccount(BuildContext context, String? email) async {
    final ok = await ConfirmationDialog.show(
      context,
      title: 'Delete your account?',
      message: 'We will permanently delete your account and everything synced '
          'to it within 7 days. Data on this phone stays until you clear it '
          'in Settings. This prepares an email for you to send.',
      confirmLabel: 'Continue',
    );
    if (!ok || !context.mounted) return;
    final subject = Uri.encodeComponent('RoadmapX Account Deletion Request');
    final body = Uri.encodeComponent(
      'Please delete my RoadmapX account and all data linked to it.\n\n'
      'Account email: ${email ?? ''}\n',
    );
    final sent = await launchUrl(Uri.parse(
        'mailto:${Entitlements.privacyEmail}?subject=$subject&body=$body'));
    if (!sent && context.mounted) {
      await _openPage(context, Entitlements.deleteAccountUrl);
    }
  }

  Future<void> _signOut(BuildContext context) async {
    final sync = SyncService.instance;
    final account = AccountService.instance.state;
    final userId = account.userId;

    // Data that is a synced copy of this account leaves the phone with it:
    // it is backed up, comes back on sign-in, and must not be inherited by
    // whoever signs in next. Purely local data (never synced) stays.
    if (userId == null || !sync.holdsSyncedCopy) {
      final ok = await ConfirmationDialog.show(
        context,
        title: 'Sign out?',
        message: 'Everything on this device stays here.',
        confirmLabel: 'Sign out',
      );
      if (ok) await AccountService.instance.signOut();
      return;
    }

    final ok = await ConfirmationDialog.show(
      context,
      title: 'Sign out?',
      message: 'Your goals, habits and tasks are backed up to '
          '${account.email ?? 'your account'}. They will be removed from '
          'this phone and come back when you sign in again.',
      confirmLabel: 'Sign out',
    );
    if (!ok || !context.mounted) return;

    final backedUp = await sync.flushBeforeSignOut();
    if (!backedUp) {
      if (!context.mounted) return;
      final anyway = await ConfirmationDialog.show(
        context,
        title: 'Some changes aren\'t backed up',
        message: 'We couldn\'t reach the server, so your latest changes are '
            'only on this phone. Signing out now will lose them. Connect to '
            'the internet and try again to keep them.',
        confirmLabel: 'Sign out anyway',
      );
      if (!anyway) return;
    }

    await AccountService.instance.signOut();
    await sync.forgetAccountData(userId);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Signed out. Your data is safe in your account.')),
      );
    }
  }
}

// ── Profile ───────────────────────────────────────────────

class _ProfileCard extends ConsumerWidget {
  const _ProfileCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final settings = ref.watch(settingsProvider).valueOrNull;
    final account = ref.watch(accountProvider).valueOrNull;
    final habits = ref.watch(habitsProvider).valueOrNull?.length ?? 0;
    final streak = ref.watch(habitStreakProvider).valueOrNull ?? 0;
    final level = ref.watch(gameStateProvider).valueOrNull?.level;

    final rawName = settings?.userName ?? '';
    final name = rawName.isEmpty || rawName == 'there' ? null : rawName;
    final email = account?.email;
    final display = name ?? email ?? 'Add your name';
    final initialSource = name ?? email ?? '';
    final initial = initialSource.isEmpty
        ? '?'
        : initialSource.characters.first.toUpperCase();

    return SurfaceCard(
      child: InkWell(
        onTap: () => _editName(context, ref, name ?? ''),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: cs.primary.withValues(alpha: 0.15),
                    child: Text(
                      initial,
                      style: tt.titleLarge?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          display,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: name == null && email == null
                                ? cs.onSurfaceVariant
                                : null,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$habits habit${habits == 1 ? '' : 's'} · '
                          '$streak day streak',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.edit_outlined,
                      size: 18, color: cs.onSurfaceVariant),
                ],
              ),
              if (level != null) ...[
                const SizedBox(height: 14),
                // Its own tap target: the rest of the card edits the name.
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => showRewardsSheet(context),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Level ${level.level} · ${level.title}',
                              style: tt.labelLarge
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(width: 4),
                            Icon(Icons.info_outline_rounded,
                                size: 15, color: cs.onSurfaceVariant),
                            const Spacer(),
                            Text(
                              '${level.xpIntoLevel}/${level.xpForLevel} XP',
                              style: tt.labelSmall
                                  ?.copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: level.progress,
                            minHeight: 6,
                            backgroundColor: cs.outline.withValues(alpha: 0.4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editName(
    BuildContext context,
    WidgetRef ref,
    String current,
  ) async {
    final result = await showTextInputDialog(
      context,
      title: 'Your name',
      initialValue: current,
      hintText: 'What should we call you?',
    );
    if (result == null) return;
    await ref.read(settingsProvider.notifier).setUserName(result);
  }
}

// ── Account & plan ────────────────────────────────────────

/// The one card that answers "is my data backed up and on my other devices?"
/// Signed out it leads to sign-in; signed in it leads to Premium.
class _PlanCard extends ConsumerWidget {
  const _PlanCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final available = ref.watch(syncAvailableProvider);
    final account = ref.watch(accountProvider).valueOrNull;
    final isPremium = ref.watch(isPremiumProvider);
    final status = ref.watch(syncStatusProvider).valueOrNull;

    if (!available) return const SizedBox.shrink();

    final signedIn = account?.isSignedIn ?? false;

    final IconData icon;
    final String title;
    final String body;
    final String? cta;
    final String route;

    if (!signedIn) {
      icon = Icons.cloud_upload_outlined;
      title = 'Back up and sync';
      body = 'Sign in to keep your goals safe in the cloud and on every '
          'device. Everything works offline without an account.';
      cta = 'Sign in';
      route = '/sign-in';
    } else if (!isPremium) {
      icon = Icons.workspace_premium_outlined;
      title = 'Upgrade to Premium';
      body = 'Cloud backup, sync across devices, unlimited goals and the AI '
          'coach.';
      cta = 'See Premium';
      route = '/premium';
    } else {
      icon = Icons.cloud_done_rounded;
      title = Entitlements.productName;
      body = switch (status?.stage) {
        SyncStage.syncing => 'Syncing…',
        SyncStage.awaitingFirstSyncChoice =>
          'Choose what to keep before syncing starts.',
        SyncStage.error => 'Last sync failed. It will retry automatically.',
        _ => 'Backed up and in sync on this device.',
      };
      cta = null;
      route = '/premium';
    }

    return SurfaceCard(
      highlighted: !isPremium,
      child: InkWell(
        onTap: () => context.push(route),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: cs.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: cs.primary),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style:
                          tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      body,
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (cta != null)
                FilledButton.tonal(
                  onPressed: () => context.push(route),
                  child: Text(cta),
                )
              else
                Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Password recovery ─────────────────────────────────────

/// Shown after the user opens a password-reset link: they are signed in with
/// a recovery session and need to pick a new password.
class _NewPasswordCard extends StatefulWidget {
  const _NewPasswordCard();

  @override
  State<_NewPasswordCard> createState() => _NewPasswordCardState();
}

class _NewPasswordCardState extends State<_NewPasswordCard> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_password.text.length < 6) {
      setState(() => _error = 'At least 6 characters');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await AccountService.instance.updatePassword(_password.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = ok ? null : AccountService.instance.state.error;
    });
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Password updated')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return SurfaceCard(
      highlighted: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Choose a new password',
            style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: true,
            autofillHints: const [AutofillHints.newPassword],
            decoration: InputDecoration(
              labelText: 'New password',
              errorText: _error,
            ),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _busy
                    ? null
                    : AccountService.instance.dismissNewPasswordPrompt,
                child: const Text('Later'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: const Text('Save'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
