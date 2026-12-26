import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:just_editor_core/io.dart';
import 'package:just_game_engine/just_game_engine.dart' as jge;

/// Plays sounds that are not among the running editor's assets: a file
/// added since it was built, or one made smaller and not saved.
///
/// The audio engine reads sounds from the app's own assets, a folder beside
/// it on a desktop. What is to be heard is written there under a name of its
/// own, and deleted again on [dispose].
final class SoundPlayer extends ChangeNotifier {
  /// Plays through [audio]; null where there is none (a test).
  SoundPlayer(this.audio, {String? folder}) : _given = folder;

  /// The engine's audio.
  final jge.AudioEngine? audio;

  final String? _given;
  final List<String> _written = [];
  static int _count = 0;

  String? _playing;
  Timer? _end;
  int _ask = 0;

  /// Whether one is playing.
  bool get isPlaying => _playing != null;

  /// Plays [sound], a file whose name ends in [ending]. False when it can't
  /// be played here.
  Future<bool> play(Uint8List sound, {required String ending}) async {
    await stop();
    final audio = this.audio, folder = _given ?? assetsFolder();
    if (audio == null || folder == null) return false;
    final ask = ++_ask;
    final key = 'assets/.editor_sound_${pid}_${_count++}$ending';
    final file = File('$folder/$key');
    try {
      await file.parent.create(recursive: true);
      await file.writeAsBytes(sound);
    } on FileSystemException {
      return false;
    }
    _written.add(key);
    final id = await audio.playSfx(key);
    if (id == null) return false;
    if (ask != _ask) {
      // Stopped, or another asked for, while it loaded.
      await audio.stopSfx(id);
      return true;
    }
    _playing = id;
    _end = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!audio.isSfxPlaying(id)) _ended();
    });
    notifyListeners();
    return true;
  }

  void _ended() {
    _playing = null;
    _end?.cancel();
    _end = null;
    notifyListeners();
  }

  /// Stops what is playing.
  Future<void> stop() async {
    _ask++;
    final id = _playing;
    if (id == null) return;
    _ended();
    await audio?.stopSfx(id);
  }

  @override
  void dispose() {
    final id = _playing;
    _playing = null;
    _ask++;
    _end?.cancel();
    unawaited(_clean(id));
    super.dispose();
  }

  Future<void> _clean(String? id) async {
    if (id != null) await audio?.stopSfx(id);
    final folder = _given ?? assetsFolder();
    for (final key in _written) {
      await audio?.unloadSource(key);
      try {
        await File('$folder/$key').delete();
      } on FileSystemException {
        // Held a moment longer: the next build clears the folder.
      }
    }
  }

  /// Where a desktop app's assets are; null where it can't write there.
  static String? assetsFolder() {
    if (kIsWeb) return null;
    final app = File(Platform.resolvedExecutable).parent.path;
    final folder = Platform.isMacOS
        ? '$app/../Frameworks/App.framework/Resources/flutter_assets'
        : '$app/data/flutter_assets';
    return Directory(folder).existsSync() ? folder : null;
  }
}
