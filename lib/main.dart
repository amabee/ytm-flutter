import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'melody_library.dart';
import 'music_catalog.dart';
import 'music_home.dart';
import 'music_player.dart';
import 'music_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final catalog = MusicCatalog();
  final player = await AudioService.init(
    builder: () => MusicPlayer(catalog),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'dev.ytmflutter.ytm_flutter.playback',
      androidNotificationChannelName: 'Music playback',
      androidNotificationIcon: 'drawable/ic_stat_music',
      androidStopForegroundOnPause: false,
      artDownscaleWidth: 128,
      artDownscaleHeight: 128,
    ),
  );

  final library = MelodyLibrary(SharedPreferencesAsync());
  try {
    await library.restore();
  } catch (error) {
    debugPrint('Melodyx could not read the library: $error');
  }
  PaintingBinding.instance.imageCache
    ..maximumSize = 8
    ..maximumSizeBytes = 512 * 1024;
  runApp(MusicApp(catalog: catalog, player: player, library: library));
}

class MusicApp extends StatelessWidget {
  const MusicApp({
    super.key,
    required this.catalog,
    required this.player,
    required this.library,
  });

  final MusicCatalog catalog;
  final MusicPlayer player;
  final MelodyLibrary library;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Melodyx',
      debugShowCheckedModeBanner: false,
      theme: musicTheme(),
      home: MusicHome(catalog: catalog, player: player, library: library),
    );
  }
}
