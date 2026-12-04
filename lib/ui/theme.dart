import 'package:flutter/material.dart';

abstract final class Palette {
  static const background = Color(0xFF0B0D11);
  static const sidebar = Color(0xFF101216);
  static const surface = Color(0xFF181B22);
  static const raised = Color(0xFF252A34);
  static const ink = Color(0xFFF6F5F2);
  static const muted = Color(0xFFA7ABB4);
  static const green = Color(0xFFD0F26B);
  static const lightGreen = Color(0xFF242B26);
  static const border = Color(0xFF30343D);
  static const lime = Color(0xFF101216);
}

ThemeData listlikeTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Palette.green,
    brightness: Brightness.dark,
    surface: Palette.surface,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Palette.background,
    fontFamily: 'DM Sans',
    textTheme: const TextTheme(
      bodyMedium: TextStyle(fontSize: 14, color: Palette.ink),
      bodySmall: TextStyle(fontSize: 12, color: Palette.muted),
    ),
    dividerColor: Palette.border,
    splashFactory: InkSparkle.splashFactory,
    iconTheme: const IconThemeData(color: Palette.ink, size: 21),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Palette.green,
        foregroundColor: Colors.black,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 19),
        textStyle: const TextStyle(
          fontFamily: 'DM Sans',
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Palette.ink,
        side: const BorderSide(color: Palette.border),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: Palette.green),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Palette.raised,
      hintStyle: const TextStyle(color: Palette.muted, fontSize: 13),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Palette.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Palette.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Palette.green, width: 1.5),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Palette.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Palette.raised,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    sliderTheme: const SliderThemeData(
      trackHeight: 3,
      thumbShape: RoundSliderThumbShape(enabledThumbRadius: 5),
      overlayShape: RoundSliderOverlayShape(overlayRadius: 12),
      activeTrackColor: Palette.green,
      inactiveTrackColor: Palette.border,
      thumbColor: Palette.green,
    ),
  );
}

class CoverImage extends StatelessWidget {
  const CoverImage(
    this.path, {
    super.key,
    this.radius = 10,
    this.width,
    this.height,
  });
  final String path;
  final double radius;
  final double? width;
  final double? height;
  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      color: Palette.lightGreen,
      width: width,
      height: height,
      alignment: Alignment.center,
      child: const Icon(Icons.album_outlined, color: Palette.green, size: 42),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: path.startsWith('https://')
          ? Image.network(
              path,
              width: width,
              height: height,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            )
          : Image.asset(
              path,
              width: width,
              height: height,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 32});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: Palette.green,
      borderRadius: BorderRadius.circular(size * .3),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (final factor in [.28, .53, .38])
          Padding(
            padding: EdgeInsets.symmetric(horizontal: size * .04),
            child: Container(
              width: size * .1,
              height: size * factor,
              decoration: BoxDecoration(
                color: Palette.lime,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
      ],
    ),
  );
}

class SmallLabel extends StatelessWidget {
  const SmallLabel(this.text, {super.key, this.color = Palette.muted});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontSize: 10,
      color: color,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.6,
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: const BoxDecoration(
              color: Palette.lightGreen,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 30, color: Palette.green),
          ),
          const SizedBox(height: 20),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 370),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Palette.muted, height: 1.6),
            ),
          ),
          if (action != null) ...[const SizedBox(height: 20), action!],
        ],
      ),
    ),
  );
}
