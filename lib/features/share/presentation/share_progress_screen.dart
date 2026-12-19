import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/gamification/gamification_service.dart';
import '../../../core/layout/adaptive_page.dart';
import '../../../core/layout/breakpoints.dart';
import '../../pet/providers/pet_provider.dart';
import '../../settings/providers/settings_provider.dart';
import '../domain/progress_stats.dart';
import '../domain/share_caption.dart';
import 'progress_card.dart';

/// Stats for the share card, read fresh each time the screen opens.
final progressStatsProvider = FutureProvider.autoDispose
    .family<ProgressStats, SharePeriod>(
        (ref, period) => GamificationService.instance.progressFor(period));

/// Turns today's, this week's or this month's progress into an image and a
/// caption, then hands both to the system share sheet or saves the image.
class ShareProgressScreen extends ConsumerStatefulWidget {
  const ShareProgressScreen({super.key, this.initialPeriod = SharePeriod.day});

  final SharePeriod initialPeriod;

  @override
  ConsumerState<ShareProgressScreen> createState() =>
      _ShareProgressScreenState();
}

class _ShareProgressScreenState extends ConsumerState<ShareProgressScreen> {
  late SharePeriod _period = widget.initialPeriod;
  ShareFormat _format = ShareFormat.story;
  bool _showNames = false;
  bool _busy = false;
  final _cardKey = GlobalKey();

  /// The card as PNG bytes at 3x: 1080×1920 or 1080×1080.
  Future<Uint8List?> _capture() async {
    final boundary =
        _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  String get _fileName =>
      'roadmapx_${_period.name}_${DateTime.now().millisecondsSinceEpoch}';

  Future<void> _share(ProgressStats stats) async {
    setState(() => _busy = true);
    try {
      final bytes = await _capture();
      if (bytes == null) return;
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$_fileName.png');
      await file.writeAsBytes(bytes);
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: 'image/png')],
        text: shareCaption(
          stats,
          pet: ref.read(petViewProvider),
          showHabitNames: _showNames,
        ),
        sharePositionOrigin:
            box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ));
    } catch (e) {
      _toast('Could not share: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final bytes = await _capture();
      if (bytes == null) return;
      if (!await Gal.hasPermission() && !await Gal.requestPermission()) {
        _toast('Allow photo access to save the image.');
        return;
      }
      await Gal.putImageBytes(bytes, name: _fileName, album: 'RoadmapX');
      HapticFeedback.lightImpact();
      _toast('Saved to your photos');
    } on GalException catch (e) {
      _toast('Could not save: ${e.type.message}');
    } catch (e) {
      _toast('Could not save: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final statsAsync = ref.watch(progressStatsProvider(_period));
    final pet = ref.watch(petViewProvider);
    final userName = ref.watch(settingsProvider).valueOrNull?.userName;
    final stats = statsAsync.valueOrNull;

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        backgroundColor: cs.surface,
        title: const Text('Share progress'),
      ),
      body: AdaptivePage(
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                    context.pageGutter, 4, context.pageGutter, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<SharePeriod>(
                    showSelectedIcon: false,
                    segments: [
                      for (final p in SharePeriod.values)
                        ButtonSegment(
                          value: p,
                          // Shrinks a little instead of wrapping "This
                          // week" onto two lines on a narrow screen.
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(p.label, maxLines: 1),
                          ),
                        ),
                    ],
                    selected: {_period},
                    onSelectionChanged: (s) =>
                        setState(() => _period = s.first),
                  ),
                ),
              ),
              // ── Preview ───────────────────────────────
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: context.pageGutter),
                  child: statsAsync.when(
                    skipLoadingOnReload: true,
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (e, _) =>
                        Center(child: Text('Could not load progress: $e')),
                    data: (stats) => Center(
                      child: FittedBox(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.18),
                                blurRadius: 24,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: RepaintBoundary(
                              key: _cardKey,
                              child: ProgressCard(
                                stats: stats,
                                format: _format,
                                pet: pet,
                                userName: userName,
                                showHabitNames: _showNames,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // ── Options and actions ───────────────────
              Padding(
                padding: EdgeInsets.fromLTRB(
                    context.pageGutter, 12, context.pageGutter, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LayoutBuilder(builder: (context, box) {
                      final format = SegmentedButton<ShareFormat>(
                        showSelectedIcon: false,
                        style: const ButtonStyle(
                            visualDensity: VisualDensity.compact),
                        segments: const [
                          // Text only: with icons the labels wrapped
                          // on a phone-width screen.
                          ButtonSegment(
                            value: ShareFormat.story,
                            label: Text('Story', maxLines: 1, softWrap: false),
                          ),
                          ButtonSegment(
                            value: ShareFormat.square,
                            label: Text('Square', maxLines: 1, softWrap: false),
                          ),
                        ],
                        selected: {_format},
                        onSelectionChanged: (s) =>
                            setState(() => _format = s.first),
                      );
                      // Label and switch as one tap target, so the switch
                      // can never be pushed off a narrow screen.
                      final names = InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => setState(() => _showNames = !_showNames),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('Habit names', style: tt.labelLarge),
                              Transform.scale(
                                scale: 0.85,
                                child: Switch(
                                  value: _showNames,
                                  onChanged: (v) =>
                                      setState(() => _showNames = v),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                      // Stacked on a narrow or zoomed screen, where side by
                      // side squeezed "Story" to a letter per line.
                      if (box.maxWidth < 340) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            format,
                            const SizedBox(height: 4),
                            Align(
                                alignment: Alignment.centerRight, child: names),
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: format),
                          const SizedBox(width: 12),
                          names,
                        ],
                      );
                    }),
                    if (stats != null && stats.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Nothing ticked off yet — share anyway, or come '
                          'back after a habit or two.',
                          style: tt.bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busy || stats == null ? null : _save,
                            icon: const Icon(Icons.download_rounded),
                            label: const Text('Save image'),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _busy || stats == null
                                ? null
                                : () => _share(stats),
                            icon: const Icon(Icons.ios_share_rounded),
                            label: const Text('Share'),
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
