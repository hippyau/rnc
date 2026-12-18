import 'package:material_ui/material_ui.dart';

const canvas = Color(0xff222325);
const panel = Color(0xff2b2c2f);
const sidebar = Color(0xff1b1c1e);
const selection = Color(0xff3a3c40);
const edge = Color(0xff414347);
const accent = Color(0xffffbf60);
const ink = Color(0xffefefef);
const muted = Color(0xffb7babe);
const caption = TextStyle(
  fontSize: 13,
  fontWeight: FontWeight.w600,
  color: muted,
);
const mono = TextStyle(fontFamily: 'monospace', color: muted, fontSize: 13);
BoxDecoration surface({
  Color color = panel,
  Color border = edge,
  double radius = 3,
}) => BoxDecoration(
  color: color,
  border: Border.all(color: border),
  borderRadius: BorderRadius.circular(radius),
);

const _shape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(4)),
);

ThemeData appTheme() => ThemeData(
  colorScheme:
      ColorScheme.fromSeed(
        seedColor: canvas,
        brightness: Brightness.dark,
      ).copyWith(
        primary: accent,
        onPrimary: sidebar,
        surface: panel,
        onSurface: ink,
        onSurfaceVariant: muted,
        outline: edge,
        surfaceTint: Colors.transparent,
        surfaceContainerHighest: selection,
        secondaryContainer: selection,
        onSecondaryContainer: ink,
      ),
  scaffoldBackgroundColor: canvas,
  dividerColor: edge,
  appBarTheme: const AppBarTheme(backgroundColor: sidebar, elevation: 0),
  dialogTheme: const DialogThemeData(shape: _shape, backgroundColor: panel),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(shape: _shape),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      shape: _shape,
      foregroundColor: ink,
      side: const BorderSide(color: Color(0xff66686b)),
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(shape: _shape, foregroundColor: ink),
  ),
  sliderTheme: const SliderThemeData(
    trackHeight: 3,
    thumbShape: RoundSliderThumbShape(enabledThumbRadius: 7),
    inactiveTrackColor: Color(0xff56585d),
  ),
  splashFactory: NoSplash.splashFactory,
);
