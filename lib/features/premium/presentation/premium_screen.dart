import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/subscription/entitlements.dart';
import '../../../core/sync/account_service.dart';
import '../../../core/sync/sync_service.dart';
import '../providers/premium_provider.dart';
import '../../../core/layout/adaptive_page.dart';
import '../../../core/layout/breakpoints.dart';
import '../../../shared/widgets/confirmation_dialog.dart';
import '../../../shared/widgets/grouped_list.dart';

class PremiumScreen extends ConsumerWidget {
  const PremiumScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final account =
        ref.watch(accountProvider).valueOrNull ?? AccountService.instance.state;

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        title: Text(
          Entitlements.productName,
          style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        backgroundColor: cs.surface,
        elevation: 0,
        centerTitle: false,
      ),
      body: AdaptivePage(
          child: ListView(
        padding: EdgeInsets.fromLTRB(
          context.pageGutter,
          8,
          context.pageGutter,
          60,
        ),
        children: [
          // Status first: it is what the user came here to see or fix.
          const _FirstSyncChoiceCard(),
          if (!account.isConfigured)
            const _UnavailableCard()
          else if (account.isPremium)
            const _ActiveCard()
          else if (account.isSignedIn)
            _AwaitingActivationCard(account: account)
          else
            const _SignedOutCard(),
          const GroupGap(),
          const _PerksCard(),
          const SizedBox(height: 16),
          Text(
            'Everything else stays free and works offline — your goals, tasks, '
            'schedule, streaks and analytics live on this device whether or '
            'not you ever activate.',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      )),
    );
  }
}

/// Asked once, the first time an account signs in on a device that already
/// holds data.
///
/// Without it the first sync silently unions the two sets: someone who tried
/// the app out, made a few goals, then signed in would find their trial goals
/// sitting alongside the real ones with no way to tell which was which.
class _FirstSyncChoiceCard extends ConsumerWidget {
  const _FirstSyncChoiceCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(syncStatusProvider).valueOrNull ??
        SyncService.instance.status;
    if (status.stage != SyncStage.awaitingFirstSyncChoice) {
      return const SizedBox.shrink();
    }

    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: _Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.merge_type_rounded, color: cs.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'This device already has data',
                    style:
                        tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Your account also has goals and habits saved. Choose what to '
              'keep before syncing starts.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => SyncService.instance
                    .resolveFirstSync(FirstSyncChoice.mergeBoth),
                child: const Text('Keep both'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => _confirmReplace(context),
                child: const Text('Use my account data instead'),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Keeping both never loses anything, but anything you created '
              'twice will appear twice.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmReplace(BuildContext context) async {
    final confirmed = await ConfirmationDialog.show(
      context,
      title: 'Replace this device\'s data?',
      message: 'Everything currently on this device will be deleted and '
          'replaced with your account\'s data. This cannot be undone.',
      confirmLabel: 'Replace',
    );
    if (!confirmed) return;
    await SyncService.instance.resolveFirstSync(FirstSyncChoice.useAccountData);
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.highlighted = false});
  final Widget child;
  final bool highlighted;

  @override
  Widget build(BuildContext context) => SurfaceCard(
        highlighted: highlighted,
        padding: const EdgeInsets.all(18),
        child: child,
      );
}

class _PerksCard extends StatelessWidget {
  const _PerksCard();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'What Premium adds',
            style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 14),
          for (final perk in Entitlements.perks)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.check_circle_rounded, size: 18, color: cs.primary),
                  const SizedBox(width: 10),
                  Expanded(child: Text(perk, style: tt.bodyMedium)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _UnavailableCard extends StatelessWidget {
  const _UnavailableCard();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return _Card(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.cloud_off_rounded, color: cs.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'This build has no sync backend configured, so accounts are '
              'unavailable. Everything local keeps working.',
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Signed out ────────────────────────────────────────────

/// Premium hangs off an account, so a signed-out visitor is sent to the
/// sign-in screen rather than shown a form here.
class _SignedOutCard extends StatelessWidget {
  const _SignedOutCard();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return _Card(
      highlighted: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.person_outline_rounded, color: cs.primary),
              const SizedBox(width: 10),
              Text(
                'Sign in first',
                style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Premium is attached to your account, so it follows you to every '
            'device. Creating an account is free.',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => context.push('/sign-in'),
              child: const Text('Sign in or create account'),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Signed in, not yet activated ──────────────────────────

class _AwaitingActivationCard extends ConsumerWidget {
  const _AwaitingActivationCard({required this.account});
  final AccountState account;

  Future<void> _contact(BuildContext context) async {
    final subject = Uri.encodeComponent('${Entitlements.productName} access');
    final body = Uri.encodeComponent(
      'Hi,\n\nI would like to activate ${Entitlements.productName}.\n\n'
      'My account email: ${account.email ?? ''}\n',
    );
    final uri = Uri.parse(
      'mailto:${Entitlements.supportEmail}?subject=$subject&body=$body',
    );
    if (!await launchUrl(uri) && context.mounted) {
      // Not every desktop or emulator has a mail client registered; the
      // address is on screen and copyable either way.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Email ${Entitlements.supportEmail}')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return _Card(
      highlighted: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Not activated yet',
            style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            'Send us the account email below and we will switch sync on for '
            'you. It usually takes a few hours.',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () async {
              await Clipboard.setData(
                ClipboardData(text: account.email ?? ''),
              );
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Account email copied')),
                );
              }
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: cs.outline),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      account.email ?? '—',
                      style:
                          tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Icon(Icons.copy_rounded,
                      size: 16, color: cs.onSurfaceVariant),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => _contact(context),
              icon: const Icon(Icons.mail_outline_rounded, size: 18),
              label: const Text('Request activation'),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () async {
                final entitled =
                    await AccountService.instance.refreshEntitlement();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      entitled
                          ? 'Activated — sync is starting'
                          : 'Not activated yet',
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('I have paid — check again'),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Active ────────────────────────────────────────────────

class _ActiveCard extends ConsumerWidget {
  const _ActiveCard();

  static String _describe(SyncStatus status) {
    switch (status.stage) {
      case SyncStage.syncing:
        return 'Syncing…';
      case SyncStage.idle:
        final at = status.lastSyncedAt;
        if (at == null) return 'Up to date';
        return 'Last synced ${DateFormat('d MMM, HH:mm').format(at)}';
      case SyncStage.error:
        return status.message ?? 'Sync failed — will retry';
      case SyncStage.inactive:
        return 'Activation is no longer active';
      case SyncStage.signedOut:
        return 'Signed out';
      case SyncStage.unavailable:
        return 'Sync unavailable';
      case SyncStage.awaitingFirstSyncChoice:
        return 'Waiting for you to choose what to keep';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final account =
        ref.watch(accountProvider).valueOrNull ?? AccountService.instance.state;
    final status = ref.watch(syncStatusProvider).valueOrNull ??
        SyncService.instance.status;
    final isError = status.stage == SyncStage.error;

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.cloud_done_rounded, color: cs.primary),
              const SizedBox(width: 10),
              Text(
                'Active',
                style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(account.email ?? '', style: tt.bodyMedium),
          const SizedBox(height: 4),
          Text(
            _describe(status),
            style: tt.bodySmall?.copyWith(
              color: isError ? cs.error : cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: status.stage == SyncStage.syncing
                  ? null
                  : () => SyncService.instance.syncNow(),
              icon: const Icon(Icons.sync_rounded, size: 18),
              label: const Text('Sync now'),
            ),
          ),
        ],
      ),
    );
  }
}
