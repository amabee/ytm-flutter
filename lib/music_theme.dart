import 'package:flutter/material.dart';

const ink = Color(0xff100c14);
const surface = Color(0xff1c1322);
const panel = Color(0xff35203a);
const outline = Color(0xff51354e);
const white = Color(0xfffff4fa);
const muted = Color(0xffccb5c9);
const accent = Color(0xffffa9d4);
const accentInk = Color(0xff48213d);
const wine = Color(0xff66334f);

ThemeData musicTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: ink,
    canvasColor: ink,
    colorScheme: const ColorScheme.dark(
      primary: accent,
      onPrimary: accentInk,
      secondary: Color(0xffe3bbda),
      secondaryContainer: panel,
      onSecondaryContainer: white,
      surface: surface,
      onSurface: white,
      onSurfaceVariant: muted,
      surfaceContainerHigh: panel,
      outlineVariant: outline,
      error: Color(0xffffa8a8),
    ),
    textTheme: base.textTheme
        .apply(bodyColor: white, displayColor: white)
        .copyWith(
          headlineLarge: const TextStyle(
            color: white,
            fontSize: 38,
            height: 1.06,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.8,
          ),
          titleLarge: const TextStyle(
            color: white,
            fontSize: 22,
            fontWeight: FontWeight.w700,
            letterSpacing: -.6,
          ),
          titleMedium: const TextStyle(
            color: white,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
          bodySmall: const TextStyle(color: muted, fontSize: 13),
        ),
    dividerTheme: const DividerThemeData(
      color: outline,
      thickness: 1,
      space: 1,
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: panel,
      contentTextStyle: TextStyle(color: white),
    ),
    sliderTheme: const SliderThemeData(trackHeight: 3),
  );
}

class TrackRow extends StatelessWidget {
  const TrackRow({
    super.key,
    required this.title,
    required this.artist,
    required this.leading,
    required this.onTap,
    this.trailing,
    this.active = false,
  });

  final String title;
  final String artist;
  final Widget leading;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      selected: active,
      selectedTileColor: panel,
      minTileHeight: 60,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      minLeadingWidth: 40,
      horizontalTitleGap: 12,
      leading: leading,
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        artist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall,
      ),
      trailing: trailing,
    );
  }
}

class MusicArtwork extends StatelessWidget {
  const MusicArtwork({
    super.key,
    required this.uri,
    required this.size,
    this.resolution = 56,
    this.radius = 6,
  });

  final Uri? uri;
  final double size;
  final int resolution;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: panel,
      child: Center(
        child: Icon(Icons.album_outlined, color: accent, size: size * .45),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: uri == null
            ? fallback
            : Image.network(
                uri.toString(),
                fit: BoxFit.cover,
                cacheWidth: resolution,
                cacheHeight: resolution,
                errorBuilder: (_, _, _) => fallback,
                frameBuilder: (context, child, frame, loaded) =>
                    loaded || frame != null ? child : fallback,
              ),
      ),
    );
  }
}

class TrackGlyph extends StatelessWidget {
  const TrackGlyph(this.icon, {super.key, this.active = false});

  final IconData icon;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: active ? accentInk : panel,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(icon, color: active ? accent : muted, size: 19),
    );
  }
}
