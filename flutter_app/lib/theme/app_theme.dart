import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';

/// Tema global del Laboratorio Clínico.
/// Aplícalo en [MaterialApp.theme]; usa [AppColors] directamente en widgets.
abstract final class AppTheme {
  // ── Color scheme manual (Material 3) ────────────────────────────────────────
  static const _scheme = ColorScheme(
    brightness: Brightness.light,
    // Primarios
    primary: AppColors.primary,
    onPrimary: AppColors.onPrimary,
    primaryContainer: AppColors.patientsBackground,
    onPrimaryContainer: AppColors.brandDark,
    // Secundarios (teal de la marca)
    secondary: AppColors.brandTeal,
    onSecondary: AppColors.onPrimary,
    secondaryContainer: AppColors.appointmentsBackground,
    onSecondaryContainer: AppColors.brandDark,
    // Terciarios (violeta de solicitudes)
    tertiary: AppColors.requests,
    onTertiary: AppColors.onPrimary,
    tertiaryContainer: AppColors.requestsBackground,
    onTertiaryContainer: AppColors.sectionTitle,
    // Errores
    error: AppColors.inputError,
    onError: AppColors.onPrimary,
    errorContainer: AppColors.errorBackground,
    onErrorContainer: AppColors.error,
    // Superficie y fondo
    surface: AppColors.surface,
    onSurface: AppColors.textPrimary,
    surfaceContainerHighest: AppColors.surfaceSubtle,
    onSurfaceVariant: AppColors.loginDescription,
    outline: AppColors.inputBorder,
    outlineVariant: AppColors.border,
    // Sombra / scrim
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    // Inversos
    inverseSurface: AppColors.brandDark,
    onInverseSurface: AppColors.onBrand,
    inversePrimary: AppColors.focusRing,
  );

  // ── Tema claro ───────────────────────────────────────────────────────────────
  static ThemeData get light => ThemeData(
        useMaterial3: true,
        colorScheme: _scheme,
        scaffoldBackgroundColor: AppColors.background,
        fontFamily: 'Roboto',

        // AppBar
        appBarTheme: const AppBarTheme(
          toolbarHeight: 76,
          backgroundColor: AppColors.surface,
          foregroundColor: AppColors.textPrimary,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          shadowColor: AppColors.border,
          titleTextStyle: TextStyle(
            fontFamily: 'Roboto',
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),

        // Tarjetas
        cardTheme: CardThemeData(
          color: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          shadowColor: Color(0x140F3050),
          shape: RoundedRectangleBorder(
            side: const BorderSide(color: AppColors.border),
            borderRadius: BorderRadius.circular(14),
          ),
          margin: const EdgeInsets.only(bottom: 16),
        ),

        // Campos de texto
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppColors.inputBackground,
          isDense: false,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          labelStyle: const TextStyle(color: AppColors.inputLabel),
          hintStyle: const TextStyle(color: AppColors.loginDescription),
          prefixIconColor: AppColors.loginDescription,
          suffixIconColor: AppColors.loginDescription,
          // Borde normal
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppColors.inputBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppColors.inputBorder),
          ),
          // Borde enfocado
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppColors.inputFocus, width: 1.5),
          ),
          // Borde de error
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppColors.inputErrorBorder),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppColors.inputError, width: 2),
          ),
          errorStyle: const TextStyle(color: AppColors.inputError),
        ),

        // Botones rellenos (Filled)
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.onPrimary,
            disabledBackgroundColor: AppColors.disabledBackground,
            disabledForegroundColor: AppColors.disabledText,
            textStyle: const TextStyle(fontFamily: 'Roboto', fontWeight: FontWeight.w600, fontSize: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            minimumSize: const Size(64, 48),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          ),
        ),

        // Botones con borde (Outlined)
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primary,
            side: const BorderSide(color: AppColors.inputBorder),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            minimumSize: const Size(64, 48),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          ),
        ),

        // Botones de texto
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: AppColors.primary,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
        ),

        // NavigationRail
        navigationRailTheme: const NavigationRailThemeData(
          backgroundColor: AppColors.surface,
          useIndicator: true,
          minWidth: 76,
          selectedIconTheme: IconThemeData(color: AppColors.primary),
          selectedLabelTextStyle: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600),
          unselectedIconTheme: IconThemeData(color: AppColors.loginDescription),
          unselectedLabelTextStyle: TextStyle(color: AppColors.loginDescription),
          indicatorColor: AppColors.patientsBackground,
          indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
        ),

        // NavigationDrawer
        navigationDrawerTheme: const NavigationDrawerThemeData(
          backgroundColor: AppColors.surface,
          indicatorColor: AppColors.patientsBackground,
          surfaceTintColor: Colors.transparent,
          tileHeight: 56,
          indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
        ),

        // Divisores
        dividerTheme: const DividerThemeData(
          color: AppColors.border,
          thickness: 1,
          space: 1,
        ),

        // Chips
        chipTheme: ChipThemeData(
          backgroundColor: AppColors.surfaceSubtle,
          selectedColor: AppColors.patientsBackground,
          labelStyle: const TextStyle(color: AppColors.textPrimary),
          side: const BorderSide(color: AppColors.border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        ),

        // SnackBar
        snackBarTheme: SnackBarThemeData(
          backgroundColor: AppColors.brandDark,
          contentTextStyle: const TextStyle(color: AppColors.onBrand),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          behavior: SnackBarBehavior.floating,
          insetPadding: const EdgeInsets.all(16),
          elevation: 4,
        ),

        // Texto
        textTheme: const TextTheme(
          headlineLarge: TextStyle(color: AppColors.loginTitle, fontSize: 32, height: 1.2, fontWeight: FontWeight.w700),
          headlineMedium: TextStyle(color: AppColors.loginTitle, fontSize: 26, height: 1.25, fontWeight: FontWeight.w700),
          headlineSmall: TextStyle(color: AppColors.sectionTitle, fontSize: 22, height: 1.3, fontWeight: FontWeight.w700),
          titleLarge: TextStyle(color: AppColors.sectionTitle, fontSize: 20, height: 1.35, fontWeight: FontWeight.w700),
          titleMedium: TextStyle(color: AppColors.sectionTitle, fontSize: 16, height: 1.4, fontWeight: FontWeight.w600),
          titleSmall: TextStyle(color: AppColors.inputLabel, fontWeight: FontWeight.w500),
          bodyLarge: TextStyle(color: AppColors.textPrimary, fontSize: 16, height: 1.55),
          bodyMedium: TextStyle(color: AppColors.textPrimary, fontSize: 14, height: 1.5),
          bodySmall: TextStyle(color: AppColors.loginDescription, fontSize: 14, height: 1.55),
          labelLarge: TextStyle(color: AppColors.textPrimary, fontSize: 16, fontWeight: FontWeight.w600),
          labelMedium: TextStyle(color: AppColors.loginDescription),
          labelSmall: TextStyle(color: AppColors.textMuted),
        ),

        // Icon
        iconTheme: const IconThemeData(color: AppColors.loginDescription),

        // ProgressIndicator
        progressIndicatorTheme: const ProgressIndicatorThemeData(
          color: AppColors.primary,
        ),

        // Tablas de datos
        dataTableTheme: DataTableThemeData(
          headingRowColor: WidgetStatePropertyAll(AppColors.patientsBackground),
          headingTextStyle: const TextStyle(
            color: AppColors.brandDark,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
          dataTextStyle: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
          dataRowColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.hovered) ? AppColors.surfaceSubtle : AppColors.surface),
          dataRowMinHeight: 52,
          dataRowMaxHeight: 68,
          headingRowHeight: 48,
          horizontalMargin: 16,
          columnSpacing: 24,
          dividerThickness: 0.6,
        ),

        // Acciones rápidas
        floatingActionButtonTheme: FloatingActionButtonThemeData(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.onPrimary,
          elevation: 2,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),

        // Popup / Dialog
        dialogTheme: DialogThemeData(
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          elevation: 8,
          titleTextStyle: const TextStyle(
            color: AppColors.sectionTitle,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
          contentTextStyle: const TextStyle(color: AppColors.textPrimary, fontSize: 14, height: 1.5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),

        popupMenuTheme: PopupMenuThemeData(
          color: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          elevation: 4,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(color: AppColors.textPrimary, fontSize: 14),
        ),

        // ListTile
        listTileTheme: const ListTileThemeData(
          iconColor: AppColors.loginDescription,
          contentPadding: EdgeInsets.symmetric(horizontal: 16),
          titleTextStyle: TextStyle(color: AppColors.textPrimary, fontSize: 16, fontWeight: FontWeight.w600),
          subtitleTextStyle: TextStyle(color: AppColors.loginDescription, fontSize: 14, height: 1.5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
        ),

        tooltipTheme: TooltipThemeData(
          decoration: BoxDecoration(
            color: AppColors.brandDark,
            borderRadius: BorderRadius.circular(8),
          ),
          textStyle: const TextStyle(color: AppColors.onBrand, fontSize: 12),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          waitDuration: const Duration(milliseconds: 500),
        ),
      );
}
