import 'package:flutter/material.dart';
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine/just_game_engine_3d.dart' show DecalFile;
import 'package:just_signals/just_signals.dart';

import 'decal_fields.dart';
import 'decal_stamp_state.dart';
import 'decal_stamp_tool.dart';

/// The 3-D designer's DECALS section: the project's decal files
/// (`*.decal.json`), each pictured. Click one to take it in hand and stamp
/// it on surfaces (Stamp decal); double-click to open it. Made from a
/// folder's menu in Assets (New decal).
class DecalsPanel extends StatelessWidget {
  /// The decals of [scope], read through [files].
  const DecalsPanel({
    super.key,
    required this.scope,
    required this.setTool,
    required this.files,
  });

  /// The editor whose decals it lists.
  final EditorScope scope;

  /// Switches the designer's tool: to Stamp decal, once one is taken.
  final void Function(String toolId) setTool;

  /// Where the decal files are read for their pictures.
  final DecalFileCache files;

  @override
  Widget build(BuildContext context) {
    final index = scope.assetIndex;
    final state = DecalStampState.of(scope);
    return ValueListenableBuilder<int>(
      valueListenable: index.revision,
      builder: (context, _, _) => SignalBuilder<String?>(
        signal: state.inHand,
        builder: (context, inHand, _) {
          final decals = [
            for (final e in index.entries)
              if (!e.isDirectory && DecalFile.isDecalPath(e.path)) e,
          ];
          final muted = TextStyle(color: EditorTheme.textMuted, fontSize: 11);
          return Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (decals.isEmpty)
                  Text(
                    "No decals yet: in Assets, a folder's menu has New decal.",
                    style: muted,
                  )
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final entry in decals)
                        Tooltip(
                          message:
                              '${entry.path}\nClick to stamp it, double-click '
                              'to open it',
                          child: GestureDetector(
                            key: ValueKey('decal:${entry.path}'),
                            onTap: () {
                              state.inHand.value = entry.path;
                              setTool(DecalStamp3DTool.toolId);
                            },
                            onDoubleTap: () =>
                                scope.openInWorkspace(entry.path),
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: entry.path == inHand
                                      ? EditorTheme.accent
                                      : EditorTheme.border,
                                  width: entry.path == inHand ? 2 : 1,
                                ),
                              ),
                              child: DecalThumbnail(
                                path: entry.path,
                                files: files,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                if (inHand != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(
                        Icons.approval,
                        size: 13,
                        color: EditorTheme.textMuted,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          'In hand: ${DecalStamps.stemOf(inHand)}  '
                          '(K stamps, Alt+click picks up)',
                          overflow: TextOverflow.ellipsis,
                          style: muted,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
