import 'dart:convert';

import 'package:flutter/foundation.dart' show internal;
import 'package:just_editor_core/host.dart' show AssistantSizeLimits;
import 'package:just_editor_core/io.dart';

/// How heavy a level is: its things, its file, and the files it names.
@internal
final class BridgeSize {
  const BridgeSize._(this.things, this.sceneBytes, this.artBytes);

  /// Weighs [document], a level as saved, whose files are under
  /// [projectRoot].
  factory BridgeSize.of(Map<String, Object?> document, String projectRoot) {
    final files = <String>{};
    void look(Object? value) {
      switch (value) {
        case final String path when path.startsWith('assets/'):
          files.add(path);
          // A sheet's cells, and the picture beside them.
          if (path.endsWith('.json')) {
            files.add('${path.substring(0, path.length - 5)}.png');
          }
        case final List<Object?> list:
          list.forEach(look);
        case final Map<Object?, Object?> map:
          map.values.forEach(look);
      }
    }

    look(document['entities']);
    var art = 0;
    for (final path in files) {
      final file = File('$projectRoot/$path');
      if (file.existsSync()) art += file.lengthSync();
    }
    return BridgeSize._(
      switch (document['entities']) {
        final List<Object?> entities => entities.length,
        _ => 0,
      },
      utf8.encode(jsonEncode(document)).length,
      art,
    );
  }

  /// How many entities.
  final int things;

  /// The scene file's bytes, written without spaces.
  final int sceneBytes;

  /// The bytes of the files it names, each once.
  final int artBytes;

  /// For an assistant.
  Map<String, Object?> toJson() => {
    'things': things,
    'sceneBytes': sceneBytes,
    'artBytes': artBytes,
  };

  /// Which of [limit]s this is past, having been [before]: in words, and
  /// only where it grew.
  List<String> over(AssistantSizeLimits limit, {required BridgeSize before}) {
    String kb(int bytes) => '${(bytes / 1024).ceil()} KB';
    return [
      if (limit.things case final most? when things > most)
        if (things > before.things)
          'The level would have $things things; it may have $most.',
      if (limit.sceneBytes case final most? when sceneBytes > most)
        if (sceneBytes > before.sceneBytes)
          'The level would be ${kb(sceneBytes)}; it may be ${kb(most)}.',
      if (limit.artBytes case final most? when artBytes > most)
        if (artBytes > before.artBytes)
          "The level's art would be ${kb(artBytes)}; it may be ${kb(most)}.",
    ];
  }
}
