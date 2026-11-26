import 'dart:async';

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/material.dart';
import 'package:just_debugger/just_debugger.dart' show DebuggerLogLevel;
import 'package:just_editor_core/io.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine/just_game_engine.dart';

import 'decal_fields.dart';
import 'decal_gizmo.dart';
import 'decal_presets.dart';
import 'decal_preview_renderer.dart';
import 'decal_stamp_state.dart';
import 'decal_workspace.dart';

/// 3-D decals in the editor (`*.decal.json`).
///
/// - **The decal window** ([DecalWorkspace]): a decal opens in a window
///   like the particle and material windows — every value in folding
///   cards, and a live preview laying it with the engine's own decals on a
///   stage of test surfaces.
/// - **New decal**, in a folder's menu: a new file, opened in the window
///   with the presets to start from (holes, a scorch, a crack, a splat,
///   grime, a puddle, a footprint, a road's arrow and stripe).
/// - **Decals in the Assets dock**, pictured as they look; dropped on a
///   3-D scene as an entity laying it on the surface it landed on
///   ([Decal3DComponent]), facing into it.
/// - **In the scene view**: a selected decal entity's box — where it lays
///   its decal and how far it reaches ([DecalBoxOverlay]); picking a decal
///   entity by that box, and placing through it ([DecalRayTest]). The 3-D
///   designer's Stamp decal tool and its DECALS section lay them with a
///   click (`DecalStamp3DTool`, `DecalsPanel`).
/// - A saved decal is read again by the game, and the scene's decals using
///   it are laid again.
///
/// One of the editor's own modules, for a game with 3-D graphics ([isFor]),
/// as `BuiltInGraphics3DModule` is.
class BuiltInDecalsModule extends EditorModule {
  /// The module for the project at [root] (the working directory when
  /// null).
  BuiltInDecalsModule({this.root, DecalPreviewRenderer? previews})
    : _previews = previews;

  /// The module for [scope]: how the editor makes its built-ins. Its
  /// project folder is the scope's ([EditorScope.projectRoot]).
  static EditorModule make(EditorScope scope) =>
      BuiltInDecalsModule(root: scope.projectRoot);

  /// Whether the editor has this module for [engine]'s game: when it has
  /// 3-D graphics, which lays decals.
  static bool isFor(Engine engine) => engine.graphics3D != null;

  /// Its id.
  static const String moduleId = 'decals';

  /// The decal window's id.
  static const String workspaceId = 'decals.decal';

  /// The New decal action's id.
  static const String newDecalId = 'decals.new';

  /// What a decal is drawn in, in the Assets dock: the component's colour.
  static const Color color = Color(0xFF90A4AE);

  /// The project folder.
  final String? root;

  String get _root => (root ?? Directory.current.path).replaceAll(r'\', '/');

  DecalPreviewRenderer? _previews;

  /// What the windows draw their previews with: made when the first opens.
  DecalPreviewRenderer get previews =>
      _previews ??= DecalPreviewRenderer(root: _root);

  final StreamController<String> _changes = StreamController.broadcast();

  // Files made here and not opened yet: they open offering the presets.
  final Set<String> _fresh = {};

  EditorScope? _scope;

  DecalFileCache? _files;

  /// The decal files the Assets dock and the designer picture.
  DecalFileCache get files => _files ??= (_scope == null
      ? DecalFileCache(root: _root)
      : DecalFileCache.of(_scope!));

  @override
  String get id => moduleId;

  @override
  String get name => 'Decals';

  @override
  IconData? get icon => Icons.approval;

  @override
  void onRegister(EditorModuleContext context) => _scope = context.scope;

  void _log(String message, {bool warn = false}) => _scope?.log.log(
    message,
    source: 'decals',
    level: warn ? DebuggerLogLevel.warning : DebuggerLogLevel.info,
  );

  // Not on a package's assets, which are the package's.
  static bool _ownFile(String path) =>
      path != 'packages' && !path.startsWith('packages/');

  @override
  List<WorkspaceDefinition> get workspaces => [
    WorkspaceDefinition(
      id: workspaceId,
      label: 'Decal',
      icon: Icons.approval,
      fileExtensions: const ['decal.json'],
      build: (context, workspace) => DecalWorkspace(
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
  List<String> get dataFileSuffixes => const [DecalFile.ending];

  /// The decal kind: `.decal.json`, pictured as it looks, dropped on a 3-D
  /// scene as an entity laying it on what it landed on.
  @internal
  late final AssetKind decalKind = AssetKind(
    'decal',
    'Decals',
    icon: Icons.approval,
    color: color,
    endings: const [DecalFile.ending],
    filterable: true,
    preview: (context, index, entry, size) =>
        DecalThumbnail(path: entry.path, files: files, size: size),
    drop: dropDecal,
    dropsIn: Dimensions.threeD,
  );

  @override
  List<AssetKind> get assetKinds => [decalKind];

  /// Makes an entity laying the decal [drop] carries on the surface it
  /// landed on, facing into it, as Stamp decal does.
  @internal
  static Entity? dropDecal(AssetDrop drop) {
    final at = drop.surface ?? SurfacePoint(drop.at, Vector3(0, -1, 0));
    final state = DecalStampState.of(drop.scope);
    // The view's way, as Stamp decal lays it.
    final view = drop.scope.editorView;
    return drop.place(
      DecalStamps.componentsFor(
        drop.path,
        at,
        scale: state.scale.value,
        reach: state.reach.value,
        spinDegrees: state.spin.value,
        toward: view.isPlanar ? null : DecalStamps.viewUp(view, at),
      ),
      name: DecalStamps.stemOf(drop.path),
    );
  }

  @override
  List<AssetAction> get assetActions => [
    AssetAction(
      id: newDecalId,
      label: 'New decal',
      icon: Icons.approval,
      appliesTo: (path, {required isDirectory}) =>
          isDirectory && _ownFile(path),
      run: (scope, path) async {
        final String made;
        try {
          made = await newDecal(path);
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

  /// Makes a new decal in [folder] (project-relative) — `decal`, or
  /// `decal_2` and on when that is taken — and gives its path. It opens
  /// offering the presets.
  @internal
  Future<String> newDecal(String folder) async {
    final dir = folder.endsWith('/')
        ? folder.substring(0, folder.length - 1)
        : folder;
    final at = dir.isEmpty ? '' : '$dir/';
    String pathOf(int n) =>
        '${at}decal${n == 1 ? '' : '_$n'}${DecalFile.ending}';
    var n = 1;
    while (await File('$_root/${pathOf(n)}').exists()) {
      n++;
    }
    final path = pathOf(n);
    await ProjectFiles.writeString(
      '$_root/$path',
      DecalPreset.starter.encode(),
    );
    _fresh.add(path);
    return path;
  }

  @override
  List<EntityRayTest> get pickTests => const [DecalRayTest()];

  @override
  List<ViewportOverlay> get viewportOverlays => [DecalBoxOverlay()];

  /// A file changed on disk: a decal is read again by the game, and the
  /// scene's decals laying it are laid again (a laid decal is cut once);
  /// its picture is drawn again.
  @override
  void onAssetChanged(String path) {
    if (DecalFile.isDecalPath(path)) {
      files.forget(path);
      final scope = _scope;
      final graphics = scope?.engine?.graphics3D;
      if (scope != null && graphics != null && graphics.isStarted) {
        relay(graphics.decals, scope.world, path);
      }
    }
    _changes.add(path);
  }

  /// Has [decals] read [path] again, and every [Decal3DComponent] of
  /// [world] laying it lay it again: its laid decal goes, and the
  /// component's system lays the new one at its next step.
  static void relay(Decals3D decals, World world, String path) {
    decals.files.reload(path);
    for (final e in world.query([Decal3DComponent])) {
      final c = e.getComponent<Decal3DComponent>()!;
      final laid = c.laid;
      if (c.decal == path && laid != null) decals.remove(laid);
    }
  }

  @override
  void dispose() {
    if (_changes.isClosed) return;
    _changes.close();
    _fresh.clear();
  }
}
