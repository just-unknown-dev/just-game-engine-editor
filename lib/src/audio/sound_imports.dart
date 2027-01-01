import 'dart:convert';

import 'package:just_editor_core/host.dart';
import 'package:just_editor_core/io.dart';
import 'package:just_game_engine_formats/just_game_engine_formats.dart';

/// Import settings of the project's sounds, on disk beside them.
final class SoundImports {
  /// The settings in the project at [root].
  SoundImports({required String root}) : root = root.replaceAll(r'\', '/');

  /// The project folder.
  final String root;

  File _file(String path) => PackageAssetPaths.of(root).file(path);

  /// Whether the settings of the sound at [path] may be written: a project
  /// file, not a package's.
  bool isWritable(String path) =>
      !PackageAssetPaths.isPackageKey(path) &&
      PackageAssetPaths.of(root).isWritable(path);

  /// The sound file at [path].
  File fileOf(String path) => _file(path);

  /// The settings of the sound at [path]: the file's beside it, or the
  /// defaults when it has none or a damaged one.
  AudioImportSettings settingsOf(String path) {
    final file = _file(AudioImportSettings.sidecarOf(path));
    if (!file.existsSync()) return const AudioImportSettings();
    try {
      return AudioImportSettings.fromJson(
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
      );
    } on Object {
      return const AudioImportSettings();
    }
  }

  /// Writes [settings] beside the sound at [path]. The defaults need no
  /// file: one there goes. Throws an [UnsupportedError] for a sound that is
  /// not [isWritable].
  Future<void> save(String path, AudioImportSettings settings) async {
    if (!isWritable(path)) {
      throw UnsupportedError('$path is not a project file.');
    }
    final file = _file(AudioImportSettings.sidecarOf(path));
    if (settings.isDefault) {
      if (await file.exists()) await file.delete();
      return;
    }
    await ProjectFiles.writeString(
      file.path,
      '${const JsonEncoder.withIndent('  ').convert(settings.toJson())}\n',
    );
  }
}
