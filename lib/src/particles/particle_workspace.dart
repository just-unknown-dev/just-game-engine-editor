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
import '../materials/materials_3d/material_3d_preview.dart'
    show PreviewBackdrop;
import 'particle_effect_edits.dart';
import 'particle_fields.dart';
import 'particle_presets.dart';
import 'particle_preview.dart';
import 'particle_preview_renderer.dart';
import 'particle_shape_gizmo.dart';

part 'particle_workspace_emitters.dart';
part 'particle_workspace_modules.dart';
part 'particle_workspace_preview.dart';

/// A particle effect file (`*.particles.json`) with a live preview: the
/// workspace an effect opens in.
///
/// It looks and works as the material windows do. On the left, the effect's
/// emitters — added (blank, or one of a preset's), taken away, duplicated,
/// dragged into another order, switched on and off and renamed (what fires
/// an emitter follows it to its new name) — and what is wrong with the
/// effect. Beside them the emitter picked, in folding cards: emission,
/// shape, start, forces, over life, collision, sub-emitters, render and
/// quality; ranges as one value or a random one between two, colours with
/// the editor's colour picker, curves and gradients drawn to drag, sprites
/// from a grid of the built-in ones.
///
/// The preview runs a real [Particles3D] on the file as it is edited (a
/// value being dragged shows at once) — play, pause, restart, scrub, speed
/// and loop, a quality to show it at, the emitter's shape drawn over it,
/// and how many particles, how long their simulation takes and how many
/// draw calls they make. It draws with a renderer of its own, only while
/// it plays or something changed, and never while the GPU is behind: the
/// game's view is not kept waiting.
///
/// Its edits have an undo of their own; Save writes the file (what it holds
/// that an effect does not is kept), and the game reads it again.
class ParticleEffectWorkspace extends StatefulWidget {
  /// The workspace for the effect at [path] under [root].
  const ParticleEffectWorkspace({
    super.key,
    required this.path,
    required this.root,
    required this.workspace,
    this.renderer,
    this.changes,
    this.fresh = false,
    this.loadOnStart = true,
  });

  /// The effect, project-relative.
  final String path;

  /// The project folder.
  final String root;

  /// The editor's handle on the workspace.
  final WorkspaceContext workspace;

  /// What draws the preview; none (the simulation still runs, its numbers
  /// shown) when null or there is no GPU.
  final ParticlePreviewRenderer? renderer;

  /// Paths of files that changed on disk, as the editor hears of them: an
  /// image an emitter draws with.
  final Stream<String>? changes;

  /// Whether the file was just made: the presets to start from are offered
  /// first.
  final bool fresh;

  /// Whether it reads the file as it opens; a test calls
  /// [ParticleEffectWorkspaceState.load] itself instead.
  final bool loadOnStart;

  @override
  State<ParticleEffectWorkspace> createState() =>
      ParticleEffectWorkspaceState();
}

/// The state of a [ParticleEffectWorkspace]; public for tests.
class ParticleEffectWorkspaceState extends State<ParticleEffectWorkspace>
    with SingleTickerProviderStateMixin {
  ParticleEffectFile _saved = const ParticleEffectFile();
  final List<ParticleEffectFile> _history = [const ParticleEffectFile()];
  // What made each step of [_history]: its undo's name.
  final List<String> _labels = [''];
  int _at = 0;
  Object? _error;
  bool _loaded = false;

  /// The effect as it will be saved.
  ParticleEffectFile get effect => _history[_at];

  /// Whether it differs from the file.
  bool get dirty => effect != _saved;

  /// Whether the file has been read.
  bool get loaded => _loaded;

  // A value being dragged or picked: shown, not yet an undo step.
  ParticleEffectFile? _live;

  /// What the fields and the preview show: a value being dragged, or
  /// [effect].
  ParticleEffectFile get drawn => _live ?? effect;

  /// The emitter picked (its index), or -1 for the effect's own settings.
  int get selected => _selected;
  int _selected = 0;

  // The emitter whose name is being typed, or null.
  int? _renaming;

  // The Render card shows an image's fields before one is picked, and a
  // model's before one is named.
  bool _imagePicked = false;
  bool _modelPicked = false;

  // ── The preview's (particle_workspace_preview.dart) ────────────────────

  late final ParticlePreview _sim = ParticlePreview(path: widget.path);
  final Render3DScene _scene = Render3DScene();
  final Render3DView _view = Render3DView();
  // The view as the overlays project it: a new one each time it moves.
  Matrix4? _projectionView;
  final Vector3 _centre = Vector3.zero();
  GpuSurface? _surface;
  Renderer3D? _renderer;
  bool _noGpu = false, _hasPicture = false;
  Object? _drawError;
  late final Ticker _ticker = createTicker(_tick);
  // The ticker's last time and when the numbers were last shown,
  // microseconds; -1 before the first frame.
  int _lastTick = -1, _numbersAt = 0;
  bool _needsDraw = true;
  ParticleEffectFile? _pendingShow;
  double? _pendingSeek;
  // Bumped when a frame is presented (the picture), each step (the scrub
  // bar), a few times a second (the numbers) and when the view moves.
  final ValueNotifier<int> _frames = ValueNotifier(0);
  final ValueNotifier<int> _clock = ValueNotifier(0);
  final ValueNotifier<int> _numbers = ValueNotifier(0);
  final ValueNotifier<int> _framing = ValueNotifier(0);
  static const double _startYaw = -0.75, _startPitch = -0.3;
  double _yaw = _startYaw, _pitch = _startPitch, _zoom = 1;
  double _extent = 1;
  Size _size = Size.zero;
  double _pixelRatio = 1;
  Timer? _resized;
  int _drawCalls = 0;
  MeshInstance? _floorInstance;
  Float64List _shapeLines = Float64List(0);
  Float64List _forwardLines = Float64List(0);
  bool _scrubbing = false, _playingBeforeScrub = false;
  // Kept once, so a frame makes no closure of its own.
  late final FutureOr<void> Function(bool) _onPresented = _presented;
  late final Function _onFailed = _failed;

  static ParticleAim _lastAim = ParticleAim.forward;
  static PreviewBackdrop _lastBackdrop = PreviewBackdrop.dark;
  static bool _lastShowShape = true, _lastFloor = false, _lastLoop = true;
  static double _lastSpeed = 1;
  static ParticleQualityLevel _lastQuality = ParticleQualityLevel.high;
  ParticleAim _aim = _lastAim;
  PreviewBackdrop _backdrop = _lastBackdrop;
  bool _showShape = _lastShowShape, _floor = _lastFloor;

  late bool _fresh = widget.fresh;

  /// Whether the presets to start from are offered at the top: a new file
  /// not yet changed.
  bool get offersPresets => _fresh && _at == 0;

  /// The emitters' panel's and the cards' panel's widths, kept for the
  /// next effect.
  static double _lastStackWidth = 220, _lastPanelWidth = 380;
  double _stackWidth = _lastStackWidth;
  double _panelWidth = _lastPanelWidth;
  final ValueNotifier<int> _widths = ValueNotifier(0);

  late final MaterialCardFolds _folds = MaterialCardFolds.of(
    widget.workspace.scope,
  );
  StreamSubscription<String>? _changes;

  /// What the file holds that an effect does not — a note added by hand,
  /// another tool's key — kept as it is and written back by [save].
  Map<String, Object?> _extra = const {};

  static const Set<String> _known = {
    'formatVersion',
    'cullDistance',
    'light',
    'emitters',
  };

  static Map<String, Object?> _extraOf(Map<Object?, Object?> json) => {
    for (final MapEntry(:key, :value) in json.entries)
      if (key is String && !_known.contains(key)) key: value,
  };

  /// [file] as saved, with [extra] after its own keys.
  static String encode(ParticleEffectFile file, Map<String, Object?> extra) =>
      extra.isEmpty
      ? file.encode()
      : '${const JsonEncoder.withIndent('  ').convert({...file.toJson(), ...extra})}\n';

  File get _file =>
      File(PackageAssetPaths.of(widget.root).absolute(widget.path));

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
    widget.renderer?.forget(path);
    _requestFrame();
  }

  /// Reads the file and starts the preview.
  Future<void> load() async {
    try {
      final text = await _file.readAsString();
      final file = ParticleEffectFile.parse(text);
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
        _selected = file.emitters.isEmpty ? -1 : 0;
      });
      _previewLoaded();
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  /// Puts [next] in as the effect, one undo step named [label]. Nothing is
  /// edited until the file is read: one that could not be is never written
  /// over with the defaults shown meanwhile.
  void edit(ParticleEffectFile next, {String label = 'Edit'}) {
    if (!_loaded) return;
    _live = null;
    if (next == effect) {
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
      _clampSelection();
    });
    _show();
  }

  /// Shows [change] of what is [drawn] without an undo step: a value being
  /// dragged or picked. [edit] puts it in for good; [endPreview] lets it
  /// go. Without [rebuild] only the preview follows it, not the window.
  void preview(
    ParticleEffectFile Function(ParticleEffectFile f) change, {
    bool rebuild = true,
  }) {
    if (!_loaded) return;
    final live = change(effect);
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

  /// The emitter picked, as it is [drawn]; null for the effect's own
  /// settings.
  ParticleEmitterSpec? get emitter {
    final f = drawn;
    return _selected >= 0 && _selected < f.emitters.length
        ? f.emitters[_selected]
        : null;
  }

  /// Changes the emitter picked as [change] says, one undo step.
  void changeEmitter(
    ParticleEmitterSpec Function(ParticleEmitterSpec e) change, {
    String label = 'Edit',
  }) {
    final i = _selected;
    if (i < 0 || i >= effect.emitters.length) return;
    edit(
      ParticleEffectEdits.replace(effect, i, change(effect.emitters[i])),
      label: label,
    );
  }

  /// Shows [change] of the emitter picked without an undo step.
  void previewEmitter(
    ParticleEmitterSpec Function(ParticleEmitterSpec e) change, {
    bool rebuild = true,
  }) {
    final i = _selected;
    if (i < 0 || i >= effect.emitters.length) return;
    preview(
      (f) => ParticleEffectEdits.replace(f, i, change(f.emitters[i])),
      rebuild: rebuild,
    );
  }

  // What the window's parts build again with (their extensions can't call
  // setState themselves).
  void _update(VoidCallback change) => setState(change);

  /// Picks the emitter at [index] (-1: the effect's own settings).
  void select(int index) {
    if (index == _selected) return;
    setState(() {
      _selected = index;
      _imagePicked = false;
      _modelPicked = false;
      _renaming = null;
    });
    _shapeChanged();
  }

  void _clampSelection() {
    final n = effect.emitters.length;
    if (_selected >= n) _selected = n - 1;
    if (n == 0) _selected = -1;
  }

  /// Steps back through the edits.
  void undo() {
    if (_at == 0) return;
    setState(() {
      _live = null;
      _at--;
      _clampSelection();
    });
    _show();
  }

  /// Steps forward again.
  void redo() {
    if (_at >= _history.length - 1) return;
    setState(() {
      _live = null;
      _at++;
      _clampSelection();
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
    final current = effect;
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

  // ── The emitters ──────────────────────────────────────────────────────

  /// Adds [emitter] after the one picked (or last), and picks it.
  void addEmitter(ParticleEmitterSpec emitter) {
    final at = _selected < 0 ? effect.emitters.length : _selected + 1;
    final next = ParticleEffectEdits.add(effect, emitter, at: at);
    _selected = at;
    edit(next, label: 'Add ${next.emitters[at].name}');
    _shapeChanged();
  }

  /// Takes the emitter at [index] away (and what fired it).
  void removeEmitter(int index) {
    if (index < 0 || index >= effect.emitters.length) return;
    final name = effect.emitters[index].name;
    if (_selected >= index && _selected > 0) _selected--;
    edit(ParticleEffectEdits.remove(effect, index), label: 'Remove $name');
    _shapeChanged();
  }

  /// Puts a copy of the emitter at [index] after it, and picks it.
  void duplicateEmitter(int index) {
    if (index < 0 || index >= effect.emitters.length) return;
    final next = ParticleEffectEdits.duplicate(effect, index);
    _selected = index + 1;
    edit(next, label: 'Duplicate ${effect.emitters[index].name}');
  }

  /// Moves the emitter at [from] to [to]; the one picked stays picked.
  void moveEmitter(int from, int to) {
    final n = effect.emitters.length;
    if (from < 0 || from >= n) return;
    final target = to.clamp(0, n - 1);
    if (target == from) return;
    final picked = _selected;
    if (picked == from) {
      _selected = target;
    } else if (from < picked && target >= picked) {
      _selected = picked - 1;
    } else if (from > picked && target <= picked) {
      _selected = picked + 1;
    }
    edit(
      ParticleEffectEdits.move(effect, from, target),
      label: 'Move ${effect.emitters[from].name}',
    );
  }

  /// Plays the emitter at [index], or not.
  void setEmitterEnabled(int index, bool enabled) => edit(
    ParticleEffectEdits.setEnabled(effect, index, enabled),
    label: '${enabled ? 'Enable' : 'Disable'} ${effect.emitters[index].name}',
  );

  /// Calls the emitter at [index] [name]; what fired it follows.
  void renameEmitter(int index, String name) {
    if (index < 0 || index >= effect.emitters.length) return;
    edit(
      ParticleEffectEdits.rename(effect, index, name),
      label: 'Rename ${effect.emitters[index].name}',
    );
  }

  /// Replaces the effect with [preset]'s, one undo step, and frames it.
  void applyPreset(ParticlePreset preset) {
    _selected = preset.file.emitters.isEmpty ? -1 : 0;
    edit(preset.file, label: preset.label);
    setState(() => _fresh = false);
    setAim(preset.aim);
    fit();
  }

  /// The preview's keys, as its shortcut list says them.
  static String get shortcuts =>
      'Space  play, pause      R  restart      .  a step on\n'
      'F  frame it again      + / −  zoom in, out\n'
      'Wheel  zoom      Drag  turn      Double-click  frame it again\n'
      'G  the shape      L  loop\n'
      'Delete  take the emitter away      '
      '${EditorKeys.withPrimary('D')}  duplicate it\n'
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
        case LogicalKeyboardKey.space:
          togglePlay();
        case LogicalKeyboardKey.keyR:
          restart();
        case LogicalKeyboardKey.period:
          stepOnce();
        case LogicalKeyboardKey.keyF:
          fit();
        case LogicalKeyboardKey.equal:
        case LogicalKeyboardKey.numpadAdd:
          zoomBy(1);
        case LogicalKeyboardKey.minus:
        case LogicalKeyboardKey.numpadSubtract:
          zoomBy(-1);
        case LogicalKeyboardKey.keyG:
          setShowShape(!_showShape);
        case LogicalKeyboardKey.keyL:
          setLoop(!_sim.loop);
        case LogicalKeyboardKey.delete when _selected >= 0:
          removeEmitter(_selected);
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
      case LogicalKeyboardKey.keyD when _selected >= 0:
        duplicateEmitter(_selected);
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
              icon: Icons.auto_awesome,
              title: 'Particle effect',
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
            Expanded(
              child: _loaded
                  ? _panels(_stack(), _cards(), _previewPane())
                  : _unread(),
            ),
          ],
        ),
      ),
    );
  }

  // The emitters, the picked one's cards and the preview side by side,
  // the first two as wide as they are dragged to.
  Widget _panels(Widget stack, Widget cards, Widget preview) =>
      ValueListenableBuilder<int>(
        valueListenable: _widths,
        builder: (context, _, _) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: _stackWidth, child: stack),
            PanelResizeHandle(onDrag: (dx) => setStackWidth(_stackWidth + dx)),
            SizedBox(width: _panelWidth, child: cards),
            PanelResizeHandle(onDrag: (dx) => setPanelWidth(_panelWidth + dx)),
            Expanded(child: preview),
          ],
        ),
      );

  /// Sizes the emitters' panel [width] logical pixels wide.
  void setStackWidth(double width) {
    _stackWidth = _lastStackWidth = width.clamp(170, 360).toDouble();
    _widths.value++;
  }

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
      tooltip: 'Replaces the effect with a preset, as one undo step',
      options: [
        for (final p in ParticlePreset.all)
          EditorDropdownOption(value: p.id, label: p.label, detail: p.detail),
      ],
      onChanged: (id) {
        final preset = ParticlePreset.byId(id);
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
