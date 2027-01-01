import 'dart:async';

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/material.dart';
import 'package:just_debugger/just_debugger.dart' show DebuggerLogLevel;
import 'package:just_editor_core/io.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine/just_game_engine.dart';

import 'particle_presets.dart';
import 'particle_preview_renderer.dart';
import 'particle_workspace.dart';

/// 3-D particle effects in the editor (`*.particles.json`).
///
/// - **The effect window** ([ParticleEffectWorkspace]): an effect opens in
///   a window like the material windows — its emitters, every value of the
///   one picked in folding cards, and a live preview running the engine's
///   own particles on the file as it is edited.
/// - **New particle effect**, in a folder's menu: a new file, opened in the
///   window with the presets to start from (a muzzle's flash, sparks,
///   smoke, fire, an explosion, dust).
/// - **Particle effects in the Assets dock**, dropped on a 3-D scene as an
///   entity playing the effect ([ParticleEffect3DComponent]).
/// - A saved effect is read again by the game, so what plays next is the
///   new one.
///
/// One of the editor's own modules, for a game with 3-D graphics
/// ([isFor]), as `BuiltInGraphics3DModule` is.
class BuiltInParticlesModule extends EditorModule {
  /// The module for the project at [root] (the working directory when
  /// null).
  BuiltInParticlesModule({this.root, ParticlePreviewRenderer? previews})
    : _previews = previews;

  /// The module for [scope]: how the editor makes its built-ins. Its
  /// project folder is the scope's ([EditorScope.projectRoot]).
  static EditorModule make(EditorScope scope) =>
      BuiltInParticlesModule(root: scope.projectRoot);

  /// Whether the editor has this module for [engine]'s game: when it has
  /// 3-D graphics, which is what plays particle effects.
  static bool isFor(Engine engine) => engine.graphics3D != null;

  /// Its id.
  static const String moduleId = 'particles';

  /// The effect window's id.
  static const String workspaceId = 'particles.effect';

  /// The New particle effect action's id.
  static const String newEffectId = 'particles.new';

  /// What a particle effect is drawn in, in the Assets dock: the
  /// component's colour.
  static const Color color = Color(0xFFFFB74D);

  /// The project folder.
  final String? root;

  String get _root => (root ?? Directory.current.path).replaceAll(r'\', '/');

  ParticlePreviewRenderer? _previews;

  /// What the windows draw their previews with: made when the first opens.
  ParticlePreviewRenderer get previews =>
      _previews ??= ParticlePreviewRenderer(root: _root);

  final StreamController<String> _changes = StreamController.broadcast();

  // Files made here and not opened yet: they open offering the presets.
  final Set<String> _fresh = {};

  EditorScope? _scope;

  @override
  String get id => moduleId;

  @override
  String get name => 'Particles';

  @override
  IconData? get icon => Icons.auto_awesome;

  @override
  void onRegister(EditorModuleContext context) => _scope = context.scope;

  void _log(String message, {bool warn = false}) => _scope?.log.log(
    message,
    source: 'particles',
    level: warn ? DebuggerLogLevel.warning : DebuggerLogLevel.info,
  );

  // Not on a package's assets, which are the package's.
  static bool _ownFile(String path) =>
      path != 'packages' && !path.startsWith('packages/');

  @override
  List<WorkspaceDefinition> get workspaces => [
    WorkspaceDefinition(
      id: workspaceId,
      label: 'Particle effect',
      icon: Icons.auto_awesome,
      fileExtensions: const ['particles.json'],
      build: (context, workspace) => ParticleEffectWorkspace(
        path: workspace.path!,
        root: _root,
        workspace: workspace,
        renderer: previews,
        changes: _changes.stream,
        fresh: _fresh.remove(workspace.path),
      ),
    ),
  ];

  @override
  List<String> get dataFileSuffixes => const [ParticleEffectFile.ending];

  /// The particle effect kind: `.particles.json`, dropped on a 3-D scene
  /// as an entity that plays it.
  @internal
  late final AssetKind effectKind = AssetKind(
    'particleEffect',
    'Particle effects',
    icon: Icons.auto_awesome,
    color: color,
    endings: const [ParticleEffectFile.ending],
    filterable: true,
    drop: dropEffect,
    dropsIn: Dimensions.threeD,
  );

  @override
  List<AssetKind> get assetKinds => [effectKind];

  /// Makes an entity playing the effect [drop] carries, where it landed.
  @internal
  static Entity? dropEffect(AssetDrop drop) {
    final name = drop.path.substring(drop.path.lastIndexOf('/') + 1);
    final stem = name.endsWith(ParticleEffectFile.ending)
        ? name.substring(0, name.length - ParticleEffectFile.ending.length)
        : name;
    return drop.place([
      ParticleEffect3DComponent(effect: drop.path),
    ], name: stem);
  }

  @override
  List<AssetAction> get assetActions => [
    AssetAction(
      id: newEffectId,
      label: 'New particle effect',
      icon: Icons.auto_awesome,
      appliesTo: (path, {required isDirectory}) =>
          isDirectory && _ownFile(path),
      run: (scope, path) async {
        final String made;
        try {
          made = await newEffect(path);
        } on Object catch (error) {
          _log('Could not make it: $error', warn: true);
          return;
        }
        scope
          ..reloadAssets([made])
          ..openInWorkspace(made);
        _log('Made $made.');
      },
    ),
  ];

  /// Makes a new effect in [folder] (project-relative) — `effect`, or
  /// `effect_2` and on when that is taken — and gives its path. It opens
  /// offering the presets.
  @internal
  Future<String> newEffect(String folder) async {
    final dir = folder.endsWith('/')
        ? folder.substring(0, folder.length - 1)
        : folder;
    final at = dir.isEmpty ? '' : '$dir/';
    String pathOf(int n) =>
        '${at}effect${n == 1 ? '' : '_$n'}${ParticleEffectFile.ending}';
    var n = 1;
    while (await File('$_root/${pathOf(n)}').exists()) {
      n++;
    }
    final path = pathOf(n);
    await ProjectFiles.writeString(
      '$_root/$path',
      ParticlePreset.starter.encode(),
    );
    _fresh.add(path);
    return path;
  }

  /// A file changed on disk: an effect is read again by the game (what
  /// plays next is the new one), an image the windows draw with is made
  /// again.
  @override
  void onAssetChanged(String path) {
    if (ParticleEffectFile.isParticleEffectPath(path)) {
      final graphics = _scope?.engine?.graphics3D;
      if (graphics != null && graphics.isStarted) {
        graphics.particles.effects.reload(path);
      }
    }
    _previews?.forget(path);
    _changes.add(path);
  }

  @override
  void dispose() {
    if (_changes.isClosed) return;
    _changes.close();
    _fresh.clear();
  }
}
