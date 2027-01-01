import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_signals/just_signals.dart';

import 'package:just_editor_core/host.dart';
import '../level_map/tile_selection_ops.dart';
import 'entity_header.dart';
import '../level_map/scope_level_maps.dart';

/// Inspector panel that shows and edits components on the selected entity.
class EntityInspectorPanel extends StatelessWidget {
  const EntityInspectorPanel({
    super.key,
    required this.sceneState,
    required this.world,
    required this.scope,
    required this.onGroupSelection,
    this.isLevelDesignerOpen = false,
  });

  final EditorSceneState sceneState;
  final World world;

  /// The editor: its definitions, field editors and extras.
  final EditorScope scope;
  final VoidCallback onGroupSelection;

  /// Whether the Level Designer is open. The tiles selected with Select
  /// tiles are shown only then: the selection outlives the designer, but
  /// what is done with it is the designer's.
  final bool isLevelDesignerOpen;

  @override
  Widget build(BuildContext context) {
    return ThrottledSignalConsumer(
      // Not every move of a drag: a few times a second, the last always.
      often: sceneState.revision,
      signals: [
        sceneState.selectedEntity,
        sceneState.multiSelectedIds,
        scope.view.pinned,
        // The notices at the top read these, so the panel follows them.
        scope.view.locked,
        // Tiles selected with Select tiles, shown above the entity.
        scope.tiles.selection,
        scope.tiles.layerId,
      ],
      builder: (context) => _withTileSelection(_content()),
    );
  }

  /// [content], under the tiles selected with Select tiles, when there are
  /// any and the Level Designer is open: what they are, and what can be
  /// done with them.
  Widget _withTileSelection(Widget content) {
    if (!isLevelDesignerOpen || scope.tiles.selection.value.isEmpty) {
      return content;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TileSelectionCard(scope: scope, world: world),
        Divider(height: 1, color: EditorTheme.border),
        Expanded(child: content),
      ],
    );
  }

  /// What the panel shows for what is selected.
  Widget _content() {
    // Pinned: what is shown stops following what is selected, so an
    // entity's components can be read while picking something else.
    final pinnedId = scope.view.pinned.value;
    if (pinnedId != null) {
      final pinned = world.getEntity(pinnedId);
      if (pinned != null && pinned.isAlive) {
        return _EntityInspector(
          key: ValueKey('pinned:$pinnedId'),
          scope: scope,
          entity: pinned,
          sceneState: sceneState,
        );
      }
      // Pinned to something that has gone: shown as unpinned now, and let
      // go once this frame is built — not during the build, where telling
      // the pin's other listeners (the scene tree) would rebuild them
      // mid-build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scope.view.pinned.value != pinnedId) return;
        if (world.getEntity(pinnedId)?.isAlive ?? false) return;
        scope.view.unpin();
      });
    }
    if (sceneState.hasMultiSelection) {
      return _MultiSelectionPanel(
        scope: scope,
        sceneState: sceneState,
        onGroupSelection: onGroupSelection,
      );
    }
    final entity = sceneState.selectedEntity.value;
    if (entity == null) {
      return const EditorEmptyState(
        icon: Icons.ads_click_rounded,
        title: 'Nothing selected',
        hint:
            'Pick something in the level or in the list above to see what '
            'it is made of.',
      );
    }
    return _EntityInspector(
      key: ValueKey(entity.id),
      scope: scope,
      entity: entity,
      sceneState: sceneState,
    );
  }
}

// ── Tiles selected ────────────────────────────────────────────────────────────

/// The tiles selected with Select tiles: how many, on which layer, and
/// what can be done with them — the same as the viewport's right-click
/// menu and the tool's keys.
class _TileSelectionCard extends StatelessWidget {
  const _TileSelectionCard({required this.scope, required this.world});

  final EditorScope scope;
  final World world;

  void _say(String message) =>
      scope.log.log(message, source: 'tiles', mirrorToDebugger: false);

  @override
  Widget build(BuildContext context) => SignalBuilder<int>(
    // Tiles painted or cleared change what is selected.
    signal: scope.mapDocs.revision,
    builder: (context, _, _) => _build(),
  );

  Widget _build() {
    final cells = scope.tiles.selection.value.length;
    final n = TileSelectionOps.tileCount(scope, world);
    final target = scope.tiles.peek(world);
    final layer = target == null ? null : scope.tiles.peekLayer(target);
    Widget action(
      IconData icon,
      String tooltip,
      String shortcut,
      VoidCallback onTap,
    ) => EditorIconButton(
      icon: icon,
      tooltip: tooltip,
      shortcut: shortcut,
      onTap: onTap,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.highlight_alt,
                size: 14,
                color: EditorTheme.primaryBright,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  n == 0
                      ? '$cells empty cell${cells == 1 ? '' : 's'} selected'
                      : n == cells
                      ? '$n tile${n == 1 ? '' : 's'} selected'
                      : '$n tile${n == 1 ? '' : 's'} in $cells cells selected',
                  style: TextStyle(
                    color: EditorTheme.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (target != null && layer != null)
            Padding(
              padding: const EdgeInsets.only(left: 20, top: 2),
              child: Text(
                '${target.entity.name ?? 'Map'} ▸ ${layer.name}',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: EditorTheme.textMuted, fontSize: 11),
              ),
            ),
          if (n == 0 && layer != null)
            Padding(
              padding: const EdgeInsets.only(left: 20, top: 6),
              child: Text(
                '${layer.name} has no tiles there. Choose the layer the '
                'tiles are on in LAYERS, or start a selection on a tile: '
                'it picks their layer.',
                style: TextStyle(color: EditorTheme.warning, fontSize: 11),
              ),
            ),
          const SizedBox(height: 10),
          EditorButton(
            label: 'Make ${n == 1 ? 'it' : 'them'} an entity',
            icon: Icons.open_in_new,
            kind: EditorButtonKind.primary,
            onPressed: n == 0
                ? null
                : () => TileSelectionOps.makeEntity(scope, world, _say),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              action(
                Icons.content_copy_outlined,
                'Copy tiles',
                EditorKeys.withPrimary('C'),
                () => TileSelectionOps.copy(scope, world, _say),
              ),
              action(
                Icons.content_cut,
                'Cut tiles',
                EditorKeys.withPrimary('X'),
                () => TileSelectionOps.cut(scope, world, _say),
              ),
              action(
                Icons.delete_outline,
                'Delete tiles',
                'Delete',
                () => TileSelectionOps.delete(scope, world, _say),
              ),
              action(
                Icons.deselect,
                'Select none',
                'Esc',
                () => TileSelectionOps.deselect(scope, _say),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Multi-selection panel ─────────────────────────────────────────────────────

/// Several entities selected: what they share, edited on all of them.
class _MultiSelectionPanel extends StatelessWidget {
  const _MultiSelectionPanel({
    required this.scope,
    required this.sceneState,
    required this.onGroupSelection,
  });

  final EditorScope scope;
  final EditorSceneState sceneState;
  final VoidCallback onGroupSelection;

  @override
  Widget build(BuildContext context) {
    final entities = sceneState.selectedEntities;
    final count = entities.length;
    if (count == 0) return const SizedBox.shrink();
    final on = entities.where((e) => e.isActive).length;
    final cards = [
      ...buildSharedSections(
        entities: entities,
        sceneState: sceneState,
        scope: scope,
      ),
      AddComponentPicker(
        // One picker per selection: it remembers what it has open.
        key: ValueKey((entities.first.id, count)),
        entity: entities.first,
        others: entities.sublist(1),
        sceneState: sceneState,
        scope: scope,
      ),
    ];
    return ListView(
      padding: const EdgeInsets.all(8),
      scrollCacheExtent: const ScrollCacheExtent.pixels(400),
      children: [
        Container(
          height: 34,
          padding: const EdgeInsets.only(right: 4),
          decoration: BoxDecoration(
            color: EditorTheme.inputBg.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: EditorTheme.border),
          ),
          child: Row(
            children: [
              SceneTreeRowButton(
                icon: on == count
                    ? Icons.check_box_rounded
                    : on == 0
                    ? Icons.check_box_outline_blank_rounded
                    : Icons.indeterminate_check_box_rounded,
                tooltip: on == count
                    ? 'All on in the game — click to turn them off'
                    : on == 0
                    ? 'All off in the game — click to turn them on'
                    : '$on of $count on in the game — click to turn all on',
                faded: on == 0,
                onPressed: () => _setEnabled(entities, on < count),
              ),
              Expanded(
                child: Text(
                  '$count entities selected',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: EditorTheme.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              EditorButton(
                label: 'Group',
                icon: Icons.folder_open_rounded,
                onPressed: onGroupSelection,
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        _Notice(
          icon: Icons.select_all_rounded,
          tint: EditorTheme.primaryBright,
          message:
              'What is changed here is changed on all $count. The values are '
              '${entities.first.name ?? 'the first one'}\'s; a mark says '
              'where the others differ.',
        ),
        for (final card in cards)
          Padding(padding: const EdgeInsets.only(top: 6), child: card),
      ],
    );
  }

  void _setEnabled(List<Entity> entities, bool enabled) => scope.history.push(
    CompositeCommand(
      label: '${enabled ? 'Enable' : 'Disable'} ${entities.length} entities',
      commands: [
        for (final entity in entities)
          if (entity.isActive != enabled)
            SetEnabledCommand(
              sceneState: sceneState,
              entity: entity,
              enabled: enabled,
            ),
      ],
    ),
  );
}

// ── Per-entity inspector ──────────────────────────────────────────────────────

class _EntityInspector extends StatelessWidget {
  const _EntityInspector({
    super.key,
    required this.entity,
    required this.sceneState,
    required this.scope,
  });

  final Entity entity;
  final EditorSceneState sceneState;
  final EditorScope scope;

  @override
  Widget build(BuildContext context) {
    // Tags are in the header, with the entity; the Tag component's own
    // card would only say the same thing again.
    final sections = buildComponentSections(
      entity: entity,
      sceneState: sceneState,
      scope: scope,
      hidden: const {TagComponent},
    );
    sections.add(
      AddComponentPicker(entity: entity, sceneState: sceneState, scope: scope),
    );
    // What the modules add, after the components and the picker.
    for (final section in scope.inspectorSections) {
      if (section.appliesTo?.call(entity) ?? true) {
        sections.add(
          Builder(builder: (context) => section.build(context, entity, scope)),
        );
      }
    }

    // Switched off: what it is made of is not running, so nothing here
    // can be changed by accident. Said in words as well as in ink — a
    // panel that quietly ignores every click is worse than one that
    // explains itself.
    final off = !entity.isActive;

    // A list, not a column: only the cards in view (and a little either
    // side) are built. A card is a few hundred widgets, text fields above
    // all, and a selection builds the inspector afresh — every card of a
    // character took a quarter of a second in a debug build. A field being
    // typed in keeps its card while it is scrolled away.
    return ListView(
      padding: const EdgeInsets.all(8),
      scrollCacheExtent: const ScrollCacheExtent.pixels(400),
      children: [
        // Outside the part a switched-off entity greys out: its tick is
        // how it comes back on.
        EntityHeader(
          key: ValueKey(entity.id),
          entity: entity,
          scope: scope,
          sceneState: sceneState,
        ),
        const SizedBox(height: 6),
        // Why the panel is behaving oddly, said in the panel itself:
        // showing something other than the selection, refusing edits,
        // or sitting over an entity the viewport will not give up.
        if (off) ...[
          _Notice(
            icon: Icons.do_not_disturb_on_outlined,
            tint: EditorTheme.warning,
            message:
                'Switched off in the game. Turn it on with its tick '
                'above to edit it.',
          ),
          const SizedBox(height: 6),
        ],
        if (scope.view.isPinned(entity.id)) ...[
          _Notice(
            icon: Icons.push_pin_outlined,
            tint: EditorTheme.primaryBright,
            message:
                'Pinned to ${entity.name ?? 'this entity'}. The inspector '
                'stays here while you select other things.',
            actionLabel: 'Unpin',
            onAction: scope.view.unpin,
          ),
          const SizedBox(height: 6),
        ],
        if (scope.view.isLocked(entity.id)) ...[
          _Notice(
            icon: Icons.back_hand_outlined,
            tint: EditorTheme.textMuted,
            message:
                'Locked against picking: it cannot be grabbed in the '
                'viewport. Its fields still work.',
            actionLabel: 'Unlock',
            onAction: () => scope.view.toggleLocked(entity.id),
          ),
          const SizedBox(height: 6),
        ],
        for (int i = 0; i < sections.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i > 0 ? 6 : 0),
            child: IgnorePointer(
              ignoring: off,
              child: Opacity(opacity: off ? 0.45 : 1, child: sections[i]),
            ),
          ),
      ],
    );
  }
}

/// A line at the top of the inspector saying why it is behaving as it
/// is, and — where there is one — the way out.
class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.tint,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final Color tint;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
    decoration: BoxDecoration(
      color: tint.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: tint.withValues(alpha: 0.45)),
    ),
    child: Row(
      children: [
        Icon(icon, size: 13, color: tint),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: TextStyle(
              color: EditorTheme.textSecondary,
              fontSize: 10,
              height: 1.4,
            ),
          ),
        ),
        if (actionLabel != null && onAction != null)
          InkWell(
            onTap: onAction,
            borderRadius: BorderRadius.circular(4),
            child: Container(
              constraints: const BoxConstraints(minHeight: 24),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                actionLabel!,
                style: TextStyle(
                  color: tint,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
