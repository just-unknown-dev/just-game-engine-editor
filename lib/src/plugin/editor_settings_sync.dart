part of 'just_game_editor_plugin.dart';

/// The settings the plugin follows: the overlay's, the designer's snap,
/// pausing on an error, drawing under a workspace, a play-test's pacing.
extension PluginSettings on JustGameEditorPlugin {
  /// Takes the grid, snapping and gizmo settings the overlay read from the
  /// preferences; a grid size of 0 or less is taken as 32.
  @internal
  void applyOverlaySettings({
    required bool showGrid,
    required bool gridSnappingEnabled,
    required double gridSize,
    GizmoSettings gizmos = GizmoSettings.defaults,
  }) {
    final nextGridSize = gridSize <= 0 ? 32.0 : gridSize;
    this.showGrid.value = showGrid;
    gizmoSettings.value = gizmos;
    _gridSnappingEnabled = gridSnappingEnabled;
    this.gridSize.value = nextGridSize;
    sceneState.setGridSnapping(
      enabled: _gridSnappingEnabled,
      gridSize: nextGridSize,
    );
  }

  void _followSettings() {
    _syncBackdrop();
    _syncDesignerSnap();
    _syncPlayPacing();
  }

  /// From Play to Stop the game is drawn evenly on every few refreshes, as
  /// many as its frames need ([FramePacing.auto]), when the settings ask
  /// (`OverlayUiSettings.evenFramePacing`): the editor's debug frames take
  /// one refresh or two by turns, and turning the view judders. The game's
  /// own pacing is put back after.
  void _syncPlayPacing() {
    if (!engine.isInitialized) return;
    final pace =
        scope.prefs.settings.value.evenFramePacing &&
        playController.state.value != EditorPlayState.stopped;
    if (!pace) return _releasePacing();
    if (_gamePacing != null) return;
    final pacing = engine.rendering.pacing;
    _gamePacing = (vsyncs: pacing.vsyncs, auto: pacing.auto);
    pacing
      ..auto = true
      ..reset();
  }

  /// The game's own pacing, put back after [_syncPlayPacing].
  void _releasePacing() {
    final game = _gamePacing;
    if (game == null) return;
    _gamePacing = null;
    if (!engine.isInitialized) return;
    engine.rendering.pacing
      ..auto = game.auto
      ..vsyncs = game.vsyncs
      ..reset();
  }

  /// The designer's Snap and Smart are the settings': one switch, wherever
  /// it is flipped — the magnet over the viewport, the Settings, or the
  /// designer's own status bar.
  void _syncDesignerSnap() {
    final controller = designer.value?.controller;
    if (controller == null) return;
    final settings = scope.prefs.settings.value;
    controller.snapEnabled.value = settings.gridSnappingEnabled;
    controller.smartSnap.value = settings.smartSnap;
  }

  /// A logged error pauses a running play-test, when the settings ask.
  void _pauseOnError() {
    if (!scope.prefs.settings.value.pauseOnError) return;
    if (playController.state.value != EditorPlayState.playing) return;
    // Not from inside the log call that brought it.
    scheduleMicrotask(() {
      if (playController.state.value != EditorPlayState.playing) return;
      playController.pause();
      logService.log(
        'Paused the play-test: an error was logged.',
        source: 'editor',
        category: 'play',
        level: DebuggerLogLevel.warning,
      );
    });
  }

  void _syncDrawingUnderWorkspace() {
    if (!engine.isInitialized) return;
    final rendering = engine.rendering;
    final hold = scope.activeWorkspace.value != null;
    if (hold && !_drawingHeld) {
      _gameDrawInterval = rendering.drawInterval;
      rendering.drawInterval = JustGameEditorPlugin.drawIntervalUnderWorkspace;
      _drawingHeld = true;
    } else if (!hold && _drawingHeld) {
      rendering.drawInterval = _gameDrawInterval;
      _gameDrawInterval = null;
      _drawingHeld = false;
    }
  }
}
