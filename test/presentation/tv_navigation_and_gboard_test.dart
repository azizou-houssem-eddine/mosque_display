import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mosque_display/core/providers/display_provider.dart';
import 'package:mosque_display/core/services/tv_input_bridge.dart';
import 'package:mosque_display/core/theme/app_theme.dart';
import 'package:mosque_display/data/models/commune.dart';
import 'package:mosque_display/data/models/mosque_settings.dart';
import 'package:mosque_display/data/models/prayer_offsets.dart';
import 'package:mosque_display/data/models/prayer_schedule.dart';
import 'package:mosque_display/data/models/wilaya.dart';
import 'package:mosque_display/data/repositories/prayer_repository.dart';
import 'package:mosque_display/main.dart';
import 'package:mosque_display/ui/screens/adhkar_carousel_screen.dart';
import 'package:mosque_display/ui/screens/dua_showcase_screen.dart';
import 'package:mosque_display/ui/screens/iqamah_countdown_screen.dart';
import 'package:mosque_display/ui/screens/jumuah_khutbah_screen.dart';
import 'package:mosque_display/ui/screens/salat_blackout_screen.dart';
import 'package:mosque_display/ui/screens/settings_screen.dart';
import 'package:mosque_display/ui/widgets/qr_pairing_dialog.dart';
import 'package:mosque_display/ui/widgets/simulation_control_dialog.dart';
import 'package:mosque_display/ui/widgets/tv_text_field.dart';

class _FakePrayerRepo implements IPrayerRepository {
  @override
  Future<List<Wilaya>> getAllWilayas() async => algerianWilayas;

  @override
  Future<PrayerSchedule> getPrayerTimes({
    required int wilayaCode,
    Commune? commune,
    required DateTime date,
    PrayerOffsets offsets = const PrayerOffsets(),
  }) async {
    return PrayerSchedule(
      fajr: DateTime(date.year, date.month, date.day, 5, 20),
      sunrise: DateTime(date.year, date.month, date.day, 6, 45),
      dhuhr: DateTime(date.year, date.month, date.day, 12, 35),
      asr: DateTime(date.year, date.month, date.day, 15, 50),
      maghrib: DateTime(date.year, date.month, date.day, 18, 20),
      isha: DateTime(date.year, date.month, date.day, 19, 45),
    ).applyOffsets(offsets);
  }

  @override
  Future<List<Commune>> getCommunesForWilaya(int wilayaCode) async => const [
        Commune(
          code: 1601,
          wilayaCode: 16,
          nameAr: 'الجزائر الوسطى',
          nameFr: 'Alger Centre',
          latitude: 36.75,
          longitude: 3.05,
        ),
        Commune(
          code: 1602,
          wilayaCode: 16,
          nameAr: 'سيدي امحمد',
          nameFr: "Sidi M'Hamed",
          latitude: 36.75,
          longitude: 3.05,
        ),
      ];

  @override
  Future<Commune?> getCommuneByCode(int communeCode) async => null;
}

Widget _wrapWithApp(
  Widget child, {
  required DisplayProvider provider,
  Size size = const Size(1280, 720),
}) {
  return MediaQuery(
    data: MediaQueryData(size: size),
    child: ChangeNotifierProvider<DisplayProvider>.value(
      value: provider,
      child: MaterialApp(
        theme: AppTheme.theme,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const tvChannel = MethodChannel('com.algeria.mosque_display/tv_input');
  late _FakePrayerRepo repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TvInputBridge.resetForTesting();
    repo = _FakePrayerRepo();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(tvChannel, null);
    TvInputBridge.resetForTesting();
  });

  group('TvTextField & Native Android TV Gboard Bridge', () {
    testWidgets(
      'Pressing Select / GameButtonA opens native TV EditText dialog and keeps focus on tv_input_wrapper',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          final recordedCalls = <MethodCall>[];
          String? confirmedValue;
          final controller = TextEditingController(text: 'البداية');
          addTearDown(controller.dispose);

          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(tvChannel, (call) async {
            recordedCalls.add(call);
            if (call.method == 'isTvDevice') return true;
            if (call.method == 'openTextInput') {
              return <String, dynamic>{
                'confirmed': true,
                'text': 'المسجد الكبير',
              };
            }
            return null;
          });

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.theme,
              home: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(24),
                  child: TvTextField(
                    controller: controller,
                    dialogLabel: 'اسم المسجد',
                    hintText: 'اكتب القيمة هنا...',
                    onDialogConfirmed: (val) => confirmedValue = val,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final wrapperFinder = find.byWidgetPredicate(
            (w) => w is Focus && w.focusNode?.debugLabel == 'tv_input_wrapper',
          );
          expect(wrapperFinder, findsOneWidget);

          final wrapperNode = tester.widget<Focus>(wrapperFinder).focusNode!;
          wrapperNode.requestFocus();
          await tester.pump();
          expect(wrapperNode.hasPrimaryFocus, isTrue);

          // TextField's inner node must not steal traversal focus directly.
          final textField = tester.widget<TextField>(find.byType(TextField));
          expect(textField.focusNode!.skipTraversal, isTrue);

          await tester.sendKeyEvent(LogicalKeyboardKey.select);
          await tester.pumpAndSettle();

          expect(recordedCalls.any((c) => c.method == 'openTextInput'), isTrue);
          final openCall =
              recordedCalls.firstWhere((c) => c.method == 'openTextInput');
          final args = Map<String, dynamic>.from(openCall.arguments as Map);
          expect(args['label'], 'اسم المسجد');
          expect(args['initialText'], 'البداية');
          expect(args['actionType'], 'done');

          expect(controller.text, 'المسجد الكبير');
          expect(confirmedValue, 'المسجد الكبير');
          expect(wrapperNode.hasPrimaryFocus, isTrue);
          expect(textField.focusNode!.hasFocus, isFalse);

          // Also verify air-mouse / touch tap on Android TV delegates to native dialog.
          await tester.tap(find.byType(TextField));
          await tester.pumpAndSettle();
          expect(
            recordedCalls.where((c) => c.method == 'openTextInput').length,
            2,
          );
          expect(wrapperNode.hasPrimaryFocus, isTrue);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'Canceled native TV dialog preserves text and leaves focus on tv_input_wrapper',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          final controller = TextEditingController(text: 'النص الأصلي');
          addTearDown(controller.dispose);
          var confirmedCalled = false;

          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(tvChannel, (call) async {
            if (call.method == 'isTvDevice') return true;
            if (call.method == 'openTextInput') {
              return <String, dynamic>{
                'confirmed': false,
                'text': 'لن يحفظ',
              };
            }
            return null;
          });

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.theme,
              home: Scaffold(
                body: TvTextField(
                  controller: controller,
                  dialogLabel: 'بحث',
                  hintText: 'اكتب...',
                  onDialogConfirmed: (_) => confirmedCalled = true,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final wrapperNode = tester
              .widget<Focus>(
                find.byWidgetPredicate(
                  (w) =>
                      w is Focus &&
                      w.focusNode?.debugLabel == 'tv_input_wrapper',
                ),
              )
              .focusNode!;
          wrapperNode.requestFocus();
          await tester.pump();

          await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
          await tester.pumpAndSettle();

          expect(confirmedCalled, isFalse);
          expect(controller.text, 'النص الأصلي');
          expect(wrapperNode.hasPrimaryFocus, isTrue);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'Inline fallback focuses TextField on Select when native bridge throws MissingPluginException, and Escape restores focus to tv_input_wrapper (not null)',
      (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          tvChannel,
          (call) async => throw MissingPluginException(),
        );

        final controller = TextEditingController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.theme,
            home: Scaffold(
              body: TvTextField(
                controller: controller,
                dialogLabel: 'بحث',
                hintText: 'اكتب...',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final wrapperNode = tester
            .widget<Focus>(
              find.byWidgetPredicate(
                (w) =>
                    w is Focus && w.focusNode?.debugLabel == 'tv_input_wrapper',
              ),
            )
            .focusNode!;
        final textNode =
            tester.widget<TextField>(find.byType(TextField)).focusNode!;

        wrapperNode.requestFocus();
        await tester.pump();
        expect(wrapperNode.hasPrimaryFocus, isTrue);

        // Native bridge throws MissingPluginException -> falls back to inline TextField editing.
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();
        expect(textNode.hasFocus, isTrue);

        // Pressing Back / Escape must return focus to wrapper rather than null.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(textNode.hasFocus, isFalse);
        expect(wrapperNode.hasPrimaryFocus, isTrue);
        expect(FocusManager.instance.primaryFocus, equals(wrapperNode));
      },
    );

    testWidgets(
      'Emergency blackout transition closes any active native TV input dialog',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          var closeCalled = 0;

          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(tvChannel, (call) async {
            if (call.method == 'closeTextInput') {
              closeCalled++;
            }
            return null;
          });

          final provider = DisplayProvider(prayerRepo: repo);
          await provider.init();
          addTearDown(provider.dispose);

          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(size: Size(1280, 720)),
              child: ChangeNotifierProvider<DisplayProvider>.value(
                value: provider,
                child: const MosqueDisplayApp(),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 100));

          provider.simulateDisplayState(
            DisplayState.salatBlackout,
            customDuration: const Duration(seconds: 20),
          );
          await tester.pump(const Duration(milliseconds: 100));

          expect(closeCalled, greaterThanOrEqualTo(1));

          // Reset simulation before timer cleanup.
          provider.dismissActiveState();
          await tester.pump(const Duration(milliseconds: 100));
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  });

  group('SettingsScreen D-pad Isolation & Controls', () {
    testWidgets(
      'IndexedStack ExcludeFocus prevents offstage PinPage autofocus from stealing initial focus',
      (tester) async {
        final provider = DisplayProvider(prayerRepo: repo);
        await provider.init();
        addTearDown(provider.dispose);

        await tester.pumpWidget(
          _wrapWithApp(const SettingsScreen(), provider: provider),
        );
        await tester.pumpAndSettle();

        final primary = FocusManager.instance.primaryFocus;
        expect(primary, isNotNull);
        // Active focus should be within sidebar item 'الولاية', not offstage PIN numpad.
        final pinPrompt =
            find.textContaining('رمز PIN الحالي', skipOffstage: false);
        expect(pinPrompt, findsOneWidget);
        final pinElement = tester.element(pinPrompt);
        expect(
          Focus.of(pinElement).hasFocus,
          isFalse,
          reason:
              'Offstage PinPage inside IndexedStack must stay excluded from focus',
        );
      },
    );

    testWidgets(
      'Switching Wilaya -> Communes -> GoBack never orphans FocusManager.instance.primaryFocus',
      (tester) async {
        final provider = DisplayProvider(prayerRepo: repo);
        await provider.init();
        addTearDown(provider.dispose);

        await tester.pumpWidget(
          _wrapWithApp(const SettingsScreen(), provider: provider),
        );
        await tester.pumpAndSettle();

        // Tap visible first Wilaya tile ('01 - أدرار') to switch to Communes mode (_viewMode = 1).
        await tester.tap(find.textContaining('أدرار').first);
        await tester.pumpAndSettle();

        expect(find.text('← العودة لقائمة الولايات'), findsOneWidget);
        expect(FocusManager.instance.primaryFocus, isNotNull);

        // Press Back to return from Communes list to Wilayas list (_viewMode = 0).
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.text('← العودة لقائمة الولايات'), findsNothing);
        expect(FocusManager.instance.primaryFocus, isNotNull);
        expect(FocusManager.instance.primaryFocus?.context, isNotNull);
      },
    );

    testWidgets(
      'ToggleRow has single focus stop (Switch excluded) and activates via Select / Space / GameButtonA; NumberStepper consumes ArrowLeft at min boundary',
      (tester) async {
        final provider = DisplayProvider(
          prayerRepo: repo,
          initialSettings: const MosqueSettings(
            blackoutDurationMinutes: 6,
            blackoutDimMode: false,
          ),
        );
        await provider.init();
        addTearDown(provider.dispose);

        await tester.pumpWidget(
          _wrapWithApp(const SettingsScreen(), provider: provider),
        );
        await tester.pumpAndSettle();

        // Navigate to 'صلاة الجماعة' page which holds both NumberStepper and ToggleRow.
        await tester.tap(find.text('صلاة الجماعة'));
        await tester.pumpAndSettle();

        final stepperFocus = Focus.of(
          tester.element(find.text('مدة الصلاة (دقيقة)')),
        );
        stepperFocus.requestFocus();
        await tester.pump();
        expect(stepperFocus.hasPrimaryFocus, isTrue);

        // Decrement from 6 -> 5 (min boundary).
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(provider.settings.blackoutDurationMinutes, 5);
        expect(stepperFocus.hasPrimaryFocus, isTrue);

        // Pressing ArrowLeft again at min boundary must be consumed cleanly.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(provider.settings.blackoutDurationMinutes, 5);
        expect(stepperFocus.hasPrimaryFocus, isTrue);

        // Increment with NumpadAdd / Equal.
        await tester.sendKeyEvent(LogicalKeyboardKey.numpadAdd);
        await tester.pump();
        expect(provider.settings.blackoutDurationMinutes, 6);

        // Verify Switch inside ToggleRow does not add a duplicate focus stop.
        final excludeFocusAncestor = find.ancestor(
          of: find.byType(Switch).first,
          matching: find.byType(ExcludeFocus),
        );
        expect(excludeFocusAncestor, findsWidgets);

        final toggleFocus = Focus.of(
          tester.element(find.text('وضع خافت (بدلاً من الإسود الكامل)')),
        );
        toggleFocus.requestFocus();
        await tester.pump();
        expect(toggleFocus.hasPrimaryFocus, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pump();
        expect(provider.settings.blackoutDimMode, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(provider.settings.blackoutDimMode, isFalse);

        await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
        await tester.pump();
        expect(provider.settings.blackoutDimMode, isTrue);
      },
    );
  });

  group('Secondary Screens & Dialogs Remote Key Handling', () {
    testWidgets(
      'JumuahKhutbahScreen activates focused Exit button instead of entering blackout; Select on root Focus enters blackout',
      (tester) async {
        final provider = DisplayProvider(prayerRepo: repo);
        await provider.init();
        addTearDown(provider.dispose);

        provider.simulateDisplayState(DisplayState.jumuahKhutbah);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(1280, 720)),
            child: ChangeNotifierProvider<DisplayProvider>.value(
              value: provider,
              child: MaterialApp(
                theme: AppTheme.theme,
                builder: (context, child) {
                  return Shortcuts(
                    shortcuts: const <ShortcutActivator, Intent>{
                      SingleActivator(LogicalKeyboardKey.select):
                          ActivateIntent(),
                      SingleActivator(LogicalKeyboardKey.numpadEnter):
                          ActivateIntent(),
                      SingleActivator(LogicalKeyboardKey.gameButtonA):
                          ActivateIntent(),
                    },
                    child: child ?? const SizedBox.shrink(),
                  );
                },
                home: const JumuahKhutbahScreen(),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // Focus Exit button and press Select -> must dismiss active state, NOT enterBlackout!
        final exitFinder = find.textContaining('إنهاء المحاكاة');
        expect(exitFinder, findsOneWidget);
        Focus.of(tester.element(exitFinder)).requestFocus();
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pump(const Duration(milliseconds: 100));
        expect(provider.displayState, DisplayState.standard);

        // Now mount a fresh JumuahKhutbahScreen (root Focus autofocus=true) and press GameButtonA -> enters blackout.
        provider.simulateDisplayState(DisplayState.jumuahKhutbah);
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(1280, 720)),
            child: ChangeNotifierProvider<DisplayProvider>.value(
              value: provider,
              child: MaterialApp(
                theme: AppTheme.theme,
                home: const JumuahKhutbahScreen(key: ValueKey('jumuah_root')),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
        await tester.pump(const Duration(milliseconds: 100));
        expect(provider.displayState, DisplayState.salatBlackout);
      },
    );

    testWidgets(
      'IqamahCountdownScreen, SalatBlackoutScreen, and AdhkarCarouselScreen handle Escape / KeyT / PageDown cleanly',
      (tester) async {
        final provider = DisplayProvider(prayerRepo: repo);
        await provider.init();
        addTearDown(provider.dispose);

        provider.simulateDisplayState(
          DisplayState.iqamahCountdown,
          customDuration: const Duration(seconds: 30),
        );
        await tester.pumpWidget(
          _wrapWithApp(const IqamahCountdownScreen(), provider: provider),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 50));
        expect(provider.displayState, DisplayState.standard);

        provider.simulateDisplayState(
          DisplayState.salatBlackout,
          customDuration: const Duration(seconds: 30),
        );
        await tester.pumpWidget(
          _wrapWithApp(const SalatBlackoutScreen(), provider: provider),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
        await tester.pump(const Duration(milliseconds: 50));
        expect(provider.displayState, DisplayState.standard);

        provider.simulateDisplayState(DisplayState.postSalatAdhkar);
        await tester.pumpWidget(
          _wrapWithApp(const AdhkarCarouselScreen(), provider: provider),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 50));
        expect(provider.displayState, DisplayState.standard);
      },
    );

    testWidgets(
      'DuaShowcaseScreen avoids competing autofocus and does not hijack Space when button is focused',
      (tester) async {
        final provider = DisplayProvider(prayerRepo: repo);
        await provider.init();
        addTearDown(provider.dispose);

        await tester.pumpWidget(
          _wrapWithApp(const DuaShowcaseScreen(), provider: provider),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // Only the screen root Focus has autofocus: true; 'التالي' ElevatedButton does not.
        final nextBtnFinder = find.text('التالي');
        expect(nextBtnFinder, findsOneWidget);
        final nextFocus = Focus.of(tester.element(nextBtnFinder));
        expect(nextFocus.hasPrimaryFocus, isFalse);

        // Explicitly focus 'التالي' and press Space -> activates button (advances counter),
        // without activating auto-play toggle ('تشغيل التبديل التلقائي' stays visible).
        nextFocus.requestFocus();
        await tester.pump();
        expect(find.textContaining('1 / '), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.textContaining('2 / '), findsOneWidget);
        expect(find.textContaining('تشغيل التبديل التلقائي'), findsOneWidget);
      },
    );

    testWidgets(
      'QrPairingDialog and SimulationControlDialog focus real buttons directly and dismiss via Escape / GoBack',
      (tester) async {
        final provider = DisplayProvider(prayerRepo: repo);
        await provider.init();
        addTearDown(provider.dispose);

        // 1. QrPairingDialog
        await tester.pumpWidget(
          _wrapWithApp(
            Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => QrPairingDialog.show(context),
                child: const Text('open_qr'),
              ),
            ),
            provider: provider,
          ),
        );
        await tester.tap(find.text('open_qr'));
        await tester.pump(const Duration(milliseconds: 150));

        final qrCloseText = find.text('إغلاق والعودة للشاشة (Esc / Q)');
        expect(qrCloseText, findsOneWidget);
        expect(
          Focus.of(tester.element(qrCloseText)).hasFocus,
          isTrue,
          reason:
              'QrPairingDialog should place initial focus directly on close button',
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.byType(QrPairingDialog), findsNothing);

        // 2. SimulationControlDialog
        await tester.pumpWidget(
          _wrapWithApp(
            Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => SimulationControlDialog.show(context),
                child: const Text('open_sim'),
              ),
            ),
            provider: provider,
          ),
        );
        await tester.tap(find.text('open_sim'));
        await tester.pump(const Duration(milliseconds: 150));

        final firstSimBtn = find.text('الوضع القياسي (الشاشة الرئيسية)');
        expect(firstSimBtn, findsOneWidget);
        expect(
          Focus.of(tester.element(firstSimBtn)).hasFocus,
          isTrue,
          reason:
              'SimulationControlDialog should focus first simulation option immediately',
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.byType(SimulationControlDialog), findsNothing);
      },
    );

    testWidgets(
      'SettingsScreen 2-pane D-pad navigation moves Sidebar -> Content on ArrowLeft and Content -> Sidebar on ArrowRight without focus loss',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final provider = DisplayProvider(
          prayerRepo: repo,
          initialSettings: const MosqueSettings(remoteAdminEnabled: false),
        );
        await provider.init();
        addTearDown(provider.dispose);

        await tester.pumpWidget(
          _wrapWithApp(const SettingsScreen(), provider: provider),
        );
        await tester.pumpAndSettle();

        // Focus 'تأخير الإقامة' in the sidebar and press ArrowLeft to enter _IqamahPage
        final iqamahSidebar = Focus.of(tester.element(find.text('تأخير الإقامة')));
        iqamahSidebar.requestFocus();
        await tester.pumpAndSettle();
        expect(iqamahSidebar.hasPrimaryFocus, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pumpAndSettle();

        // Focus must land directly on the first stepper ('الفجر'), NOT on an invisible root Focus
        final fajrStepperFocus = Focus.of(tester.element(find.text('الفجر')));
        expect(
          fajrStepperFocus.hasPrimaryFocus,
          isTrue,
          reason: 'ArrowLeft from sidebar item must focus first setting control in active page',
        );

        // Return to sidebar via the header 'القائمة' chip
        final returnChipFocus = Focus.of(tester.element(find.text('القائمة')));
        returnChipFocus.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(
          iqamahSidebar.hasPrimaryFocus,
          isTrue,
          reason: 'Activating/ArrowRight on القائمة chip must return focus to active sidebar tab',
        );

        // Switch to 'صلاة الجماعة', focus ToggleRow, press ArrowRight -> snaps back to sidebar
        final blackoutSidebar = Focus.of(tester.element(find.text('صلاة الجماعة')));
        blackoutSidebar.requestFocus();
        await tester.pumpAndSettle();

        final toggleFocus = Focus.of(
          tester.element(find.text('وضع خافت (بدلاً من الإسود الكامل)')),
        );
        toggleFocus.requestFocus();
        await tester.pump();
        expect(toggleFocus.hasPrimaryFocus, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(
          blackoutSidebar.hasPrimaryFocus,
          isTrue,
          reason: 'ArrowRight from content pane control must return focus to active sidebar item',
        );
      },
    );
  });
}
