import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/layout/adaptive_page.dart';
import '../../../core/layout/breakpoints.dart';
import '../../../shared/widgets/grouped_list.dart';
import '../data/admin_ai_repository.dart';
import '../providers/admin_provider.dart';

/// AI cost control for admins: the global switch and limits, and each
/// account's use this month with a per-account limit or block.
///
/// The server enforces all of it (use_ai_request() in schema.sql); this
/// screen only edits the numbers, through functions that re-check is_admin().
class AdminAiScreen extends ConsumerStatefulWidget {
  const AdminAiScreen({super.key});

  @override
  ConsumerState<AdminAiScreen> createState() => _AdminAiScreenState();
}

class _AdminAiScreenState extends ConsumerState<AdminAiScreen> {
  AiLimits? _draft;
  bool _saving = false;

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _save() async {
    final d = _draft;
    if (d == null) return;
    setState(() => _saving = true);
    try {
      await AdminAiRepository.instance.saveLimits(d);
      ref.invalidate(adminAiLimitsProvider);
      setState(() => _draft = null);
      _toast('AI limits saved');
    } catch (e) {
      _toast('Could not save: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  bool _switching = false;

  Future<void> _setProvider(AiProvider p) async {
    setState(() => _switching = true);
    try {
      await AdminAiRepository.instance.setProvider(p);
      ref.invalidate(adminAiLimitsProvider);
      _toast('AI now uses ${p.label}');
    } catch (e) {
      _toast('Could not switch: $e');
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  Future<void> _editAccount(AiAccountUsage a, int globalDaily) async {
    final result = await showDialog<({int? limit, bool blocked})>(
      context: context,
      builder: (_) => _AccountAiDialog(account: a, globalDaily: globalDaily),
    );
    if (result == null) return;
    try {
      await AdminAiRepository.instance
          .setUser(a.email, dailyLimit: result.limit, blocked: result.blocked);
      ref.invalidate(adminAiUsageProvider);
      _toast('Updated ${a.email}');
    } catch (e) {
      _toast('Could not update: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final limitsAsync = ref.watch(adminAiLimitsProvider);
    final usageAsync = ref.watch(adminAiUsageProvider);
    final saved = limitsAsync.valueOrNull;
    final limits = _draft ?? saved;

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        backgroundColor: cs.surface,
        title: const Text('AI usage & limits'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              ref.invalidate(adminAiLimitsProvider);
              ref.invalidate(adminAiUsageProvider);
            },
          ),
        ],
      ),
      body: AdaptivePage(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
              context.pageGutter, 8, context.pageGutter, 40),
          children: [
            const SectionLabel('Limits for everyone'),
            if (limitsAsync.hasError && limits == null)
              SurfaceCard(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Could not load AI settings. Has the latest schema.sql been '
                  'run in Supabase?\n\n${limitsAsync.error}',
                  style: tt.bodySmall,
                ),
              )
            else if (limits == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              SurfaceCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('AI model', style: tt.titleSmall),
                    const SizedBox(height: 4),
                    Text(
                      'Answers every AI request from now on. No app update '
                      'needed. Each needs its key set on the server.',
                      style: tt.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<AiProvider>(
                        segments: [
                          for (final p in AiProvider.values)
                            ButtonSegment(
                              value: p,
                              label: Text(p.label),
                              tooltip: p.detail,
                            ),
                        ],
                        selected: {(saved ?? limits).provider},
                        onSelectionChanged: _switching
                            ? null
                            : (s) {
                                if (s.first != (saved ?? limits).provider) {
                                  _setProvider(s.first);
                                }
                              },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              GroupCard(
                children: [
                  GroupSwitchTile(
                    icon: Icons.power_settings_new_rounded,
                    title: 'AI switched on',
                    subtitle: 'Off stops every AI request immediately',
                    value: limits.enabled,
                    onChanged: (v) =>
                        setState(() => _draft = limits.copyWith(enabled: v)),
                  ),
                  _NumberRow(
                    icon: Icons.card_giftcard_rounded,
                    title: 'Free AI plans per month',
                    subtitle: 'Signed-in free accounts. 0 turns AI off',
                    value: limits.freeMonthlyLimit,
                    min: 0,
                    max: 100,
                    onChanged: (v) => setState(
                        () => _draft = limits.copyWith(freeMonthlyLimit: v)),
                  ),
                  _NumberRow(
                    icon: Icons.today_rounded,
                    title: 'Requests per day',
                    subtitle: 'Premium, unless set on the account',
                    value: limits.dailyLimit,
                    min: 0,
                    max: 500,
                    onChanged: (v) =>
                        setState(() => _draft = limits.copyWith(dailyLimit: v)),
                  ),
                  _NumberRow(
                    icon: Icons.calendar_month_rounded,
                    title: 'Requests per month',
                    subtitle: 'Premium, per account',
                    value: limits.monthlyLimit,
                    min: 0,
                    max: 10000,
                    onChanged: (v) => setState(
                        () => _draft = limits.copyWith(monthlyLimit: v)),
                  ),
                  _NumberRow(
                    icon: Icons.speed_rounded,
                    title: 'Requests per minute',
                    subtitle: 'Stops scripts and button-mashing',
                    value: limits.perMinuteLimit,
                    min: 1,
                    max: 60,
                    onChanged: (v) => setState(
                        () => _draft = limits.copyWith(perMinuteLimit: v)),
                  ),
                  _NumberRow(
                    icon: Icons.notes_rounded,
                    title: 'Max answer length',
                    subtitle: 'Output tokens per request (incl. thinking)',
                    value: limits.maxOutputTokens,
                    min: 512,
                    max: 16384,
                    onChanged: (v) => setState(
                        () => _draft = limits.copyWith(maxOutputTokens: v)),
                  ),
                ],
              ),
              if (_draft != null) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => setState(() => _draft = null),
                        child: const Text('Discard'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: _saving ? null : _save,
                        child: const Text('Save limits'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
            const GroupGap(),
            const SectionLabel('Use this month'),
            usageAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => SurfaceCard(
                padding: const EdgeInsets.all(16),
                child: Text('Could not load usage.\n\n$e', style: tt.bodySmall),
              ),
              data: (rows) {
                final active = rows
                    .where((r) =>
                        r.usedMonth > 0 ||
                        r.blocked ||
                        r.dailyLimit != null ||
                        r.isPremium)
                    .toList();
                if (active.isEmpty) {
                  return const GroupFootnote('No AI use yet this month.');
                }
                final totalTokens =
                    active.fold<int>(0, (s, r) => s + r.tokensMonth);
                final totalReq = active.fold<int>(0, (s, r) => s + r.usedMonth);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    GroupCard(
                      children: [
                        for (final r in active)
                          _UsageTile(
                            usage: r,
                            globalDaily: saved?.dailyLimit ?? 0,
                            onTap: () =>
                                _editAccount(r, saved?.dailyLimit ?? 0),
                          ),
                      ],
                    ),
                    GroupFootnote(
                      '$totalReq requests · ${_tokens(totalTokens)} tokens '
                      'this month. Tap an account to change its limit or '
                      'block it.',
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

String _tokens(int n) {
  if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}k';
  return '$n';
}

class _UsageTile extends StatelessWidget {
  const _UsageTile({
    required this.usage,
    required this.globalDaily,
    required this.onTap,
  });

  final AiAccountUsage usage;
  final int globalDaily;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final limit = usage.dailyLimit ?? globalDaily;
    final custom = usage.dailyLimit != null ? ' (custom)' : '';
    return GroupTile(
      icon: usage.blocked ? Icons.block_rounded : Icons.person_outline_rounded,
      destructive: usage.blocked,
      title: usage.email,
      subtitle: usage.blocked
          ? 'Blocked · ${usage.usedMonth} this month'
          : 'Today ${usage.usedToday}/$limit$custom · '
              'month ${usage.usedMonth} · ${_tokens(usage.tokensMonth)} tokens',
      trailing: !usage.isPremium
          ? Text('Free',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant))
          : null,
      onTap: onTap,
    );
  }
}

class _NumberRow extends StatelessWidget {
  const _NumberRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  Future<void> _edit(BuildContext context) async {
    final v = await showDialog<int>(
      context: context,
      builder: (_) =>
          _NumberDialog(title: title, initial: value, min: min, max: max),
    );
    if (v != null && v != value) onChanged(v);
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return GroupTile(
      icon: icon,
      title: title,
      subtitle: subtitle,
      showChevron: false,
      trailing: Text('$value',
          style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      onTap: () => _edit(context),
    );
  }
}

class _NumberDialog extends StatefulWidget {
  const _NumberDialog({
    required this.title,
    required this.initial,
    required this.min,
    required this.max,
  });

  final String title;
  final int initial;
  final int min;
  final int max;

  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  late final _ctrl = TextEditingController(text: '${widget.initial}');
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final v = int.tryParse(_ctrl.text.trim());
    if (v == null || v < widget.min || v > widget.max) {
      setState(() => _error = 'Between ${widget.min} and ${widget.max}');
      return;
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(errorText: _error),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('OK')),
      ],
    );
  }
}

class _AccountAiDialog extends StatefulWidget {
  const _AccountAiDialog({required this.account, required this.globalDaily});

  final AiAccountUsage account;
  final int globalDaily;

  @override
  State<_AccountAiDialog> createState() => _AccountAiDialogState();
}

class _AccountAiDialogState extends State<_AccountAiDialog> {
  late bool _blocked = widget.account.blocked;
  late bool _custom = widget.account.dailyLimit != null;
  late final _ctrl = TextEditingController(
      text: '${widget.account.dailyLimit ?? widget.globalDaily}');
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    int? limit;
    if (_custom) {
      limit = int.tryParse(_ctrl.text.trim());
      if (limit == null || limit < 0 || limit > 500) {
        setState(() => _error = 'Between 0 and 500');
        return;
      }
    }
    Navigator.pop(context, (limit: limit, blocked: _blocked));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(widget.account.email,
          maxLines: 1, overflow: TextOverflow.ellipsis),
      contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwitchListTile(
            title: const Text('Block AI'),
            subtitle:
                const Text('For misuse; the rest of the app keeps working'),
            value: _blocked,
            activeThumbColor: cs.error,
            onChanged: (v) => setState(() => _blocked = v),
          ),
          SwitchListTile(
            title: const Text('Custom daily limit'),
            subtitle: Text('Otherwise ${widget.globalDaily} a day'),
            value: _custom,
            onChanged: (v) => setState(() => _custom = v),
          ),
          if (_custom)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                controller: _ctrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'Requests per day',
                  errorText: _error,
                ),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}
