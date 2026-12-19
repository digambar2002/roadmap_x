// Responsiveness audit: renders every main screen of the real app, with
// realistic sample data, on small phones and with large accessibility text,
// and fails on any layout overflow (the yellow-and-black stripes).
//
// Run with:
//   flutter test test/responsive_audit_test.dart --dart-define=SEED_SAMPLE_DATA=true
// Add --dart-define=AUDIT_SHOTS=true to also write a PNG of every screen to
// build/responsive_audit/ for a visual check.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:isar_community/isar.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager_platform_interface/workmanager_platform_interface.dart';

import 'package:roadmap_x/core/db/isar_service.dart';
import 'package:roadmap_x/core/dev/sample_data.dart';
import 'package:roadmap_x/core/models/models.dart';
import 'package:roadmap_x/core/router/app_router.dart';
import 'package:roadmap_x/core/services/onboarding.dart';
import 'package:roadmap_x/core/services/shared_preferences_provider.dart';
import 'package:roadmap_x/core/theme/app_theme.dart';

/// A device as the user sees it: logical size and the system text size.
typedef Device = ({String name, Size size, double text});

const devices = <Device>[
  // Old / budget phones.
  (name: 'small-320', size: Size(320, 568), text: 1.0),
  // A normal phone with the font size turned up one or two notches.
  (name: 'phone-360-text130', size: Size(360, 740), text: 1.3),
  // "Display size: Largest" on a modern phone shrinks the logical width.
  (name: 'zoomed-320-text150', size: Size(320, 640), text: 1.5),
  // Largest display and largest font together (Android allows up to 200%).
  (name: 'zoomed-320-text200', size: Size(320, 640), text: 2.0),
  // Smallest real case: "Display size: Largest" on a compact phone.
  (name: 'tiny-300-text130', size: Size(300, 600), text: 1.3),
  // Plain modern phone, the reference.
  (name: 'phone-412', size: Size(412, 915), text: 1.0),
];

const shots = bool.fromEnvironment('AUDIT_SHOTS');

Future<void> _loadFonts() async {
  final outfit = File('test/fonts/Outfit.ttf').readAsBytesSync();
  final data = ByteData.view(outfit.buffer);
  // google_fonts names each weight as its own family: Outfit_regular,
  // Outfit_500, Outfit_700italic and so on.
  final families = <String>['Outfit', 'Outfit_regular', 'Outfit_italic'];
  for (var w = 100; w <= 900; w += 100) {
    if (w == 400) continue;
    families
      ..add('Outfit_$w')
      ..add('Outfit_${w}italic');
  }
  for (final f in families) {
    await (FontLoader(f)..addFont(Future.value(data))).load();
  }
  // flutter_tester sits in <sdk>/bin/cache/artifacts/engine/<platform>/.
  final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
  final icons =
      File('${artifacts.path}/material_fonts/materialicons-regular.otf');
  if (icons.existsSync()) {
    final bytes = icons.readAsBytesSync();
    await (FontLoader('MaterialIcons')
          ..addFont(Future.value(ByteData.view(bytes.buffer))))
        .load();
  }
  final roboto = File('${artifacts.path}/material_fonts/roboto-regular.ttf');
  if (roboto.existsSync()) {
    final bytes = roboto.readAsBytesSync();
    await (FontLoader('Roboto')
          ..addFont(Future.value(ByteData.view(bytes.buffer))))
        .load();
  }
}

class _NoWork extends WorkmanagerPlatform with MockPlatformInterfaceMixin {
  @override
  Future<void> cancelByTag(String tag) async {}
  @override
  Future<void> cancelByUniqueName(String uniqueName) async {}
  @override
  Future<void> cancelAll() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// google_fonts looks in the app-support folder for fonts it downloaded
/// earlier, by family, weight and file hash. Putting the real Outfit font
/// there under those names lets text render with its true width, offline.
class _Paths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _Paths(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
  @override
  Future<String?> getTemporaryPath() async => dir;
}

const _outfitHashes = {
  'Outfit_100':
      '7862cd4b53431575b32ae6509a15cb714d274bde8088481d858a1795cd7b7c0e',
  'Outfit_200':
      'ffb3337923f8f928ad02b0ed5170bc6d3f57595453b0e8fd2d822552c06fd9eb',
  'Outfit_300':
      'd50dc4a5ec5b238e67bd0ca121356315cec4f7bceaebb9cc68b3c7b88be34427',
  'Outfit_regular':
      'b667551a8e7d406c089cb2fdf754f2fddfb1dc256a33fcc06c690965c6b9d5d7',
  'Outfit_500':
      '593c02128a0077461e58f5c86a2432a3894ad365c8302f13120fc17b2c4aad88',
  'Outfit_600':
      '3b9c6753e282f674c8acfa64c24eba2057c1c123830595cba4e3adbf8c5e9f24',
  'Outfit_700':
      '8d3a851bbdbcef9f4e7bbee2ffdb74271a80d745c40dbb68888e5759d5976477',
  'Outfit_800':
      '95f91a67031e82a8ddcdbac44fcf4fff74e58f1e017f1759f90087390922f14a',
  'Outfit_900':
      'f1d36e271d33f7c75eca8ea0c0192635ae255c4b0d39fb5a49779f42a53bcdb7',
};

void main() {
  late Directory dir;
  late Isar isar;
  late SharedPreferences prefs;
  late int goalId;

  // One seeded database per run. Only the first screen of a run reliably
  // gets its data (a screen can leave a write waiting on a timer from its
  // finished test), so tool/responsive_audit.sh runs each screen alone.
  var run = 0;
  Future<void> freshData() async {
    run++;
    dir = await Directory.systemTemp.createTemp('roadmapx_audit');
    isar = await Isar.open(
      [
        GoalSchema,
        MilestoneSchema,
        TaskSchema,
        ScheduleItemSchema,
        HabitSchema,
        HabitCheckinSchema,
        ScheduleCompletionSchema,
        AppSettingSchema,
      ],
      directory: dir.path,
      name: 'audit_$run',
    );
    IsarService.instance.overrideForTesting(isar);
    SharedPreferences.setMockInitialValues({
      Onboarding.completedKey: true,
      'theme_mode': 'dark',
    });
    prefs = await SharedPreferences.getInstance();
    await SampleData.seedIfRequested(prefs);
    final goals = await isar.goals.where().findAll();
    // The goal with the longest name is the hardest to fit.
    goals.sort((a, b) => b.name.length.compareTo(a.name.length));
    goalId = goals.first.id;
  }

  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // Plugins have no native side in tests; answer every call with nothing.
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in const [
      'dexterous.com/flutter/local_notifications',
      'home_widget',
      'flutter_timezone',
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
      'roadmapx/share',
      'dev.fluttercommunity.plus/share',
      'plugins.flutter.io/url_launcher',
      'be.tramckrijte.workmanager/foreground_channel_work_manager',
      'plugins.it_nomads.com/flutter_secure_storage',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(channel), (call) async {
        final m = call.method;
        if (m == 'initialize' || m.startsWith('requestPermission')) return true;
        if (m.contains('ending') || m.contains('ctive')) return <Object>[];
        if (m == 'getLocalTimezone') return 'UTC';
        return null;
      });
    }
    WorkmanagerPlatform.instance = _NoWork();
    final support = await Directory.systemTemp.createTemp('roadmapx_fonts');
    for (final e in _outfitHashes.entries) {
      File('test/fonts/Outfit.ttf')
          .copySync('${support.path}/${e.key}_${e.value}.ttf');
    }
    PathProviderPlatform.instance = _Paths(support.path);
    await Isar.initializeIsarCore(download: true);
    await _loadFonts();
    expect(SampleData.enabled, isTrue,
        reason: 'run with --dart-define=SEED_SAMPLE_DATA=true');
    await freshData();
  });

  // The databases stay open to the end: the screens keep watchers on them
  // and closing waits for those. They live in the system temp folder.

  final routes = <String>[
    '/today',
    '/goals',
    '/goals/:id',
    '/habits',
    '/pet',
    '/me',
    '/tasks',
    '/analytics',
    '/schedule',
    '/settings',
    '/premium',
    '/share',
    '/focus-timer',
    '/sign-in',
  ];

  final problems = <String>[];

  tearDownAll(() {
    final out = File('build/responsive_audit/report.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync(problems.join('\n'));
    // ignore: avoid_print
    print('\n${problems.length} layout problems. Report: ${out.path}');
  });

  for (final device in devices) {
    for (final route in routes) {
      testWidgets('${device.name} $route', (tester) async {
        tester.view.physicalSize = device.size * 3;
        tester.view.devicePixelRatio = 3;
        tester.platformDispatcher.textScaleFactorTestValue = device.text;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final errors = <String>[];
        final previous = FlutterError.onError;
        FlutterError.onError = (details) {
          final text = details.exceptionAsString();
          if (text.contains('overflowed') ||
              text.contains('RenderFlex') ||
              text.contains('RenderBox was not laid out')) {
            // "The relevant error-causing widget was: Row Row:file:///…"
            final full = details.toString();
            final m = RegExp(r'error-causing widget was:\s*\n?\s*(.+?)\n')
                .firstMatch(full);
            final where = (m?.group(1) ?? '')
                .replaceAll(RegExp(r'file:///[^ ]*?/lib/'), 'lib/')
                .trim();
            errors.add('${text.split('\n').first} $where');
            File('build/responsive_audit/details.txt')
              ..createSync(recursive: true)
              ..writeAsStringSync('\n\n######## $route\n$full',
                  mode: FileMode.append);
          }
        };
        addTearDown(() => FlutterError.onError = previous);

        final path = route.replaceFirst(':id', '$goalId');
        final key = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
            child: Consumer(builder: (context, ref, _) {
              final router = ref.watch(appRouterProvider);
              return RepaintBoundary(
                key: key,
                child: MaterialApp.router(
                  debugShowCheckedModeBanner: false,
                  theme: AppTheme.light,
                  darkTheme: AppTheme.buildDark(DarkModeStyle.fromKey(null)),
                  themeMode: ThemeMode.dark,
                  routerConfig: router,
                  // Same limit as the real app (main.dart).
                  builder: (context, child) =>
                      MediaQuery.withClampedTextScaling(
                    maxScaleFactor: AppTheme.maxTextScale,
                    child: child!,
                  ),
                ),
              );
            }),
          ),
        );
        final router =
            GoRouter.of(tester.element(find.byType(Navigator).first));
        await tester.pump();
        // The app opens on Today first; only count what the target shows.
        if (path != '/today') errors.clear();
        router.go(path);
        // Isar answers on real I/O, outside the fake clock.
        // Wait for the data, not a fixed time: a page counts as loaded
        // once no centred loading spinner is left (about 10 s at most).
        final loading = find.descendant(
            of: find.byType(Center),
            matching: find.byType(CircularProgressIndicator));
        for (var i = 0; i < 60; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 150)));
          await tester.pump(const Duration(milliseconds: 200));
          if (i >= 4 && loading.evaluate().isEmpty) break;
        }

        if (const bool.fromEnvironment('AUDIT_DEBUG')) {
          for (final e in find.byType(CircularProgressIndicator).evaluate()) {
            // ignore: avoid_print
            print('SPINNER ${e.debugGetCreatorChain(14)}');
          }
        }
        if (shots) {
          await tester.runAsync(() async {
            final boundary = key.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
            final image = await boundary.toImage(pixelRatio: 1);
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            final name =
                '${device.name}${route.replaceAll('/', '_').replaceAll(':', '')}';
            File('build/responsive_audit/$name.png')
              ..createSync(recursive: true)
              ..writeAsBytesSync(png!.buffer.asUint8List());
          });
        }

        // Swallow anything the framework kept for takeException so one bad
        // screen does not hide the next.
        final pending = tester.takeException();
        if (pending != null && errors.isEmpty) {
          final s = pending.toString();
          if (s.contains('overflowed')) errors.add(s.split('\n').first);
        }
        for (final e in errors.toSet()) {
          problems.add('[${device.name}] $route: $e');
        }
        // Leave the page so timers and animations stop.
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }
}
