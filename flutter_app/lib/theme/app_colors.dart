import 'package:material_ui/material_ui.dart';

/// Paleta unificada del Laboratorio Clínico.
/// Comparte identidad con el front Angular; úsala en ambos frontends.
abstract final class AppColors {
  // ── Identidad y acciones ────────────────────────────────────────────────────
  static const primary = Color(0xFF175CD3);
  static const primaryHover = Color(0xFF124BA9);
  static const onPrimary = Color(0xFFFFFFFF);

  static const brandDark = Color(0xFF10385B);
  static const brandMiddle = Color(0xFF145E80);
  static const brandTeal = Color(0xFF147F83);
  static const onBrand = Color(0xFFD4E6F0);

  // ── Superficies ─────────────────────────────────────────────────────────────
  static const background = Color(0xFFF3F6FA);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceSubtle = Color(0xFFF8FAFC);
  static const inputBackground = Color(0xFFFBFCFE);

  // ── Bordes y foco ───────────────────────────────────────────────────────────
  static const border = Color(0xFFE2E9F1);
  static const inputBorder = Color(0xFFCDD8E4);
  static const inputFocus = Color(0xFF2466B7);
  static const focusRing = Color(0xFF35B8CC);

  // ── Textos ──────────────────────────────────────────────────────────────────
  static const textPrimary = Color(0xFF18324B);
  static const loginTitle = Color(0xFF142E48);
  static const sectionTitle = Color(0xFF1F3B55);
  static const metricValue = Color(0xFF16334D);
  static const inputLabel = Color(0xFF263E55);
  static const textSecondary = Color(0xFF687B8E);
  static const loginDescription = Color(0xFF617286);
  static const textMuted = Color(0xFF738294);
  static const placeholder = Color(0xFF7B8998);

  // ── Deshabilitados ──────────────────────────────────────────────────────────
  static const disabledBackground = Color(0xFFE8EDF3);
  static const disabledText = Color(0xFF627184);

  // ── Indicadores del tablero ─────────────────────────────────────────────────
  static const patients = Color(0xFF2769BA);
  static const patientsBackground = Color(0xFFEBF3FD);

  static const appointments = Color(0xFF147E83);
  static const appointmentsBackground = Color(0xFFE6F5F3);

  static const requests = Color(0xFF7557B7);
  static const requestsBackground = Color(0xFFF1ECFA);

  static const income = Color(0xFF277E56);
  static const incomeBackground = Color(0xFFEAF5ED);

  // ── Mensajes de sincronización ──────────────────────────────────────────────
  static const syncSuccess = Color(0xFF1C6B59);
  static const syncSuccessBackground = Color(0xFFEDF8F4);
  static const syncSuccessBorder = Color(0xFFCBE6DF);

  static const syncWarning = Color(0xFF825C17);
  static const syncWarningBackground = Color(0xFFFFF6E7);
  static const syncWarningBorder = Color(0xFFF2DFBA);

  // ── Avisos ──────────────────────────────────────────────────────────────────
  static const notice = Color(0xFF78571C);
  static const noticeBackground = Color(0xFFFFF8EB);
  static const noticeBorder = Color(0xFFF0DBA9);

  // ── Errores ─────────────────────────────────────────────────────────────────
  static const error = Color(0xFFA62535);
  static const errorBackground = Color(0xFFFFF3F4);
  static const errorBorder = Color(0xFFF2CDD1);
  static const inputError = Color(0xFFB42332);
  static const inputErrorBorder = Color(0xFFC44242);

  // ── Estados de citas (gráficos) ─────────────────────────────────────────────
  static const reserved = Color(0xFFD69A20);
  static const confirmed = Color(0xFF3278D5);
  static const attended = Color(0xFF16857B);
  static const cancelled = Color(0xFFD05D70);
  static const absent = Color(0xFF8795A8);

  // ── Etiquetas / badges globales ─────────────────────────────────────────────
  static const badgeGreen = Color(0xFF1E6B34);
  static const badgeGreenBackground = Color(0xFFE3F4E8);

  static const badgeRed = Color(0xFFA3221C);
  static const badgeRedBackground = Color(0xFFFDE8E8);

  static const badgeAmber = Color(0xFF8A4B00);
  static const badgeAmberBackground = Color(0xFFFFF1DB);

  static const badgeBlue = Color(0xFF1F4E79);
  static const badgeBlueBackground = Color(0xFFE5EFFB);

  // ── Gráficos ─────────────────────────────────────────────────────────────────
  static const chartTrack = Color(0xFFEEF3F8);
  static const incomeGradientStart = Color(0xFF427ED0);
  static const incomeGradientEnd = Color(0xFF52AAA8);
  static const examBar = Color(0xFF55949C);

  // ── Degradados ───────────────────────────────────────────────────────────────

  /// Panel del login: `145deg, #10385B → #145E80 → #147F83`.
  static const brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: [0.0, 0.65, 1.0],
    colors: [brandDark, brandMiddle, brandTeal],
  );

  /// Barras de ingresos: `90deg, #427ED0 → #52AAA8`.
  static const incomeGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [incomeGradientStart, incomeGradientEnd],
  );
}
