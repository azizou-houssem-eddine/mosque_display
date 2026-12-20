import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/providers/display_provider.dart';

/// Individual prayer time card used on the Main Dashboard.
/// Shows prayer name (Arabic), time, and highlights when active/next.
/// Optimized for 10-15 meter distant viewing across large prayer halls.
class PrayerCardWidget extends StatelessWidget {
  final String prayerNameAr;
  final String time; // "HH:MM"
  final bool isActive; // Currently in progress (illuminated royal gold)
  final bool isNext; // Next upcoming prayer (warm gold accent highlight)
  final bool isFocused; // D-pad focus
  final double? width;
  final String? auxiliaryLabel; // e.g. "الإمساك" or "الإفطار"
  final String? auxiliaryTime; // e.g. "05:12"
  final String? iqamahTime; // e.g. "19:20" (MAWAQIT-style dual Adhan + Iqamah display)
  final ThemePalette? palette;
  final bool expandWidth;
  final bool horizontalLayout;

  const PrayerCardWidget({
    super.key,
    required this.prayerNameAr,
    required this.time,
    this.isActive = false,
    this.isNext = false,
    this.isFocused = false,
    this.width,
    this.auxiliaryLabel,
    this.auxiliaryTime,
    this.iqamahTime,
    this.palette,
    this.expandWidth = false,
    this.horizontalLayout = false,
  });

  @override
  Widget build(BuildContext context) {
    double? customScale;
    try {
      customScale = Provider.of<DisplayProvider>(context).settings.uiScaleFactor;
    } catch (_) {
      customScale = null;
    }
    final scale = ScreenScale.of(context, customScale: customScale);
    final cardWidth = expandWidth
        ? double.infinity
        : (width ?? scale.scaleLayout(250, min: 180, max: 540));
    final badgeHeight = scale.scaleLayout(24, min: 18, max: 40);

    final goldPrimary = palette?.goldPrimary ?? AppTheme.goldPrimary;
    final goldAccent = palette?.goldAccent ?? AppTheme.goldAccent;
    final goldDim = palette?.goldDim ?? AppTheme.goldDim;
    final goldLight = palette?.goldLight ?? AppTheme.goldLight;
    final cardGradient = palette?.cardGradient ?? AppTheme.cardGradient;
    final cardActiveGradient =
        palette?.cardActiveGradient ?? AppTheme.cardActiveGradient;
    final cardNextGradient =
        palette?.cardNextGradient ?? AppTheme.cardNextGradient;

    Widget? buildStatusBadge() {
      if (isActive) {
        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: scale.scale(10, min: 8, max: 18),
            vertical: scale.scale(2, min: 1, max: 4),
          ),
          decoration: BoxDecoration(
            color: goldPrimary.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: goldPrimary.withValues(alpha: 0.85),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: goldPrimary.withValues(alpha: 0.20),
                blurRadius: 8,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.star,
                size: scale.scale(11, min: 9, max: 18),
                color: goldPrimary,
              ),
              const SizedBox(width: 4),
              Text(
                'الآن',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: scale.scale(12, min: 10, max: 20),
                  fontWeight: FontWeight.bold,
                  color: goldPrimary,
                  height: 1.1,
                ),
              ),
            ],
          ),
        );
      }
      if (isNext) {
        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: scale.scale(10, min: 8, max: 18),
            vertical: scale.scale(2, min: 1, max: 4),
          ),
          decoration: BoxDecoration(
            color: goldAccent.withValues(alpha: 0.20),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: goldAccent.withValues(alpha: 0.80),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: goldAccent.withValues(alpha: 0.16),
                blurRadius: 8,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '✦',
                style: TextStyle(
                  color: goldLight,
                  fontSize: scale.scale(11, min: 9, max: 18),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                'القادمة',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: scale.scale(12, min: 10, max: 20),
                  fontWeight: FontWeight.bold,
                  color: goldLight,
                  height: 1.1,
                ),
              ),
            ],
          ),
        );
      }
      return null;
    }

    final statusBadge = buildStatusBadge();

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      width: cardWidth,
      constraints: expandWidth
          ? const BoxConstraints()
          : BoxConstraints(
              minWidth: scale.scaleLayout(120, min: 70),
              maxWidth: scale.is4k ? 600 : (scale.isCompact ? 260 : 360),
            ),
      padding: EdgeInsets.symmetric(
        vertical: horizontalLayout
            ? scale.scale(6, min: 3, max: 14)
            : scale.scale(8, min: 4, max: 18),
        horizontal: horizontalLayout
            ? scale.scale(16, min: 10, max: 28)
            : scale.scale(10, min: 6, max: 18),
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(scale.scale(16, min: 12, max: 28)),
        gradient: isActive
            ? cardActiveGradient
            : isNext
                ? cardNextGradient
                : cardGradient,
        border: Border.all(
          color: isFocused
              ? AppTheme.focusBorder
              : isActive
                  ? goldPrimary
                  : isNext
                      ? goldAccent.withValues(alpha: 0.90)
                      : goldDim.withValues(alpha: 0.25),
          width: isFocused
              ? 3.0
              : isActive
                  ? scale.scale(2.2, min: 1.8, max: 4.0)
                  : isNext
                      ? scale.scale(1.8, min: 1.4, max: 3.2)
                      : 1.0,
        ),
        boxShadow: [
          if (isFocused)
            BoxShadow(
              color: goldPrimary.withValues(alpha: 0.45),
              blurRadius: scale.scale(22, min: 16, max: 40),
              spreadRadius: 2,
            )
          else if (isActive)
            BoxShadow(
              color: goldPrimary.withValues(alpha: 0.35),
              blurRadius: scale.scale(24, min: 16, max: 44),
              spreadRadius: 2,
            )
          else if (isNext)
            BoxShadow(
              color: goldAccent.withValues(alpha: 0.24),
              blurRadius: scale.scale(18, min: 12, max: 32),
              spreadRadius: 1,
            )
          else
            const BoxShadow(
              color: Colors.black38,
              blurRadius: 8,
              offset: Offset(0, 3),
            ),
        ],
      ),
      child: horizontalLayout
          ? Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Prayer Name + optional status badge & fasting pill
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          prayerNameAr,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: scale.scale(46, min: 26, max: 82),
                            fontWeight: isActive
                                ? FontWeight.w800
                                : isNext
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                            color: isActive
                                ? goldPrimary
                                : isNext
                                    ? goldLight
                                    : AppTheme.textPrimary,
                          ),
                          textDirection: TextDirection.rtl,
                        ),
                        if (statusBadge != null) ...[
                          SizedBox(width: scale.scale(10, min: 6, max: 16)),
                          statusBadge,
                        ],
                        if (auxiliaryLabel != null && auxiliaryTime != null) ...[
                          SizedBox(width: scale.scale(10, min: 6, max: 16)),
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: scale.scale(8, min: 6, max: 14),
                              vertical: scale.scale(2, min: 1, max: 4),
                            ),
                            decoration: BoxDecoration(
                              color: palette?.bgDeep.withValues(alpha: 0.8) ??
                                  AppTheme.emeraldDeep.withValues(alpha: 0.8),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: goldPrimary.withValues(alpha: 0.55),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  auxiliaryLabel!,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: scale.scale(12, min: 10, max: 18),
                                    color: goldLight,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  textDirection: TextDirection.rtl,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  auxiliaryTime!,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: scale.scale(13, min: 11, max: 20),
                                    color: goldPrimary,
                                    fontWeight: FontWeight.bold,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                SizedBox(width: scale.scale(12, min: 8, max: 24)),
                // High-contrast tabular prayer time + optional Iqamah pill
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (iqamahTime != null && iqamahTime!.isNotEmpty) ...[
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: scale.scale(10, min: 6, max: 18),
                            vertical: scale.scale(3, min: 2, max: 6),
                          ),
                          decoration: BoxDecoration(
                            color: (isActive || isNext)
                                ? goldPrimary.withValues(alpha: 0.16)
                                : (palette?.bgDeep ?? AppTheme.emeraldDeep)
                                    .withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: (isActive || isNext)
                                  ? goldPrimary.withValues(alpha: 0.65)
                                  : goldDim.withValues(alpha: 0.32),
                            ),
                          ),
                          child: Text(
                            'الإقامة $iqamahTime',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: scale.scale(18, min: 12, max: 32),
                              fontWeight: FontWeight.w700,
                              color: (isActive || isNext)
                                  ? goldLight
                                  : AppTheme.textSecondary,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                            textDirection: TextDirection.rtl,
                          ),
                        ),
                        SizedBox(width: scale.scale(14, min: 8, max: 24)),
                      ],
                      Text(
                        time,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: scale.scale(70, min: 36, max: 126),
                          fontWeight: FontWeight.w900,
                          letterSpacing: scale.scale(1.4, min: 1.0, max: 2.6),
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: isActive
                              ? goldPrimary
                              : isNext
                                  ? goldLight
                                  : Colors.white,
                          shadows: [
                            if (isActive)
                              Shadow(
                                color: goldPrimary.withValues(alpha: 0.65),
                                blurRadius: scale.scale(14, min: 8, max: 24),
                              )
                            else if (isNext)
                              Shadow(
                                color: goldAccent.withValues(alpha: 0.50),
                                blurRadius: scale.scale(12, min: 8, max: 20),
                              ),
                            const Shadow(
                              color: Colors.black87,
                              blurRadius: 8,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            )
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Render status badge only when active/next so inactive cards give max height to digits
                  if (statusBadge != null) ...[
                    SizedBox(
                      height: badgeHeight,
                      child: Center(child: statusBadge),
                    ),
                    SizedBox(height: scale.scale(2, min: 1, max: 6)),
                  ],

                  // Prayer Name
                  Text(
                    prayerNameAr,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: scale.scale(44, min: 26, max: 84),
                      fontWeight: isActive
                          ? FontWeight.w800
                          : isNext
                              ? FontWeight.w700
                              : FontWeight.w600,
                      color: isActive
                          ? goldPrimary
                          : isNext
                              ? goldLight
                              : AppTheme.textPrimary,
                      shadows: [
                        if (isActive)
                          Shadow(
                            color: goldPrimary.withValues(alpha: 0.55),
                            blurRadius: scale.scale(12, min: 8, max: 20),
                          )
                        else if (isNext)
                          Shadow(
                            color: goldLight.withValues(alpha: 0.40),
                            blurRadius: scale.scale(10, min: 6, max: 16),
                          )
                        else
                          const Shadow(
                            color: Colors.black54,
                            blurRadius: 6,
                            offset: Offset(0, 2),
                          ),
                      ],
                    ),
                    textDirection: TextDirection.rtl,
                  ),
                  if (prayerNameAr == 'الجمعة')
                    Text(
                      'الظهر',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: scale.scale(16, min: 10, max: 26),
                        color: goldDim.withValues(alpha: 0.7),
                        fontWeight: FontWeight.w600,
                      ),
                      textDirection: TextDirection.rtl,
                    ),

                  // Delicate Islamic hairline divider
                  Container(
                    width: scale.scale(140, min: 70, max: 240),
                    margin: EdgeInsets.symmetric(vertical: scale.scale(3, min: 2, max: 8)),
                    height: 1.5,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.transparent,
                          isActive
                              ? goldPrimary.withValues(alpha: 0.85)
                              : isNext
                                  ? goldAccent.withValues(alpha: 0.65)
                                  : goldDim.withValues(alpha: 0.30),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),

                  // Time digits (Ultra high contrast, tabular spacing for distant TV viewing)
                  Text(
                    time,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: scale.scale(82, min: 42, max: 152),
                      fontWeight: FontWeight.w900,
                      height: 1.0,
                      letterSpacing: scale.scale(1.8, min: 1.0, max: 3.2),
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: isActive
                          ? goldPrimary
                          : isNext
                              ? goldLight
                              : Colors.white,
                      shadows: [
                        if (isActive)
                          Shadow(
                            color: goldPrimary.withValues(alpha: 0.65),
                            blurRadius: scale.scale(16, min: 10, max: 28),
                          )
                        else if (isNext)
                          Shadow(
                            color: goldAccent.withValues(alpha: 0.50),
                            blurRadius: scale.scale(14, min: 8, max: 24),
                          ),
                        const Shadow(
                          color: Colors.black87,
                          blurRadius: 8,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                  if (iqamahTime != null && iqamahTime!.isNotEmpty) ...[
                    SizedBox(height: scale.scale(6, min: 3, max: 10)),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: scale.scale(12, min: 7, max: 22),
                        vertical: scale.scale(3, min: 1.5, max: 6),
                      ),
                      decoration: BoxDecoration(
                        color: (isActive || isNext)
                            ? goldPrimary.withValues(alpha: 0.16)
                            : (palette?.bgDeep ?? AppTheme.emeraldDeep)
                                .withValues(alpha: 0.60),
                        borderRadius: BorderRadius.circular(scale.scale(10, min: 7, max: 16)),
                        border: Border.all(
                          color: (isActive || isNext)
                              ? goldPrimary.withValues(alpha: 0.65)
                              : goldDim.withValues(alpha: 0.30),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        'الإقامة $iqamahTime',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: scale.scale(20, min: 12, max: 36),
                          fontWeight: FontWeight.w700,
                          color: (isActive || isNext)
                              ? goldLight
                              : AppTheme.textSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        textDirection: TextDirection.rtl,
                      ),
                    ),
                  ],
                  if (auxiliaryLabel != null && auxiliaryTime != null) ...[
                    SizedBox(height: scale.scale(4, min: 2, max: 8)),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: scale.scale(8, min: 6, max: 14),
                        vertical: scale.scale(2, min: 1, max: 4),
                      ),
                      decoration: BoxDecoration(
                        color: palette?.bgDeep.withValues(alpha: 0.8) ??
                            AppTheme.emeraldDeep.withValues(alpha: 0.8),
                        borderRadius: BorderRadius.circular(scale.scale(8, min: 6, max: 12)),
                        border: Border.all(
                          color: goldPrimary.withValues(alpha: 0.55),
                          width: 1,
                        ),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              auxiliaryLabel!,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: scale.scale(12, min: 10, max: 18),
                                color: goldLight,
                                fontWeight: FontWeight.w600,
                              ),
                              textDirection: TextDirection.rtl,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              auxiliaryTime!,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: scale.scale(13, min: 11, max: 20),
                                color: goldPrimary,
                                fontWeight: FontWeight.bold,
                                fontFeatures: const [FontFeature.tabularFigures()],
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
    );
}
}
