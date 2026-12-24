import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Design tokens ported 1:1 from the web ERP (`src/styles.css` +
/// the dashboard palette in `routes/_authed/index.tsx`).
///
/// The web product is green-primary: a deep farm green (#2E7D32) on a cool
/// off-white page, with amber / blue / red / purple used only as per-module
/// accents on KPI cards. The mobile app now uses the exact same values so the
/// two surfaces read as one product.
class AppColors {
  AppColors._();

  // ── Brand green (web --primary / --sidebar) ──
  static const primary = Color(0xFF2E7D32);
  static const primaryMid = Color(0xFF388E3C);
  static const primaryBright = Color(0xFF43A047);
  static const primaryDark = Color(0xFF1B5E20);
  static const primaryLight = Color(0xFFE8F5E9); // greenLight
  static const primaryIcon = Color(0xFFC8E6C9); // greenIcon

  // Aliases kept so existing screens keep compiling.
  static const green = primary;
  static const greenLight = primaryLight;

  // ── Accent families (web KPI card palette) ──
  static const amber = Color(0xFFE65100);
  static const amberLight = Color(0xFFFFF3E0);
  static const amberIcon = Color(0xFFFFE0B2);

  static const blue = Color(0xFF1565C0);
  static const blueLight = Color(0xFFE3F2FD);
  static const blueIcon = Color(0xFFBBDEFB);

  static const red = Color(0xFFC62828);
  static const redLight = Color(0xFFFFEBEE);
  static const redIcon = Color(0xFFFFCDD2);

  static const purple = Color(0xFF6A1B9A);
  static const purpleLight = Color(0xFFF3E5F5);

  static const teal = Color(0xFF00838F);
  static const tealLight = Color(0xFFE0F7FA);

  static const indigo = Color(0xFF283593);
  static const indigoLight = Color(0xFFE8EAF6);

  // ── Semantic ──
  static const danger = red;
  static const dangerLight = redLight;
  static const warning = Color(0xFFEF6C00);
  static const warningLight = amberLight;
  static const success = primary;
  static const successLight = primaryLight;

  // ── Surfaces (web --bg-page / --bg-card / --border) ──
  static const bgPage = Color(0xFFF4F5F9);
  static const card = Colors.white;
  static const border = Color(0xFFDCDCE3);

  // ── Text (web --text-primary / --text-secondary / --text-muted) ──
  static const textPrimary = Color(0xFF1A1726);
  static const textSecondary = Color(0xFF5C5770);
  static const textMuted = Color(0xFF86838F);

  /// Distinct colour per inventory product — mirrors STOCK_PALETTE on the web
  /// dashboard so the same item is the same colour in both apps.
  static const stockPalette = <Color>[
    Color(0xFF2E7D32), Color(0xFFE65100), Color(0xFF1565C0), Color(0xFFC62828),
    Color(0xFF6A1B9A), Color(0xFF00838F), Color(0xFFAD1457), Color(0xFFEF6C00),
    Color(0xFF283593), Color(0xFF558B2F), Color(0xFF4E342E), Color(0xFF37474F),
  ];

  /// Known products keep their brand colour (FIXED_STOCK_COLORS on the web).
  static const _fixedStockColors = <String, Color>{
    'Broiler Birds': Color(0xFF2E7D32),
    'Chicken Cuts': Color(0xFFE65100),
    'Layer Birds': Color(0xFF1565C0),
    'Dressed Chicken': Color(0xFFC62828),
    'Consumables': Color(0xFF6A1B9A),
    'Equipment': Color(0xFF00838F),
  };

  /// Stable colour for any stock item, known or not.
  static Color stockColor(String name) {
    final fixed = _fixedStockColors[name];
    if (fixed != null) return fixed;
    var h = 0;
    for (final unit in name.codeUnits) {
      h = (h * 31 + unit) & 0x7FFFFFFF;
    }
    return stockPalette[h % stockPalette.length];
  }
}

/// Web `--radius: 1rem`, with the same sm/md/lg/xl ladder.
class AppRadius {
  AppRadius._();
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const pill = 999.0;
}

/// Web card shadow: `0 4px 20px rgba(0,0,0,0.06)`.
class AppShadow {
  AppShadow._();

  static const card = <BoxShadow>[
    BoxShadow(color: Color(0x0F000000), blurRadius: 20, offset: Offset(0, 4)),
  ];

  static const raised = <BoxShadow>[
    BoxShadow(color: Color(0x1F000000), blurRadius: 30, offset: Offset(0, 8)),
  ];

  static List<BoxShadow> tinted(Color color) => [
        BoxShadow(
          color: color.withValues(alpha: 0.18),
          blurRadius: 20,
          offset: const Offset(0, 6),
        ),
      ];
}

/// Typography — the web uses Poppins throughout (`--font-sans`).
class AppText {
  AppText._();

  /// Web `.section-label`: 12px, 600, uppercase, 1px tracking, secondary.
  static const sectionLabel = TextStyle(
    fontSize: 13.5,
    fontWeight: FontWeight.w700,
    color: AppColors.textSecondary,
  );

  /// Web `PageHeader` h1: text-xl font-bold.
  static const pageTitle = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    color: AppColors.textPrimary,
  );

  static const pageSubtitle = TextStyle(
    fontSize: 13,
    color: AppColors.textSecondary,
  );
}

ThemeData buildAppTheme() {
  final base = ThemeData(useMaterial3: true, brightness: Brightness.light);
  final textTheme = GoogleFonts.poppinsTextTheme(base.textTheme).apply(
    bodyColor: AppColors.textPrimary,
    displayColor: AppColors.textPrimary,
  );

  final colorScheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    brightness: Brightness.light,
  ).copyWith(
    primary: AppColors.primary,
    onPrimary: Colors.white,
    primaryContainer: AppColors.primaryLight,
    onPrimaryContainer: AppColors.primaryDark,
    secondary: AppColors.amber,
    surface: AppColors.card,
    error: AppColors.danger,
  );

  return base.copyWith(
    colorScheme: colorScheme,
    scaffoldBackgroundColor: AppColors.bgPage,
    textTheme: textTheme,
    splashFactory: InkRipple.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.bgPage,
      foregroundColor: AppColors.textPrimary,
      surfaceTintColor: AppColors.bgPage,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: GoogleFonts.poppins(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: AppColors.textPrimary,
      ),
    ),
    cardTheme: CardThemeData(
      color: AppColors.card,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shadowColor: Colors.black.withValues(alpha: 0.06),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.6),
      ),
      labelStyle: const TextStyle(color: AppColors.textSecondary),
      floatingLabelStyle: const TextStyle(color: AppColors.primary),
      prefixIconColor: AppColors.textMuted,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: const Size(64, 48),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        disabledBackgroundColor: AppColors.primary.withValues(alpha: 0.4),
        disabledForegroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 20),
        elevation: 0,
        textStyle: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        foregroundColor: AppColors.primary,
        side: const BorderSide(color: AppColors.border, width: 1.2),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
        textStyle: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48),
        textStyle: GoogleFonts.poppins(fontSize: 14.5, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.primary,
        textStyle: GoogleFonts.poppins(fontWeight: FontWeight.w600),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: AppColors.bgPage,
      side: const BorderSide(color: AppColors.border),
      labelStyle: GoogleFonts.poppins(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: AppColors.textSecondary,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: AppColors.primary,
      foregroundColor: Colors.white,
      elevation: 3,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      minVerticalPadding: 10,
      iconColor: AppColors.textSecondary,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
    ),
    datePickerTheme: const DatePickerThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
    ),
    dividerTheme: const DividerThemeData(color: AppColors.border, thickness: 1),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: AppColors.primaryLight,
      elevation: 0,
      height: 66,
      surfaceTintColor: Colors.transparent,
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return GoogleFonts.poppins(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? AppColors.primaryDark : AppColors.textMuted,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          size: 23,
          color: selected ? AppColors.primaryDark : AppColors.textMuted,
        );
      }),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: AppColors.primary,
      unselectedLabelColor: AppColors.textMuted,
      indicatorColor: AppColors.primary,
      dividerColor: AppColors.border,
      labelStyle: GoogleFonts.poppins(fontSize: 13.5, fontWeight: FontWeight.w700),
      unselectedLabelStyle:
          GoogleFonts.poppins(fontSize: 13.5, fontWeight: FontWeight.w500),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppColors.primary,
      linearTrackColor: AppColors.bgPage,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.textPrimary,
      contentTextStyle: GoogleFonts.poppins(color: Colors.white, fontSize: 13.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: AppColors.border,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
    ),
  );
}
