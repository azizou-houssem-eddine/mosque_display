import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/providers/display_provider.dart';
import '../../data/models/prayer_schedule.dart';

/// Iqamah Countdown Screen — High-visibility mosque TV layout.
/// Pure black canvas, single-line Arabic header, giant edge-to-edge MM:SS digits,
/// and bottom 5-prayer reference strip with active prayer pill highlight.
class IqamahCountdownScreen extends StatefulWidget {
  const IqamahCountdownScreen({super.key});

  @override
  State<IqamahCountdownScreen> createState() => _IqamahCountdownScreenState();
}

class _IqamahCountdownScreenState extends State<IqamahCountdownScreen> {
  final FocusNode _focusNode = FocusNode();

  static const List<Prayer> _obligatoryPrayers = [
    Prayer.fajr,
    Prayer.dhuhr,
    Prayer.asr,
    Prayer.maghrib,
    Prayer.isha,
  ];

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  static String _formatHourMin(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DisplayProvider>();
    final themePalette = AppTheme.getThemePalette(provider.settings.colorTheme);
    final isAdhanAlert = provider.displayState == DisplayState.adhanAlert;
    final isIqamah = provider.displayState == DisplayState.iqamahCountdown;

    final remaining =
        isIqamah ? provider.iqamahRemaining : const Duration(seconds: 90);
    final isFinalMinute = isIqamah && remaining.inSeconds <= 60;
    final prayerName = provider.activePrayer?.nameAr ?? '';
    final schedule = provider.todaySchedule;

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          final key = event.logicalKey;
          if (key == LogicalKeyboardKey.escape ||
              key == LogicalKeyboardKey.goBack ||
              key == LogicalKeyboardKey.browserBack ||
              key == LogicalKeyboardKey.keyT ||
              key == LogicalKeyboardKey.keyS) {
            provider.dismissActiveState();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final scale = ScreenScale.of(
                    context,
                    customScale: provider.settings.uiScaleFactor,
                  );
                  final horizontalPad = scale.scaleLayout(48, min: 16, max: 96);
                  final topPad = scale.scaleLayout(28, min: 10, max: 56);
                  final bottomPad = scale.scaleLayout(20, min: 8, max: 44);

                  return Padding(
                    padding: EdgeInsets.fromLTRB(
                      horizontalPad,
                      topPad,
                      horizontalPad,
                      bottomPad,
                    ),
                    child: Column(
                      children: [
                        // ── 1. Top Single-Line Header ────────────────────────
                        _buildHeader(
                          isAdhanAlert: isAdhanAlert,
                          prayerName: prayerName,
                          scale: scale,
                        ),

                        // ── 2. Giant Edge-to-Edge Countdown / Adhan Hero ─────
                        Expanded(
                          child: Center(
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                vertical: scale.scaleLayout(8, min: 4, max: 20),
                              ),
                              child: isAdhanAlert
                                  ? _AdhanPulseHero(
                                      prayerName: prayerName,
                                      accentColor: themePalette.goldPrimary,
                                    )
                                  : _buildGiantCountdown(
                                      remaining: remaining,
                                      isFinalMinute: isFinalMinute,
                                      accentColor: themePalette.goldPrimary,
                                    ),
                            ),
                          ),
                        ),

                        // ── Optional Final-Minute Congregation Reminder ──────
                        if (isFinalMinute) ...[
                          _buildFinalMinuteBanner(
                            scale: scale,
                            accentColor: themePalette.goldPrimary,
                          ),
                          SizedBox(
                            height: scale.scaleLayout(14, min: 6, max: 24),
                          ),
                        ],

                        // ── 3. Bottom 5-Prayer Reference Strip ───────────────
                        if (schedule != null)
                          _buildPrayerStrip(
                            schedule: schedule,
                            activePrayer: provider.activePrayer,
                            scale: scale,
                            highlightColor: const Color(0xFFFACC15),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),

            // Simulation-only exit button (hidden in live mosque operation)
            if (provider.isSimulationActive)
              Positioned(
                top: 16,
                left: 16,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.close, size: 16),
                  label: const Text(
                    'إنهاء المحاكاة (Esc / T)',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.redAccent.withValues(alpha: 0.25),
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.redAccent, width: 1.2),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => provider.dismissActiveState(),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Single-line Arabic header matching real mosque display ("إقامة صلاة العصر بعد :").
  Widget _buildHeader({
    required bool isAdhanAlert,
    required String prayerName,
    required ScreenScale scale,
  }) {
    final headerText = isAdhanAlert
        ? 'حان الآن موعد أذان $prayerName'
        : 'إقامة صلاة $prayerName بعد :';

    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        headerText,
        key: const Key('iqamah_header_text'),
        style: TextStyle(
          fontFamily: 'Cairo',
          fontSize: scale.scaleFont(52, min: 26, max: 96),
          fontWeight: FontWeight.w800,
          color: Colors.white,
          letterSpacing: 0.5,
        ),
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
      ),
    );
  }

  /// Giant bold MM:SS countdown filling the central display area for 25m+ legibility.
  Widget _buildGiantCountdown({
    required Duration remaining,
    required bool isFinalMinute,
    required Color accentColor,
  }) {
    final formatted = DisplayProvider.formatMinSec(remaining);
    final parts = formatted.split(':');
    final minutes = parts[0];
    final seconds = parts.length > 1 ? parts[1] : '00';
    final colonColor =
        isFinalMinute ? accentColor : const Color(0xFF38BDF8);

    const baseStyle = TextStyle(
      fontFamily: 'Cairo',
      fontSize: 420,
      fontWeight: FontWeight.w900,
      height: 0.92,
      fontFeatures: [FontFeature.tabularFigures()],
    );

    return FittedBox(
      fit: BoxFit.contain,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Semantics(
          label: formatted,
          child: Row(
            key: const Key('iqamah_giant_countdown'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                minutes,
                style: baseStyle.copyWith(color: Colors.white),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  ':',
                  style: baseStyle.copyWith(color: colonColor),
                ),
              ),
              Text(
                seconds,
                style: baseStyle.copyWith(color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Compact high-contrast congregation reminder shown during the final 60 seconds.
  Widget _buildFinalMinuteBanner({
    required ScreenScale scale,
    required Color accentColor,
  }) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: scale.scaleLayout(28, min: 14, max: 48),
          vertical: scale.scaleLayout(8, min: 4, max: 14),
        ),
        decoration: BoxDecoration(
          color: accentColor.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: accentColor, width: 2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.phonelink_erase,
              color: accentColor,
              size: scale.scaleFont(26, min: 16, max: 44),
            ),
            const SizedBox(width: 10),
            Text(
              'استووا وتراصّوا — يرجى إغلاق الهواتف النقالة',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: scale.scaleFont(26, min: 15, max: 44),
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
              textDirection: TextDirection.rtl,
            ),
          ],
        ),
      ),
    );
  }

  /// Bottom 5-prayer horizontal strip in RTL order (Fajr right → Isha left),
  /// with a bright yellow/gold pill highlighting the active prayer.
  Widget _buildPrayerStrip({
    required PrayerSchedule schedule,
    required Prayer? activePrayer,
    required ScreenScale scale,
    required Color highlightColor,
  }) {
    final timeFontSize = scale.scaleFont(42, min: 20, max: 76);
    final pillPadH = scale.scaleLayout(28, min: 12, max: 52);
    final pillPadV = scale.scaleLayout(6, min: 3, max: 14);
    final pillRadius = scale.scaleLayout(14, min: 8, max: 24);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        key: const Key('iqamah_prayer_strip'),
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: scale.scaleLayout(16, min: 8, max: 32),
          vertical: scale.scaleLayout(10, min: 4, max: 18),
        ),
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: Colors.white.withValues(alpha: 0.12),
              width: 1,
            ),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: _obligatoryPrayers.map((prayer) {
            final isActive = prayer == activePrayer;
            final timeStr = _formatHourMin(schedule.getTime(prayer));

            return Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Container(
                  key: Key('iqamah_strip_${prayer.name}'),
                  padding: EdgeInsets.symmetric(
                    horizontal: pillPadH,
                    vertical: pillPadV,
                  ),
                  decoration: isActive
                      ? BoxDecoration(
                          color: highlightColor,
                          borderRadius: BorderRadius.circular(pillRadius),
                        )
                      : null,
                  child: Text(
                    timeStr,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: timeFontSize,
                      fontWeight: FontWeight.w800,
                      color: isActive
                          ? Colors.black
                          : Colors.white.withValues(alpha: 0.92),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

/// High-contrast pulsing Adhan alert hero on pure black canvas.
class _AdhanPulseHero extends StatefulWidget {
  final String prayerName;
  final Color accentColor;

  const _AdhanPulseHero({
    required this.prayerName,
    required this.accentColor,
  });

  @override
  State<_AdhanPulseHero> createState() => _AdhanPulseHeroState();
}

class _AdhanPulseHeroState extends State<_AdhanPulseHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _scale = Tween<double>(begin: 0.94, end: 1.06).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: _scale,
      child: FittedBox(
        fit: BoxFit.contain,
        child: Text(
          'اللهُ أَكْبَرُ',
          style: TextStyle(
            fontFamily: 'Amiri',
            fontSize: 220,
            fontWeight: FontWeight.bold,
            color: widget.accentColor,
            height: 1.15,
          ),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
