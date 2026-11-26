import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine/just_game_engine.dart' as jge;
import 'package:just_game_engine/just_game_engine_3d.dart' as g3;
import 'package:just_signals/just_signals.dart';

import '../entities/scope_entities.dart';
import '../prefabs/prefab_placement.dart';
import 'decal_fields.dart';
import 'decal_projection.dart';
import 'decal_stamp_state.dart';

/// The 3-D designer's Stamp decal: a click on a surface lays the decal in
/// hand (chosen in DECALS) there — an entity with a [g3.Decal3DComponent],
/// standing off the surface by half its reach and facing into it, saved
/// with the scene. What a click would make is drawn first, as a box.
///
/// - A drag lays a row of them, a decal's width apart (a road's stripes),
///   as one undo step.
/// - Shift+wheel turns it; a random turn varies each one.
/// - Alt+click picks up the decal of a decal entity under the pointer.
///
/// On a wall the decal's up is the world's; on a floor, away from the
/// view. Its box goes through decal entities to the surface beneath.
class DecalStamp3DTool extends LevelToolHandler {
  /// A tool stamping in [scope].
  DecalStamp3DTool({required this.scope, math.Random? random})
    : _random = random ?? math.Random();

  /// The editor.
  final EditorScope scope;

  /// Its id.
  static const String toolId = 'decalStamp';

  /// How far one notch of the wheel turns it (degrees).
  static const double spinNotch = 15;

  /// Whether [scope]'s game lays decals: when its engine has the decal
  /// component's definition (3-D graphics).
  static bool isFor(EditorScope scope) =>
      scope.definitions.definitionByType('Decal3DComponent') != null;

  final math.Random _random;

  /// What it lays and how.
  DecalStampState get state => DecalStampState.of(scope);

  // A stroke: what it has made, and where the last one went.
  List<jge.Entity>? _stroke;
  String? _strokeDecal;
  jge.Vector3? _last;
  // The random part of the next one's turn.
  double _roll = 0;

  @override
  String get id => toolId;

  @override
  String get label => 'Stamp decal';

  @override
  IconData get icon => Icons.approval;

  @override
  String? get shortcut => 'K';

  @override
  String? get description =>
      'Click a surface to lay the decal chosen in DECALS on it; drag to lay '
      'a row; Shift+wheel to turn it; Alt+click to pick one up';

  @override
  int get order => 32;

  @override
  String get group => ToolGroups.shapes;

  @override
  jge.Dimensions get dimensions => jge.Dimensions.threeD;

  double get _spin => state.spin.value + _roll;

  void _reroll() {
    final range = state.randomTurn.value;
    _roll = range <= 0 ? 0 : (_random.nextDouble() * 2 - 1) * range;
  }

  @override
  void onActivate() => _reroll();

  @override
  void onDeactivate() {
    onCancel();
    state.ghost.value = null;
  }

  @override
  void onPointerExit() {
    if (_stroke == null) state.ghost.value = null;
  }

  @override
  void onPointerHover(ToolContext context) => _show(context);

  @override
  bool onPointerDown(ToolContext context) {
    final space = context.space;
    if (space == null) return false;
    // A stroke still open — its release lost to a window that lost focus:
    // what it made is kept, as its own step, before this one begins.
    if (_stroke != null) onCancel();
    if (context.isAltDown) {
      _pickUp(context, space);
      return true;
    }
    final path = state.inHand.value;
    if (path == null) {
      context.controller.setStatus('Choose a decal in DECALS');
      return true;
    }
    final at = space.snappedSurface();
    _stroke = [_make(context, path, at, space)];
    _strokeDecal = path;
    _last = jge.Vector3.copy(at.position);
    _reroll();
    _show(context);
    return true;
  }

  @override
  void onPointerMove(ToolContext context) {
    final stroke = _stroke;
    final space = context.space;
    final path = _strokeDecal;
    if (stroke == null || space == null || path == null) {
      _show(context);
      return;
    }
    final at = space.snappedSurface(ignore: stroke.toSet());
    final last = _last;
    // A hair short counts: where a ray meets a surface is never exact.
    if (last == null || (at.position - last).length >= _spacing(path) * 0.999) {
      stroke.add(_make(context, path, at, space));
      _last = jge.Vector3.copy(at.position);
      _reroll();
    }
    _show(context);
  }

  @override
  void onPointerUp(ToolContext context) {
    final count = _stroke?.length ?? 0;
    final name = _strokeDecal == null
        ? 'decal'
        : DecalStamps.stemOf(_strokeDecal!);
    _finish();
    if (count > 0) {
      context.controller.setStatus(
        count == 1 ? 'Stamped $name' : 'Stamped $count × $name',
      );
    }
  }

  @override
  void onCancel() => _finish();

  // Records what the stroke made, as one step.
  void _finish() {
    final stroke = _stroke;
    final path = _strokeDecal;
    _stroke = null;
    _strokeDecal = null;
    _last = null;
    if (stroke == null || stroke.isEmpty) return;
    final name = path == null ? 'decal' : DecalStamps.stemOf(path);
    scope.entities.recordPlaced(
      stroke,
      stroke.length == 1 ? 'Stamp $name' : 'Stamp ${stroke.length} × $name',
    );
  }

  @override
  bool onScroll(ToolContext context, Offset delta) {
    if (!context.isShiftDown) return false;
    // Shift turns a wheel's turn sideways on some systems.
    final turn = delta.dy != 0 ? delta.dy : delta.dx;
    if (turn == 0) return true;
    final spin = state.spin;
    spin.value =
        ((spin.value + (turn > 0 ? spinNotch : -spinNotch)) % 360 + 360) % 360;
    _show(context);
    context.controller.setStatus('Turn ${spin.value.round()}°');
    return true;
  }

  @override
  bool onKey(LogicalKeyboardKey key, ToolContext context) {
    if (key == LogicalKeyboardKey.escape && state.ghost.value != null) {
      state.ghost.value = null;
      return true;
    }
    return false;
  }

  // A decal's width apart, or a little at the least.
  double _spacing(String path) {
    final width = (_fileOf(path)?.size.$2 ?? 0.5) * state.scale.value;
    return math.max(width, 0.05);
  }

  g3.Decals3D? get _decals => scope.world.context.decals3D;

  // The decal file at [path], as the game has read it, else as the editor
  // has; null while it is read.
  g3.DecalFile? _fileOf(String path) =>
      _decals?.files.dataOf(path)?.file ?? DecalFileCache.of(scope).known(path);

  jge.Entity _make(
    ToolContext context,
    String path,
    SurfacePoint at,
    SpaceContext space,
  ) => context.world.createEntityWithComponents(
    DecalStamps.componentsFor(
      path,
      at,
      scale: state.scale.value,
      reach: state.reach.value,
      spinDegrees: _spin,
      toward: DecalStamps.viewUp(space.view, at),
    ),
    name: scope.entities.uniqueName(DecalStamps.stemOf(path)),
  );

  // The box a click would make, where the pointer is.
  void _show(ToolContext context) {
    final space = context.space;
    final path = state.inHand.value;
    if (space == null || path == null) {
      state.ghost.value = null;
      return;
    }
    final at = space.snappedSurface(ignore: _stroke?.toSet() ?? const {});
    state.ghost.value = DecalStamps.projectionFor(
      path,
      at,
      decals: _decals,
      file: _fileOf(path),
      scale: state.scale.value,
      reach: state.reach.value,
      spinDegrees: _spin,
      toward: DecalStamps.viewUp(space.view, at),
    );
  }

  // Takes up the decal of the decal entity whose box holds the point under
  // the pointer (the nearest to it), or says there is none.
  void _pickUp(ToolContext context, SpaceContext space) {
    final at = space.surface().position;
    String? found;
    var best = double.infinity;
    for (final e in context.world.query([
      jge.TransformComponent,
      g3.Decal3DComponent,
    ])) {
      final box = DecalProjection.of(e);
      if (box == null || !box.contains(at)) continue;
      final d = (box.centre - at).length;
      if (d < best) {
        best = d;
        found = e.getComponent<g3.Decal3DComponent>()!.decal;
      }
    }
    if (found == null || found.isEmpty) {
      context.controller.setStatus('No decal there to pick up');
      return;
    }
    state.inHand.value = found;
    context.controller.setStatus('In hand: ${DecalStamps.stemOf(found)}');
  }

  @override
  Widget? buildOptions(BuildContext context, ToolOptionsContext options) =>
      DecalStampOptions(state: state);
}

/// Stamp decal's settings, at the left of the status bar: the decal in
/// hand, its size, how far it reaches, its turn and a random turn.
class DecalStampOptions extends StatelessWidget {
  /// The settings of [state].
  const DecalStampOptions({super.key, required this.state});

  /// What they set.
  final DecalStampState state;

  static String _num(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SignalBuilder<String?>(
        signal: state.inHand,
        builder: (context, path, _) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.approval, size: 14, color: EditorTheme.textSecondary),
              const SizedBox(width: 3),
              Text(
                path == null ? 'No decal (DECALS)' : DecalStamps.stemOf(path),
                style: TextStyle(
                  color: path == null
                      ? EditorTheme.textMuted
                      : EditorTheme.textSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(width: 6),
      SignalBuilder<double>(
        signal: state.scale,
        builder: (context, v, _) => _Choice<double>(
          tooltip: 'Its size: times what its file says',
          icon: Icons.open_in_full,
          value: v,
          label: (v) => '×${_num(v)}',
          values: const [0.25, 0.5, 0.75, 1, 1.5, 2, 3, 5],
          onChanged: (v) => state.scale.value = v,
        ),
      ),
      SignalBuilder<double>(
        signal: state.reach,
        builder: (context, v, _) => _Choice<double>(
          tooltip:
              'How far it reaches through what it lands on: deeper covers '
              'rough ground, shallower keeps off what is behind',
          icon: Icons.straighten,
          value: v,
          label: (v) => '${_num(v)} m',
          values: const [0.1, 0.25, 0.5, 1, 2],
          onChanged: (v) => state.reach.value = v,
        ),
      ),
      SignalBuilder<double>(
        signal: state.spin,
        builder: (context, v, _) => _Choice<double>(
          tooltip: 'Its turn about the surface (Shift+wheel)',
          icon: Icons.rotate_right,
          value: v,
          label: (v) => '${v.round()}°',
          values: const [0, 45, 90, 135, 180, 225, 270, 315],
          onChanged: (v) => state.spin.value = v,
        ),
      ),
      SignalBuilder<double>(
        signal: state.randomTurn,
        builder: (context, v, _) => _Choice<double>(
          tooltip: 'A random turn for each, up to this far either way',
          icon: Icons.casino_outlined,
          value: v,
          label: (v) => v == 0 ? 'Turn' : '±${v.round()}°',
          values: const [0, 15, 45, 90, 180],
          onChanged: (v) => state.randomTurn.value = v,
        ),
      ),
    ],
  );
}

/// A small picker in the status bar: a value from a few.
class _Choice<T> extends StatelessWidget {
  const _Choice({
    required this.tooltip,
    required this.icon,
    required this.value,
    required this.label,
    required this.values,
    required this.onChanged,
  });

  final String tooltip;
  final IconData icon;
  final T value;
  final String Function(T value) label;
  final List<T> values;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => PopupMenuButton<T>(
    tooltip: tooltip,
    initialValue: value,
    color: EditorTheme.menuBg,
    position: PopupMenuPosition.over,
    onSelected: onChanged,
    itemBuilder: (context) => [
      for (final v in values)
        PopupMenuItem(
          value: v,
          height: 28,
          child: Text(
            label(v),
            style: TextStyle(
              color: v == value
                  ? EditorTheme.textPrimary
                  : EditorTheme.textSecondary,
              fontSize: 11,
            ),
          ),
        ),
    ],
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: EditorTheme.textSecondary),
          const SizedBox(width: 3),
          Text(
            label(value),
            style: TextStyle(color: EditorTheme.textSecondary, fontSize: 11),
          ),
        ],
      ),
    ),
  );
}
