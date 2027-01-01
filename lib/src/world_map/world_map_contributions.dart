import 'package:flutter/material.dart';
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine/just_game_engine.dart' as jge;

import 'world_map_baker.dart';

/// The game's clear colour while the editor's backdrop stands in for it:
/// what a 2-D map shows where there is nothing.
final class GameBackdrop {
  GameBackdrop._();

  /// The one of the game edited in [scope].
  static GameBackdrop of(EditorScope scope) =>
      scope.context.slot(GameBackdrop, GameBackdrop._);

  /// The colour; null while the game shows its own.
  Color? color;
}

/// Bake Map on a World Map's card, and how the bake goes.
abstract final class WorldMapContributions {
  /// The action's id.
  static const String bakeId = 'worldMap.bake';

  static List<ComponentEditorExtras> get extras => [
    ComponentEditorExtras(
      type: 'WorldMapComponent',
      summary: (c) => switch ((c as jge.WorldMapComponent).map) {
        '' => 'not baked',
        final path => path.split('/').last,
      },
      actions: [
        InspectorAction(
          id: bakeId,
          label: 'Bake Map',
          icon: Icons.map_outlined,
          run: (context, c) async {
            final scope = EditorScopeProvider.maybeOf(context);
            if (scope == null) return;
            final messenger = ScaffoldMessenger.maybeOf(context);
            final said = await bake(scope, c as jge.WorldMapComponent);
            messenger?.showSnackBar(SnackBar(content: Text(said)));
          },
        ),
      ],
      section: (context, c) => const _Progress(),
    ),
  ];

  /// Bakes [level]'s map and points it there; what came of it, for the
  /// author.
  static Future<String> bake(
    EditorScope scope,
    jge.WorldMapComponent level,
  ) async {
    final scene = scope.sceneState.activeScene.value?.name ?? 'level';
    try {
      final made = await WorldMapBaker(scope).bake(
        level,
        scene: scene,
        backdrop:
            GameBackdrop.of(scope).color ??
            scope.engine?.rendering.backgroundColor ??
            const Color(0xFF1B2026),
      );
      level.map = made.path;
      scope.sceneState.markDirty();
      return 'Map baked: $made.';
    } on StateError catch (error) {
      return error.message;
    } on Object catch (error) {
      return 'The map could not be baked: $error';
    }
  }
}

class _Progress extends StatelessWidget {
  const _Progress();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: WorldMapBaker.progress,
    builder: (context, progress, _) => progress == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 3,
              color: EditorTheme.accent,
              backgroundColor: EditorTheme.border,
            ),
          ),
  );
}
