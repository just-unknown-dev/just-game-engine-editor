import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:just_editor_core/io.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart' show GpuSurface;

import '../materials/material_window_kit.dart';
import 'decal_fields.dart';
import 'decal_presets.dart';
import 'decal_preview.dart';
import 'decal_preview_renderer.dart';
import 'decal_projection.dart';

part 'decal_workspace_cards.dart';
part 'decal_workspace_preview.dart';

/// A decal file (`*.decal.json`) with a live preview: the workspace a decal
/// opens in.
///
/// It looks and works as the particle and material windows do. On the
/// left, every value of the decal in folding cards — its look (a built-in
/// decal from a grid, or a project image and its normal map; a tint, how
/// much shows, how rough and metal it is, how strongly its normal map
/// shapes the light), its shape (size and turn, one value or random
/// between two; height over width; how far it reaches), its life
/// (lifetime, fading in and out) and the surfaces it takes (how it fades
/// on a surface met at an angle; whether it rides on moving things) — and
/// what is wrong with it.
///
/// The preview lays the decal with the engine's own decals on a stage of
/// test surfaces: a wall, the floor, a box's corner, a column and a ball
/// to show it wrapping, and a box sliding to and fro to show it riding
/// along. A click lays one; Spray lays many while held. An edit lays every
/// decal laid so far again, as it was. Lighting presets, how many a device
/// keeps, and the numbers: decals, triangles, meshes (draw calls), meshes
/// built, and the milliseconds a cut took. It draws with a renderer of its
/// own, only when something changed, never while the GPU is behind.
///
/// Its edits have an undo of their own; Save writes the file (what it holds
/// that a decal does not is kept), and the game reads it again.
class DecalWorkspace extends StatefulWidget {
  /// The workspace for the decal at [path] under [root].
  const DecalWorkspace({
    super.key,
    required this.path,
    required this.root,
    required this.workspace,
    this.renderer,
    this.changes,
    this.fresh = false,
    this.loadOnStart = true,
  });

  /// The decal, project-relative.
  final String path;

  /// The project folder.
  final String root;

  /// The editor's handle on the workspace.
  final WorkspaceContext workspace;

  /// What draws the preview; none (the decals are still laid, their
  /// numbers shown) when null or there is no GPU.
  final DecalPreviewRenderer? renderer;

  /// Paths of files that changed on disk, as the editor hears of them: an
  /// image the decal draws with.
  final Stream<String>? changes;

  /// Whether the file was just made: the presets to start from are offered
  /// first.
  final bool fresh;

  /// Whether it reads the file as it opens; a test calls
  /// [DecalWorkspaceState.load] itself instead.
  final bool loadOnStart;

  @override
  State<DecalWorkspace> createState() => DecalWorkspaceState();
}

/// The state of a [DecalWorkspace]; public for tests.
class DecalWorkspaceState extends State<DecalWorkspace>
    with SingleTickerProviderStateMixin {
  DecalFile _saved = const DecalFile();
  final List<DecalFile> _history = [const DecalFile()];
  // What made each step of [_history]: its undo's name.
  final List<String> _labels = [''];
  int _at = 0;
  Object? _error;
  bool _loaded = false;

  /// The decal as it will be saved.
  DecalFile get decal => _history[_at];

  /// Whether it differs from the file.
  bool get dirty => decal != _saved;

  /// Whether the file has been read.
  bool get loaded => _loaded;

  // A value being dragged or picked: shown, not yet an undo step.
  DecalFile? _live;

  /// What the fields and the preview show: a value being dragged, or
  /// [decal].
  DecalFile get drawn => _live ?? decal;

  // The Look card shows an image's fields before one is picked.
  bool _imagePicked = false;

  // ── The preview's (decal_workspace_preview.dart) ──────────────────────

  late final DecalPreview _preview = DecalPreview(
    path: widget.path,
    read: _readProjectFile,
  );
  final Render3DScene _scene = Render3DScene();
  final Render3DView _view = Render3DView();
  // The view as the overlays project it: a new one each time it moves.
  Matrix4? _projectionView;
  Matrix4? _unproject;
  final Vector3 _eye = Vector3.zero();
  GpuSurface? _surface;
  Renderer3D? _renderer;
  bool _noGpu = false, _hasPicture = false;
  Object? _drawError;
  late final Ticker _ticker = createTicker(_tick);
  int _lastTick = -1, _numbersAt = 0;
  bool _needsDraw = true;
  DecalFile? _pendingShow;
  int _drawnRebuilds = -1;
  final ValueNotifier<int> _frames = ValueNotifier(0);
  final ValueNotifier<int> _numbers = ValueNotifier(0);
  final ValueNotifier<int> _framing = ValueNotifier(0);
  static const double _startYaw = -0.42, _startPitch = -0.38;
  double _yaw = _startYaw, _pitch = _startPitch, _zoom = 1;
  Size _size = Size.zero;
  double _pixelRatio = 1;
  Timer? _resized;
  int _drawCalls = 0;
  // Where the pointer is over the preview, and the box a click would lay
  // there.
  Offset? _hover;
  Float32List _ghost = Float32List(0);
  // A press on the preview: where, with which buttons, whether it became a
  // drag, and a spray running.
  Offset? _downAt;
  int _downButtons = 0;
  bool _dragging = false;
  bool _spraying = false;
  Offset _sprayAt = Offset.zero;
  double _sprayCarry = 0;
  final math.Random _sprayRandom = math.Random(7);
  late final FutureOr<void> Function(bool) _onPresented = _presented;
  late final Function _onFailed = _failed;

  // The box a click lays, drawn over the preview.
  static const Color _ghostColor = Color(0xFF7FD4C1);

  static DecalLighting _lastLighting = DecalLighting.studio;
  static DecalPreviewQuality _lastQuality = DecalPreviewQuality.high;
  static bool _lastSpray = false, _lastMoving = true, _lastShowBox = true;
  DecalLighting _lighting = _lastLighting;
  bool _spray = _lastSpray, _showBox = _lastShowBox;

  late bool _fresh = widget.fresh;

  /// Whether the presets to start from are offered at the top: a new file
  /// not yet changed.
  bool get offersPresets => _fresh && _at == 0;

  /// The cards' panel's width, kept for the next decal.
  static double _lastPanelWidth = 380;
  double _panelWidth = _lastPanelWidth;
  final ValueNotifier<int> _widths = ValueNotifier(0);

  late final MaterialCardFolds _folds = MaterialCardFolds.of(
    widget.workspace.scope,
  );
  StreamSubscription<String>? _changes;

  /// What the file holds that a decal does not — a note added by hand,
  /// another tool's key — kept as it is and written back by [save].
  Map<String, Object?> _extra = const {};

  static const Set<String> _known = {
    'formatVersion',
    'sprite',
    'texture',
    'normalTexture',
    'size',
    'aspect',
    'depth',
    'rotation',
    'color',
    'opacity',
    'roughness',
    'metallic',
    'normalStrength',
    'lifetime',
    'fadeIn',
    'fadeOut',
    'angleFade',
    'onMoving',
    'projected',
  };

  static Map<String, Object?> _extraOf(Map<Object?, Object?> json) => {
    for (final MapEntry(:key, :value) in json.entries)
      if (key is String && !_known.contains(key)) key: value,
  };

  /// [file] as saved, with [extra] after its own keys.
  static String encode(DecalFile file, Map<String, Object?> extra) =>
      extra.isEmpty
      ? file.encode()
      : '${const JsonEncoder.withIndent('  ').convert({...file.toJson(), ...extra})}\n';

  File get _file =>
      File(PackageAssetPaths.of(widget.root).absolute(widget.path));

  Future<Uint8List> _readProjectFile(String path) =>
      File(PackageAssetPaths.of(widget.root).absolute(path)).readAsBytes();

  @override
  void initState() {
    super.initState();
    widget.workspace.setCloseGuard?.call(
      () async => mayLeaveUnsaved(context, dirty: dirty, save: save),
    );
    _changes = widget.changes?.listen(_changed);
    _initPreview();
    if (widget.loadOnStart) load();
  }

  void _changed(String path) {
    if (path == widget.path) return;
    _requestFrame();
  }

  /// Reads the file and starts the preview.
  Future<void> load() async {
    try {
      final text = await _file.readAsString();
      final file = DecalFile.parse(text);
      final extra = _extraOf(jsonDecode(text) as Map);
      if (!mounted) return;
      setState(() {
        _extra = extra;
        _saved = file;
        _history
          ..clear()
          ..add(file);
        _labels
          ..clear()
          ..add('');
        _at = 0;
        _loaded = true;
        _error = null;
      });
      await _previewLoaded();
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  /// Puts [next] in as the decal, one undo step named [label]. Nothing is
  /// edited until the file is read: one that could not be is never written
  /// over with the defaults shown meanwhile.
  void edit(DecalFile next, {String label = 'Edit'}) {
    if (!_loaded) return;
    _live = null;
    if (next == decal) {
      _show();
      return;
    }
    setState(() {
      _history
        ..removeRange(_at + 1, _history.length)
        ..add(next);
      _labels
        ..removeRange(_at + 1, _labels.length)
        ..add(label);
      _at = _history.length - 1;
    });
    _show();
  }

  /// Changes the decal as [change] says, one undo step.
  void change(
    DecalFile Function(DecalFile f) change, {
    String label = 'Edit',
  }) => edit(change(decal), label: label);

  /// Shows [change] of what is [drawn] without an undo step: a value being
  /// dragged or picked. [edit] puts it in for good; [endPreview] lets it
  /// go. Without [rebuild] only the preview follows it, not the window.
  void preview(DecalFile Function(DecalFile f) change, {bool rebuild = true}) {
    if (!_loaded) return;
    final live = change(decal);
    if (rebuild) {
      setState(() => _live = live);
    } else {
      _live = live;
    }
    _show();
  }

  /// Stops showing a [preview].
  void endPreview() {
    if (_live == null) return;
    setState(() => _live = null);
    _show();
  }

  // What the window's parts build again with (their extensions can't call
  // setState themselves).
  void _update(VoidCallback change) => setState(change);

  /// Steps back through the edits.
  void undo() {
    if (_at == 0) return;
    setState(() {
      _live = null;
      _at--;
    });
    _show();
  }

  /// Steps forward again.
  void redo() {
    if (_at >= _history.length - 1) return;
    setState(() {
      _live = null;
      _at++;
    });
    _show();
  }

  // Why [path] can't be written, or null when it can.
  String? _readOnly(String path) =>
      PackageAssetPaths.of(widget.root).isWritable(path)
      ? null
      : "$path is in pub's shared cache, used by every project: it can't be "
            'changed here.';

  /// Writes the file, whole or not at all; whether it went through. Never
  /// when the file was not read ([load]).
  Future<bool> save() async {
    if (!_loaded) return false;
    final current = decal;
    if (_readOnly(widget.path) case final why?) {
      if (mounted) setState(() => _error = why);
      return false;
    }
    try {
      await ProjectFiles.writeString(_file.path, encode(current, _extra));
      _saved = current;
      if (mounted) setState(() => _error = null);
      widget.workspace.reloadAssets?.call(widget.path);
      return true;
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
      return false;
    }
  }

  /// Replaces the decal with [preset]'s, one undo step.
  void applyPreset(DecalPreset preset) {
    edit(preset.file, label: preset.label);
    setState(() {
      _fresh = false;
      _imagePicked = false;
    });
  }

  /// What is wrong with the decal: [DecalFile.validate]'s problems, then
  /// the window's own hints.
  List<String> problems() {
    final f = drawn;
    return [
      ...f.validate(),
      if (f.texture.isEmpty && !DecalSprites.byName.containsKey(f.sprite))
        'There is no built-in decal "${f.sprite}": a bullet hole is drawn.',
      if (f.texture.isEmpty && f.normalTexture.isNotEmpty)
        'Its normal map is used only with an image of its own.',
      if (f.angleFade.$2 > 90)
        'Past 90° its angle fade lays it on the backs of what it reaches.',
    ];
  }

  /// The preview's keys, as its shortcut list says them.
  static String get shortcuts =>
      'Click  lay one      S  spray (hold and drag)\n'
      'Drag, right-drag  turn      Wheel, + / −  zoom      F  frame it again\n'
      'C  clear      M  the moving box      B  the box a click lays\n'
      '${EditorKeys.withPrimary('S')}  save      '
      '${EditorKeys.withPrimary('Z')} / ${EditorKeys.withPrimary('Y')}  undo, '
      'redo';

  KeyEventResult _onKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final ctrl = EditorKeys.primaryPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (!ctrl) {
      if (WorkspaceKeyScope.isTyping) return KeyEventResult.ignored;
      if (HardwareKeyboard.instance.isAltPressed || EditorKeys.otherPressed) {
        return KeyEventResult.ignored;
      }
      switch (event.logicalKey) {
        case LogicalKeyboardKey.keyS:
          setSpray(!_spray);
        case LogicalKeyboardKey.keyC:
          clearDecals();
        case LogicalKeyboardKey.keyM:
          setMoving(!_preview.moving);
        case LogicalKeyboardKey.keyB:
          setShowBox(!_showBox);
        case LogicalKeyboardKey.keyF:
          fit();
        case LogicalKeyboardKey.equal:
        case LogicalKeyboardKey.numpadAdd:
          zoomBy(1);
        case LogicalKeyboardKey.minus:
        case LogicalKeyboardKey.numpadSubtract:
          zoomBy(-1);
        default:
          return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    if (event is KeyRepeatEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.keyZ when shift:
      case LogicalKeyboardKey.keyY:
        redo();
      case LogicalKeyboardKey.keyZ:
        undo();
      case LogicalKeyboardKey.keyS:
        save();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// The ✕: it goes, once its unsaved work is saved or let go.
  Future<void> _close() async {
    if (await mayLeaveUnsaved(context, dirty: dirty, save: save)) {
      widget.workspace.onClose();
    }
  }

  @override
  void dispose() {
    _changes?.cancel();
    _widths.dispose();
    _disposePreview();
    super.dispose();
  }

  TextStyle get _label => TextStyle(color: EditorTheme.textMuted, fontSize: 11);

  @override
  Widget build(BuildContext context) {
    final name = widget.path.substring(widget.path.lastIndexOf('/') + 1);
    return WorkspaceKeyScope(
      onKey: _onKey,
      child: ColoredBox(
        color: EditorTheme.panelBg,
        child: Column(
          children: [
            WorkspaceHeader(
              icon: Icons.approval,
              title: 'Decal',
              file: name,
              dirty: dirty,
              onSave: _loaded ? save : null,
              onUndo: _at > 0 ? undo : null,
              onRedo: _at < _history.length - 1 ? redo : null,
              undoLabel: _at > 0 ? _labels[_at] : null,
              redoLabel: _at < _history.length - 1 ? _labels[_at + 1] : null,
              tools: [if (_loaded) _presetMenu()],
              fullScreen: widget.workspace.fullScreen,
              onToggleFullScreen: widget.workspace.onToggleFullScreen,
              onClose: _close,
            ),
            Expanded(child: _loaded ? _panels() : _unread()),
          ],
        ),
      ),
    );
  }

  // The cards and the preview side by side, the cards as wide as they are
  // dragged to.
  Widget _panels() => ValueListenableBuilder<int>(
    valueListenable: _widths,
    builder: (context, _, _) => Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: _panelWidth, child: _side()),
        PanelResizeHandle(onDrag: (dx) => setPanelWidth(_panelWidth + dx)),
        Expanded(child: _previewPane()),
      ],
    ),
  );

  /// Sizes the cards' panel [width] logical pixels wide.
  void setPanelWidth(double width) {
    _panelWidth = _lastPanelWidth = width.clamp(300, 640).toDouble();
    _widths.value++;
  }

  Widget _presetMenu() => SizedBox(
    width: 150,
    child: EditorDropdown<String>(
      value: null,
      hint: 'Start from…',
      tooltip: 'Replaces the decal with a preset, as one undo step',
      options: [
        for (final p in DecalPreset.all)
          EditorDropdownOption(value: p.id, label: p.label, detail: p.detail),
      ],
      onChanged: (id) {
        final preset = DecalPreset.byId(id);
        if (preset != null) applyPreset(preset);
      },
    ),
  );

  Widget _note(String text, {Color? color}) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
    child: Text(
      text,
      style: color == null ? _label : TextStyle(color: color, fontSize: 11),
    ),
  );

  // Until the file is read — or when it could not be — only that, and a
  // way to read it again: fields over the defaults would save those over
  // the file.
  Widget _unread() => ListView(
    children: [
      const SizedBox(height: 8),
      if (_error == null)
        _note('Loading…')
      else ...[
        _note("Can't be read: $_error", color: EditorTheme.warning),
        _note(
          'Nothing is saved over it. Put the file right (it is JSON) and read '
          'it again.',
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Align(
            alignment: Alignment.centerLeft,
            child: EditorButton(
              label: 'Read it again',
              icon: Icons.refresh,
              kind: EditorButtonKind.ghost,
              onPressed: load,
            ),
          ),
        ),
      ],
    ],
  );
}
