import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

abstract final class FlickTokens {
  static const background = Color(0xFF080808);
  static const surface1 = Color(0xFF141414);
  static const surface2 = Color(0xFF242424);
  static const outline = Color(0xFF454545);
  static const textPrimary = Color(0xFFF4F7FA);
  static const textSecondary = Color(0xFFB5B5B5);
  static const accent = Color(0xFFD91C2B);
  static const onAccent = Color(0xFFFFFFFF);
  static const playBg = Color(0xFFFFFFFF);
  static const playFg = background;
  static const progress = accent;
  static const success = Color(0xFF71D6A2);
  static const warning = Color(0xFFF3C46B);
  static const danger = Color(0xFFD6B3FF);
  static const activeMarker = accent;
  static const flickMark = accent;
  /// The light disc behind the league badges drawn for white paper (dark marks that vanish on [background]).
  static const logoTile = textPrimary;

  static const grid = 4.0;
  static const pageGutter = 20.0;
  static const railGap = 12.0;
  static const sectionGap = 28.0;
  static const artworkRadius = 8.0;
  static const controlRadius = 12.0;
  /// Half the 48 dp target: any control up to that height reads as a pill.
  static const pillRadius = 24.0;
  static const modalRadius = 24.0;
  static const minTouchTarget = 48.0;
  static const streamQualityWidth = 60.0;

  static const stateDuration = Duration(milliseconds: 120);
  static const artworkFadeDuration = Duration(milliseconds: 180);
  static const sheetDuration = Duration(milliseconds: 280);
  static const introDuration = Duration(milliseconds: 1450);
  static const liveLoadingDuration = Duration(milliseconds: 1400);
  static const curveIn = Curves.easeOutCubic;
  static const curveOut = Curves.easeInCubic;

  static final modalBarrier = Colors.black.withValues(alpha: 0.56);

  // Reel Ledger kit (design/stock-spec.md). Exits are shorter, never ease-in.
  static const pressDuration = Duration(milliseconds: 120);
  static const releaseDuration = Duration(milliseconds: 90);
  static const noticeExit = Duration(milliseconds: 120);
  static const cardEnter = Duration(milliseconds: 200);
  static const cardExit = Duration(milliseconds: 150);
  static const busyStep = Duration(milliseconds: 180);
  static const pressScale = 0.97;
  static const curveEmphasis = Cubic(0.23, 1, 0.32, 1);
  static const curveMove = Cubic(0.77, 0, 0.175, 1);
  static const ledgerRadius = 0.0;
  static const buttonRadius = 8.0;
  static const ledgerGutter = 40.0;
  static const ledgerGutterTv = 56.0;
  static final focusFill = textPrimary.withValues(alpha: 0.08);
  static final focusFillOnLight = playFg.withValues(alpha: 0.12);
  static final failureScrim = background.withValues(alpha: 0.72);

  static const sheetAnimationStyle = AnimationStyle(
    duration: sheetDuration,
    reverseDuration: sheetDuration,
  );
}

abstract final class FlickText {
  static const heroTitle = TextStyle(
    fontFamily: 'Manrope',
    fontSize: 36,
    height: 40 / 36,
    fontWeight: FontWeight.w800,
    letterSpacing: -1,
  );

  static const detailTitle = TextStyle(
    fontFamily: 'Manrope',
    fontSize: 28,
    height: 34 / 28,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.6,
  );

  static const pageTitle = TextStyle(
    fontFamily: 'Manrope',
    fontSize: 24,
    height: 30 / 24,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.4,
  );

  static const railHeading = TextStyle(
    fontFamily: 'Manrope',
    fontSize: 20,
    height: 26 / 20,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
  );

  static const cardTitle = TextStyle(
    fontFamily: 'Manrope',
    fontSize: 16,
    height: 22 / 16,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
  );

  static const body = TextStyle(
    fontFamily: 'Manrope',
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
  );

  static const button = TextStyle(
    fontFamily: 'Manrope',
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.1,
  );

  static const metadata = TextStyle(
    fontFamily: 'Manrope',
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.1,
  );

  static const smallLabel = TextStyle(
    fontFamily: 'Manrope',
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.2,
  );

  static const theme = TextTheme(
    displaySmall: heroTitle,
    headlineSmall: detailTitle,
    titleLarge: pageTitle,
    titleMedium: railHeading,
    titleSmall: cardTitle,
    bodyLarge: body,
    bodyMedium: body,
    bodySmall: metadata,
    labelLarge: button,
    labelMedium: metadata,
    labelSmall: smallLabel,
  );
}

/// Home's restrained hierarchy; other TV screens keep their existing type.
abstract final class FlickHome {
  static bool get _desktop => defaultTargetPlatform == TargetPlatform.windows;
  static TextStyle get brand => FlickTv.page.copyWith(fontSize: _desktop ? 22 : 24, height: 1.25);
  static TextStyle get hero => FlickTv.hero.copyWith(fontSize: _desktop ? 24 : 28, height: 1.2);
  static TextStyle get heading => FlickTv.railHeading.copyWith(fontSize: _desktop ? 18 : 20, height: 1.3);
  static double get logoWidth => _desktop ? 220 : 240;
  static double get logoHeight => _desktop ? 56 : 64;
  static double get synopsisWidth => _desktop ? 480 : 560;
  static double get heroHeight => _desktop ? 360 : 320;
}

/// Android TV (10-foot UI) sizes, type and motion; colours stay [FlickTokens]. Spec: design/tv.md.
abstract final class FlickTv {
  // Overscan-safe insets: all chrome and focusable items sit inside them.
  static const insetH = 48.0;
  static const insetV = 27.0;

  // TV keeps overscan clearance; desktop needs no overscan gutter.
  static double get railColumn => defaultTargetPlatform == TargetPlatform.windows ? 64 : 108;
  static double get railExpanded => defaultTargetPlatform == TargetPlatform.windows ? 192 : 224;
  static const contentGap = 24.0;

  // Poster grid: the padding leaves room for the ring and the lift.
  static const gridPad = 10.0;
  static const gridGap = 12.0;
  static const columns = 5;
  static const posterAspect = 2 / 3;
  // Poster to caption: clears the ring (ringGap + ringWidth) plus the lift's growth below the poster.
  static const captionGap = 12.0;

  // The Movies / Series switch: a surface1 track, the selected segment surface2.
  static const segmentRadius = 8.0;

  // Title: art and facts | streams or episodes.
  static const artPane = 264.0;
  static const paneGap = 24.0;
  static const listPane = 480.0;

  static double get tracksPanel => defaultTargetPlatform == TargetPlatform.windows ? 360 : 400;

  /// Episodes and Subtitles beside the video share one width, with 48 dp of the video always left in view.
  static double sidePanel(double screenWidth) => (screenWidth - 48).clamp(0, 440).toDouble();

  /// Where side panels stop above the player bar (timeline + controls), so the bar stays in view.
  static const barClearance = 136.0;

  // Focus: the ring has no animation; only the lift moves (FlickTokens.curveIn).
  static const ringWidth = 3.0;
  static const ringGap = 3.0;
  static const lift = 1.03;
  static const liftDuration = Duration(milliseconds: 100);
  static final liftShadow = BoxShadow(
    color: FlickTokens.background.withValues(alpha: 0.6),
    blurRadius: 16,
    offset: const Offset(0, 6),
  );

  // Rows scroll to the focused item (0 ms while a key repeats). The rail opens with
  // FlickTokens.curveIn and closes faster with FlickTokens.curveOut.
  static const scrollDuration = Duration(milliseconds: 150);
  static const railIn = Duration(milliseconds: 160);
  static const railOut = Duration(milliseconds: 120);

  // Selected marker: the slash from Flick's mark, in FlickTokens.activeMarker.
  static const slashWidth = 3.0;
  static const slashHeight = 16.0;

  /// Degrees the top leans right of vertical, so the bar reads as a forward slash.
  static const slashLean = 20.0;

  // Type: nothing under 14.
  static const hero = TextStyle(
    fontFamily: 'Manrope',
    fontSize: 32,
    height: 38 / 32,
    fontWeight: FontWeight.w800,
    letterSpacing: -1,
  );

  static const title = TextStyle(
    fontFamily: 'Manrope',
    fontSize: 28,
    height: 34 / 28,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.6,
  );

  static TextStyle get page => TextStyle(
    fontFamily: 'Manrope',
    fontSize: defaultTargetPlatform == TargetPlatform.windows ? 20 : 24,
    height: 1.3,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.4,
  );

  static TextStyle get railHeading => TextStyle(
    fontFamily: 'Manrope',
    fontSize: defaultTargetPlatform == TargetPlatform.windows ? 18 : 20,
    height: 1.3,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
  );

  static TextStyle get card => TextStyle(
    fontFamily: 'Manrope',
    fontSize: defaultTargetPlatform == TargetPlatform.windows ? 16 : 18,
    height: 1.3,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
  );

  static TextStyle get body => TextStyle(
    fontFamily: 'Manrope',
    fontSize: defaultTargetPlatform == TargetPlatform.windows ? 14 : 16,
    height: 1.4,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
  );

  static TextStyle get meta => TextStyle(
    fontFamily: 'Manrope',
    fontSize: defaultTargetPlatform == TargetPlatform.windows ? 12 : 14,
    height: 1.4,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.1,
  );
}

const monoStyle = TextStyle(
  fontFamily: 'RobotoMono',
  fontSize: 14,
  height: 20 / 14,
  fontWeight: FontWeight.w500,
  letterSpacing: 0,
  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
);

/// Seeders and size in a stream row's telemetry line.
final streamMonoStyle = monoStyle.copyWith(fontSize: 12, height: 16 / 12);

@immutable
class FlickColors extends ThemeExtension<FlickColors> {
  const FlickColors({
    this.success = FlickTokens.success,
    this.warning = FlickTokens.warning,
    this.danger = FlickTokens.danger,
    this.playBg = FlickTokens.playBg,
    this.playFg = FlickTokens.playFg,
    this.progress = FlickTokens.progress,
    required this.scrimTop,
    required this.scrimBottom,
  });

  final Color success;
  final Color warning;
  final Color danger;
  final Color playBg;
  final Color playFg;
  final Color progress;

  /// Apply both gradients across the full hero bounds.
  final LinearGradient scrimTop;
  final LinearGradient scrimBottom;

  static final afterglow = FlickColors(
    scrimTop: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[
        Colors.black.withValues(alpha: 0.55),
        Colors.black.withValues(alpha: 0),
      ],
      stops: const <double>[0, 0.28],
    ),
    scrimBottom: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[
        FlickTokens.background.withValues(alpha: 0),
        FlickTokens.background.withValues(alpha: 0.28),
        FlickTokens.background.withValues(alpha: 0.82),
        FlickTokens.background,
      ],
      stops: const <double>[0.25, 0.45, 0.68, 1],
    ),
  );

  @override
  FlickColors copyWith({
    Color? success,
    Color? warning,
    Color? danger,
    Color? playBg,
    Color? playFg,
    Color? progress,
    LinearGradient? scrimTop,
    LinearGradient? scrimBottom,
  }) {
    return FlickColors(
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      playBg: playBg ?? this.playBg,
      playFg: playFg ?? this.playFg,
      progress: progress ?? this.progress,
      scrimTop: scrimTop ?? this.scrimTop,
      scrimBottom: scrimBottom ?? this.scrimBottom,
    );
  }

  @override
  FlickColors lerp(covariant FlickColors? other, double t) {
    if (other == null) return this;
    return FlickColors(
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      playBg: Color.lerp(playBg, other.playBg, t)!,
      playFg: Color.lerp(playFg, other.playFg, t)!,
      progress: Color.lerp(progress, other.progress, t)!,
      scrimTop: LinearGradient.lerp(scrimTop, other.scrimTop, t)!,
      scrimBottom: LinearGradient.lerp(scrimBottom, other.scrimBottom, t)!,
    );
  }
}

extension FlickThemeContext on BuildContext {
  FlickColors get flick =>
      Theme.of(this).extension<FlickColors>() ?? FlickColors.afterglow;
}

const _controlShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(
    Radius.circular(FlickTokens.controlRadius),
  ),
);

const _inputBorder = OutlineInputBorder(
  borderRadius: BorderRadius.all(
    Radius.circular(FlickTokens.controlRadius),
  ),
  borderSide: BorderSide.none,
);

/// Controls use quiet focus feedback on every platform; title outlines are explicit.
ThemeData flickTheme({bool tv = false}) {
  final desktop = defaultTargetPlatform == TargetPlatform.windows;
  ButtonStyle focus(ButtonStyle style) {
    final overlay = style.overlayColor;
    return style.copyWith(
      overlayColor: WidgetStateProperty.resolveWith<Color?>(
        (states) => states.contains(WidgetState.focused) &&
                !states.contains(WidgetState.pressed) &&
                !states.contains(WidgetState.hovered)
            ? FlickTokens.textPrimary.withValues(alpha: 0.08)
            : overlay?.resolve(states),
      ),
    );
  }

  const scheme = ColorScheme.dark(
    primary: FlickTokens.accent,
    onPrimary: FlickTokens.onAccent,
    primaryContainer: FlickTokens.surface2,
    onPrimaryContainer: FlickTokens.textPrimary,
    primaryFixed: FlickTokens.accent,
    primaryFixedDim: FlickTokens.accent,
    onPrimaryFixed: FlickTokens.onAccent,
    onPrimaryFixedVariant: FlickTokens.onAccent,
    secondary: FlickTokens.textPrimary,
    onSecondary: FlickTokens.background,
    secondaryContainer: FlickTokens.surface2,
    onSecondaryContainer: FlickTokens.textPrimary,
    secondaryFixed: FlickTokens.textPrimary,
    secondaryFixedDim: FlickTokens.textSecondary,
    onSecondaryFixed: FlickTokens.background,
    onSecondaryFixedVariant: FlickTokens.surface2,
    tertiary: FlickTokens.warning,
    onTertiary: FlickTokens.background,
    tertiaryContainer: FlickTokens.surface2,
    onTertiaryContainer: FlickTokens.warning,
    tertiaryFixed: FlickTokens.warning,
    tertiaryFixedDim: FlickTokens.warning,
    onTertiaryFixed: FlickTokens.background,
    onTertiaryFixedVariant: FlickTokens.surface2,
    error: FlickTokens.danger,
    onError: FlickTokens.background,
    errorContainer: FlickTokens.surface2,
    onErrorContainer: FlickTokens.danger,
    surface: FlickTokens.background,
    onSurface: FlickTokens.textPrimary,
    surfaceDim: FlickTokens.background,
    surfaceBright: FlickTokens.surface2,
    surfaceContainerLowest: FlickTokens.background,
    surfaceContainerLow: FlickTokens.surface1,
    surfaceContainer: FlickTokens.surface2,
    surfaceContainerHigh: FlickTokens.surface2,
    surfaceContainerHighest: FlickTokens.surface2,
    onSurfaceVariant: FlickTokens.textSecondary,
    outline: FlickTokens.outline,
    outlineVariant: FlickTokens.outline,
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: FlickTokens.textPrimary,
    onInverseSurface: FlickTokens.background,
    inversePrimary: FlickTokens.accent,
    surfaceTint: Colors.transparent,
  );

  final text = FlickText.theme.apply(
    bodyColor: FlickTokens.textPrimary,
    displayColor: FlickTokens.textPrimary,
  );

  // Chip merges labelStyle as a plain TextStyle, so a WidgetStateTextStyle loses its font here.
  final chipLabel = FlickText.metadata.copyWith(color: FlickTokens.textPrimary);

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    fontFamily: 'Manrope',
    colorScheme: scheme,
    textTheme: text,
    scaffoldBackgroundColor: FlickTokens.background,
    canvasColor: FlickTokens.background,
    applyElevationOverlayColor: false,
    splashFactory: InkRipple.splashFactory,
    focusColor: FlickTokens.textPrimary.withValues(alpha: 0.08),
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
    // Windows runs the TV shell, so pages move as on Android TV, not with Windows' zoom.
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
      TargetPlatform.windows: PredictiveBackPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    }),
    extensions: <ThemeExtension<dynamic>>[FlickColors.afterglow],
    iconTheme: IconThemeData(color: FlickTokens.textPrimary, size: desktop ? 20 : tv ? 22 : 24),
    appBarTheme: AppBarThemeData(
      backgroundColor: FlickTokens.background,
      foregroundColor: FlickTokens.textPrimary,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: FlickTokens.pageGutter,
      titleTextStyle: desktop ? FlickTv.page : text.titleLarge,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: FlickTokens.surface1,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      height: 80,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      indicatorColor: FlickTokens.surface2,
      indicatorShape: const StadiumBorder(),
      iconTheme: WidgetStateProperty.resolveWith<IconThemeData>(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? FlickTokens.activeMarker
              : FlickTokens.textSecondary,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith<TextStyle>(
        (states) => FlickText.metadata.copyWith(
          color: states.contains(WidgetState.selected)
              ? FlickTokens.textPrimary
              : FlickTokens.textSecondary,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w500,
        ),
      ),
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: FlickTokens.textPrimary,
      unselectedLabelColor: FlickTokens.textSecondary,
      labelStyle: FlickText.button,
      unselectedLabelStyle: FlickText.button,
      indicatorColor: FlickTokens.activeMarker,
      indicatorSize: TabBarIndicatorSize.label,
      indicator: UnderlineTabIndicator(
        borderSide: BorderSide(
          color: FlickTokens.activeMarker,
          width: 3,
        ),
        borderRadius: BorderRadius.all(Radius.circular(1.5)),
      ),
      dividerColor: FlickTokens.outline,
      dividerHeight: 1,
      splashFactory: InkRipple.splashFactory,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: focus(FilledButton.styleFrom(
        backgroundColor: FlickTokens.accent,
        foregroundColor: FlickTokens.onAccent,
        disabledBackgroundColor: FlickTokens.surface2,
        disabledForegroundColor:
            FlickTokens.textPrimary.withValues(alpha: 0.38),
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: _controlShape,
        textStyle: FlickText.button,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        animationDuration: FlickTokens.stateDuration,
        splashFactory: InkRipple.splashFactory,
      )),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: focus(OutlinedButton.styleFrom(
        foregroundColor: FlickTokens.textPrimary,
        disabledForegroundColor:
            FlickTokens.textPrimary.withValues(alpha: 0.38),
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        side: const BorderSide(color: FlickTokens.outline),
        shape: _controlShape,
        textStyle: FlickText.button,
        animationDuration: FlickTokens.stateDuration,
        splashFactory: InkRipple.splashFactory,
      )),
    ),
    textButtonTheme: TextButtonThemeData(
      style: focus(TextButton.styleFrom(
        foregroundColor: FlickTokens.textPrimary,
        disabledForegroundColor:
            FlickTokens.textPrimary.withValues(alpha: 0.38),
        minimumSize: const Size(48, 48),
        shape: _controlShape,
        textStyle: FlickText.button,
        animationDuration: FlickTokens.stateDuration,
        splashFactory: InkRipple.splashFactory,
      )),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: focus(IconButton.styleFrom(
        backgroundColor: Colors.transparent,
        hoverColor: Colors.transparent,
        side: BorderSide.none,
        foregroundColor: FlickTokens.textPrimary,
        disabledForegroundColor:
            FlickTokens.textPrimary.withValues(alpha: 0.38),
        minimumSize: desktop ? const Size(32, 32) : const Size(48, 48),
        padding: desktop ? const EdgeInsets.all(6) : null,
        iconSize: desktop ? 20 : null,
        tapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.standard,
        shape: _controlShape,
        animationDuration: FlickTokens.stateDuration,
      )),
    ),
    chipTheme: ChipThemeData(
      brightness: Brightness.dark,
      backgroundColor: FlickTokens.surface1,
      selectedColor: FlickTokens.accent,
      secondarySelectedColor: FlickTokens.accent,
      disabledColor: FlickTokens.surface1,
      color: WidgetStateProperty.resolveWith<Color?>(
        (states) => states.contains(WidgetState.disabled)
            ? FlickTokens.surface1
            : states.contains(WidgetState.selected)
            ? FlickTokens.accent
            : FlickTokens.surface1,
      ),
      labelStyle: chipLabel,
      secondaryLabelStyle: chipLabel,
      side: const BorderSide(color: FlickTokens.outline),
      shape: const StadiumBorder(),
      checkmarkColor: FlickTokens.onAccent,
      deleteIconColor: FlickTokens.textSecondary,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      elevation: 0,
      pressElevation: 0,
      shadowColor: Colors.transparent,
      selectedShadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: WidgetStateColor.resolveWith((states) => states.contains(WidgetState.focused)
        ? Color.alphaBlend(FlickTokens.textPrimary.withValues(alpha: 0.08), FlickTokens.surface2)
        : FlickTokens.surface2),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 16,
      ),
      constraints: const BoxConstraints(minHeight: 52),
      border: _inputBorder,
      enabledBorder: _inputBorder,
      disabledBorder: _inputBorder,
      focusedBorder: _inputBorder,
      errorBorder: _inputBorder.copyWith(
        borderSide: const BorderSide(color: FlickTokens.danger),
      ),
      focusedErrorBorder: _inputBorder.copyWith(
        borderSide: const BorderSide(
          color: FlickTokens.danger,
          width: 2,
        ),
      ),
      hintStyle: FlickText.body.copyWith(color: FlickTokens.textSecondary),
      labelStyle: FlickText.body.copyWith(color: FlickTokens.textSecondary),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith(
        (states) => FlickText.metadata.copyWith(
          color: states.contains(WidgetState.error)
              ? FlickTokens.danger
              : FlickTokens.textPrimary,
        ),
      ),
      helperStyle: FlickText.metadata.copyWith(
        color: FlickTokens.textSecondary,
      ),
      errorStyle: FlickText.metadata.copyWith(color: FlickTokens.danger),
      prefixIconColor: FlickTokens.textSecondary,
      suffixIconColor: FlickTokens.textSecondary,
      prefixIconConstraints: const BoxConstraints(
        minWidth: 48,
        minHeight: 48,
      ),
      suffixIconConstraints: const BoxConstraints(
        minWidth: 48,
        minHeight: 48,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: FlickTokens.surface1,
      modalBackgroundColor: FlickTokens.surface1,
      modalBarrierColor: FlickTokens.modalBarrier,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(FlickTokens.modalRadius),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      showDragHandle: true,
      dragHandleColor: FlickTokens.textSecondary,
      dragHandleSize: const Size(32, 4),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: FlickTokens.surface1,
      barrierColor: FlickTokens.modalBarrier,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(
          Radius.circular(FlickTokens.modalRadius),
        ),
      ),
      titleTextStyle: desktop ? FlickTv.page : text.titleLarge,
      contentTextStyle: text.bodyMedium,
      iconColor: FlickTokens.textPrimary,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: FlickTokens.surface2,
      contentTextStyle: text.bodyMedium,
      actionTextColor: FlickTokens.textPrimary,
      behavior: SnackBarBehavior.floating,
      shape: _controlShape,
      elevation: 0,
      insetPadding: const EdgeInsets.all(FlickTokens.pageGutter),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: FlickTokens.progress,
      linearTrackColor: FlickTokens.surface2,
      circularTrackColor: FlickTokens.surface2,
      linearMinHeight: 3,
    ),
    listTileTheme: ListTileThemeData(
      titleTextStyle: text.titleSmall,
      subtitleTextStyle: FlickText.metadata.copyWith(
        color: FlickTokens.textSecondary,
      ),
      textColor: FlickTokens.textPrimary,
      iconColor: FlickTokens.textSecondary,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: FlickTokens.pageGutter,
      ),
      minTileHeight: FlickTokens.minTouchTarget,
    ),
    dividerTheme: const DividerThemeData(
      color: FlickTokens.outline,
      thickness: 1,
      space: 1,
    ),
    cardTheme: const CardThemeData(
      color: FlickTokens.surface1,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(
          Radius.circular(FlickTokens.artworkRadius),
        ),
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: FlickTokens.textPrimary,
      selectionColor: FlickTokens.textPrimary.withValues(alpha: 0.24),
      selectionHandleColor: FlickTokens.textPrimary,
    ),
  );
}

ButtonStyle playButtonStyle(BuildContext context) {
  final colors = context.flick;
  return FilledButton.styleFrom(
    backgroundColor: colors.playBg,
    foregroundColor: colors.playFg,
    disabledBackgroundColor: colors.playBg.withValues(alpha: 0.12),
    disabledForegroundColor: colors.playBg.withValues(alpha: 0.38),
    minimumSize: const Size(48, 48),
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
    shape: _controlShape,
    textStyle: FlickText.button,
    elevation: 0,
    surfaceTintColor: Colors.transparent,
    animationDuration: FlickTokens.stateDuration,
    splashFactory: InkRipple.splashFactory,
  );
}

/// The Light Cut: a solid screen with a diagonal slit. Pass `label: null`
/// when the mark sits next to the "Flick" wordmark, so it is announced once.
class FlickMark extends StatelessWidget {
  /// Shared launcher geometry for the startup light effect, in 108-unit coordinates.
  static Path get masterPath => _FlickMarkPainter.master.path;
  static Path get masterCutPath => Path()..addPolygon(_FlickMarkPainter.master.slit, true);
  const FlickMark({super.key, this.size = 24, this.label = 'Flick'})
      : master = false,
        assert(size > 0);

  /// The 108-unit launcher master on its full canvas, so it lines up with the
  /// native splash icon (res/drawable/splash_mark.xml).
  const FlickMark.master({super.key, required this.size})
      : master = true,
        label = null,
        assert(size > 0);

  final double size;
  final String? label;
  final bool master;

  @override
  Widget build(BuildContext context) {
    final mark = CustomPaint(
      size: Size.square(size),
      painter: master ? _FlickMarkPainter.master : _FlickMarkPainter.small,
    );
    return label == null
        ? ExcludeSemantics(child: mark)
        : Semantics(label: label, image: true, child: ExcludeSemantics(child: mark));
  }
}

class _FlickMarkPainter extends CustomPainter {
  const _FlickMarkPainter(this.canvasSize, this.outline, this.slit);

  // Optical redraw for 16-48dp: wider slit, bridges of at least 4 units.
  static const small = _FlickMarkPainter(24, [
    Offset(2, 4), Offset(19.5, 4), Offset(22, 6.5), Offset(22, 20), Offset(4.5, 20), Offset(2, 17.5),
  ], [
    Offset(6.5, 16), Offset(10.5, 16), Offset(17.5, 8), Offset(13.5, 8),
  ]);

  static const master = _FlickMarkPainter(108, [
    Offset(28, 34), Offset(74, 34), Offset(80, 40), Offset(80, 74), Offset(34, 74), Offset(28, 68),
  ], [
    Offset(40, 65), Offset(50, 65), Offset(68, 43), Offset(58, 43),
  ]);

  final double canvasSize;
  final List<Offset> outline;
  final List<Offset> slit;

  Path get path => Path()
    ..fillType = PathFillType.evenOdd
    ..addPolygon(outline, true)
    ..addPolygon(slit, true);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / canvasSize, size.height / canvasSize);
    canvas.drawPath(path, Paint()..color = FlickTokens.flickMark);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FlickMarkPainter oldDelegate) => oldDelegate != this;
}

/// The Anime tab's Naruto-inspired icon: spiky hair, headband and cheek marks. Takes
/// colour and size from [IconTheme] like an [Icon].
class AnimeGlyph extends StatelessWidget {
  const AnimeGlyph({super.key, this.filled = false});

  final bool filled;

  @override
  Widget build(BuildContext context) {
    final icon = IconTheme.of(context);
    return CustomPaint(
      // IconTheme.of merges the fallback theme, so size and colour are set.
      size: Size.square(icon.size!),
      painter: _AnimeGlyphPainter(icon.color!, filled),
    );
  }
}

class _AnimeGlyphPainter extends CustomPainter {
  const _AnimeGlyphPainter(this.color, this.filled);

  final Color color;
  final bool filled;

  // 24-unit grid: a wide crown of spikes and a tapered face.
  static final _silhouette = Path.combine(
    PathOperation.union,
    Path.combine(
      PathOperation.union,
      Path()
        ..addPolygon(const [
          Offset(4, 10), Offset(2, 7), Offset(5.5, 7), Offset(4, 3.5), Offset(8, 5),
          Offset(8, 1.5), Offset(11, 4), Offset(13, 1), Offset(14.5, 4),
          Offset(18, 2.5), Offset(17, 6), Offset(21, 5), Offset(19, 8),
          Offset(22, 9), Offset(19, 11),
        ], true),
      Path()
        ..moveTo(5, 8)
        ..lineTo(19, 8)
        ..lineTo(18, 15)
        ..quadraticBezierTo(17, 19, 12, 21)
        ..quadraticBezierTo(7, 19, 6, 15)
        ..close(),
    ),
    Path()
      ..moveTo(4, 23)
      ..quadraticBezierTo(5, 20, 9, 20)
      ..lineTo(12, 22)
      ..lineTo(15, 20)
      ..quadraticBezierTo(19, 20, 20, 23)
      ..close(),
  );

  static final _details = Path()
    ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(6, 8, 18, 12), const Radius.circular(1)))
    // A compact leaf spiral on the forehead protector.
    ..moveTo(10, 10.8)
    ..lineTo(11, 9)
    ..cubicTo(14, 8.4, 14, 11.4, 12, 11)
    ..quadraticBezierTo(11, 10.6, 12, 10)
    ..moveTo(10, 10.8)
    ..lineTo(9, 11)
    ..moveTo(8, 13.5)
    ..lineTo(10, 14)
    ..moveTo(14, 14)
    ..lineTo(16, 13.5)
    ..moveTo(6.5, 15)
    ..lineTo(9, 15.5)
    ..moveTo(7, 17)
    ..lineTo(9, 17)
    ..moveTo(8, 18.5)
    ..lineTo(9.5, 18)
    ..moveTo(15, 15.5)
    ..lineTo(17.5, 15)
    ..moveTo(15, 17)
    ..lineTo(17, 17)
    ..moveTo(14.5, 18)
    ..lineTo(16, 18.5);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    canvas.clipPath(_silhouette);
    canvas.saveLayer(Offset.zero & const Size.square(24), Paint());
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (filled) {
      canvas.drawPath(_silhouette, Paint()..color = color);
      line
        ..blendMode = BlendMode.clear
        ..strokeWidth = 1.0;
    } else {
      canvas.drawPath(_silhouette, Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        // Doubled: the clip keeps only the inner half.
        ..strokeWidth = 2.4);
      line.strokeWidth = 1.2;
    }
    canvas.drawPath(_details, line);
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AnimeGlyphPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.filled != filled;
}
