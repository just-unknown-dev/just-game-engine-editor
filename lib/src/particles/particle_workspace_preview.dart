part of 'particle_workspace.dart';

/// The particle window's preview: the effect playing in 3-D over the
/// ground's grid, the picked emitter's shape drawn over it, play, pause,
/// restart, scrub, speed and loop, a quality to show it at, and its
/// numbers.
///
/// A frame steps the simulation and fills the scene in place; it is drawn
/// with the module's renderer only while the preview plays or something
/// changed, and skipped while the GPU is still busy with the last.
extension ParticleWorkspacePreview on ParticleEffectWorkspaceState {
  void _initPreview() {
    _sim
      ..loop = ParticleEffectWorkspaceState._lastLoop
      ..speed = ParticleEffectWorkspaceState._lastSpeed
      ..setQuality(ParticleEffectWorkspaceState._lastQuality);
    _scene.environment
      ..sky = false
      ..skybox = false
      ..fogDensity = 0
      // Dim: what an effect's light falls on shows it.
      ..ambientSky = (0.10, 0.10, 0.11)
      ..ambientGround = (0.04, 0.04, 0.04);
    _scene.sun
      ..direction.setValues(0.4, 1, 0.3)
      ..intensity = 0.6;
    _applyBackdrop();
  }

  /// The simulation the preview runs: for tests.
  ParticlePreview get previewSimulation => _sim;

  /// Draw calls the last frame took (the particles' alone without a GPU).
  int get drawCalls => _drawCalls;

  /// Whether the preview's ticker runs.
  bool get previewTicking => _ticker.isActive;

  /// Whether the GPU has presented a picture of the preview.
  bool get previewHasPicture => _hasPicture;

  /// How far the effect reaches from its origin, as the preview frames it.
  double get extent => _extent;

  void _previewLoaded() {
    _extent = extentOf(effect);
    _sim.setAim(_aim, groundY: _groundFor(_aim));
    _sim.show(effect);
    _shapeChanged();
    _frameView();
    _connectRenderer();
  }

  Future<void> _connectRenderer() async {
    final holder = widget.renderer;
    if (holder == null) {
      if (mounted) _update(() => _noGpu = true);
      return;
    }
    final Renderer3D? renderer;
    try {
      renderer = await holder.renderer();
    } on Object catch (error) {
      if (mounted) {
        _update(() {
          _noGpu = true;
          _drawError = error;
        });
      }
      return;
    }
    if (!mounted) return;
    if (renderer == null) {
      _update(() => _noGpu = true);
      return;
    }
    _renderer = renderer;
    _sim
      ..textureOf = holder.textures?.textureOf
      ..meshOf = holder.meshes?.partsOf;
    _floorInstance = holder.floor();
    _placeFloor();
    // Again, with the images it draws with.
    _pendingShow = drawn;
    _needsDraw = true;
    _update(() {});
    _requestFrame();
  }

  // ── Running ───────────────────────────────────────────────────────────

  // Something to show: the ticker runs until nothing is left to do.
  void _requestFrame() {
    if (!mounted || _ticker.isActive) return;
    // A ticker's time starts again from 0 each start.
    _lastTick = -1;
    _numbersAt = 0;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    // In microseconds: a frame makes no Duration of its own.
    final now = elapsed.inMicroseconds;
    final dt = _lastTick < 0 ? 0.0 : (now - _lastTick) / 1e6;
    _lastTick = now;
    var changed = false;
    // Edits and seeks made since the last frame: one each, the last.
    if (_pendingShow case final file?) {
      _pendingShow = null;
      _sim.show(file);
      changed = true;
    }
    if (_pendingSeek case final at?) {
      _pendingSeek = null;
      _sim.seek(at);
      changed = true;
    }
    if (_sim.advance(math.min(dt, 0.1))) changed = true;
    if (changed) {
      _needsDraw = true;
      _clock.value++;
    }
    if (_needsDraw) _draw();
    final idle =
        !_sim.playing &&
        !_needsDraw &&
        _pendingShow == null &&
        _pendingSeek == null;
    if (idle || now - _numbersAt >= 125000) {
      _numbersAt = now;
      _numbers.value++;
    }
    if (idle) _ticker.stop();
  }

  // The scene filled for the camera, and drawn when the GPU is free.
  void _draw() {
    _scene.lights.clear();
    _sim.write(_scene, _view);
    final renderer = _renderer;
    if (renderer == null || _size.isEmpty) {
      _drawCalls = ParticlePreview.drawsIn(_scene);
      _needsDraw = false;
      return;
    }
    // The GPU is behind: this frame waits, the game's view doesn't.
    if (renderer.isBusy) return;
    final surface = _surface ??= renderer.device.createSurface(
      _view.width,
      _view.height,
    );
    try {
      renderer
          .render(_scene, _view, surface)
          .then(_onPresented, onError: _onFailed);
      _drawCalls = renderer.stats.drawCalls;
    } on Object catch (error) {
      _failed(error);
    }
    _needsDraw = false;
  }

  void _presented(bool shown) {
    if (!mounted) return;
    _hasPicture = true;
    _frames.value++;
    if (_drawError != null) _update(() => _drawError = null);
  }

  void _failed(Object error) {
    if (!mounted) return;
    if ('$error' != '$_drawError') _update(() => _drawError = error);
  }

  /// Shows what is [drawn] at the next frame: a value changed, an undo.
  void _show() {
    _pendingShow = drawn;
    _shapeChanged();
    _requestFrame();
  }

  void _disposePreview() {
    _ticker.dispose();
    _resized?.cancel();
    _frames.dispose();
    _clock.dispose();
    _numbers.dispose();
    _framing.dispose();
    _sim.dispose();
  }

  // ── Playing ───────────────────────────────────────────────────────────

  /// Plays, or pauses.
  void togglePlay() {
    if (_sim.playing) {
      _sim.pause();
    } else {
      _sim.play();
    }
    _numbers.value++;
    _requestFrame();
  }

  /// Plays from the beginning.
  void restart() {
    _sim
      ..restart()
      ..play();
    _needsDraw = true;
    _clock.value++;
    _numbers.value++;
    _requestFrame();
  }

  /// Pauses, and shows a step on.
  void stepOnce() {
    _sim
      ..pause()
      ..stepOnce();
    _needsDraw = true;
    _clock.value++;
    _numbers.value++;
    _requestFrame();
  }

  /// Shows the effect [seconds] in.
  void seek(double seconds) {
    _pendingSeek = seconds;
    _requestFrame();
  }

  /// Plays at [speed] (1 as made).
  void setSpeed(double speed) {
    _sim.speed = ParticleEffectWorkspaceState._lastSpeed = speed;
    _numbers.value++;
  }

  /// Plays it again when it ends, or not.
  void setLoop(bool loop) {
    _sim.loop = ParticleEffectWorkspaceState._lastLoop = loop;
    if (loop && !_sim.playing && _sim.ended) _sim.play();
    _numbers.value++;
    _requestFrame();
  }

  /// Shows what [level] shows.
  void setQuality(ParticleQualityLevel level) {
    ParticleEffectWorkspaceState._lastQuality = level;
    _sim.setQuality(level);
    _needsDraw = true;
    _update(() {});
    _requestFrame();
  }

  /// Points the effect as [aim] says, and frames it again.
  void setAim(ParticleAim aim) {
    _aim = ParticleEffectWorkspaceState._lastAim = aim;
    _sim.setAim(aim, groundY: _groundFor(aim));
    _placeFloor();
    _shapeChanged();
    _frameView();
    _update(() {});
  }

  /// Draws the preview in front of [backdrop].
  void setBackdrop(PreviewBackdrop backdrop) {
    _backdrop = ParticleEffectWorkspaceState._lastBackdrop = backdrop;
    _applyBackdrop();
    _needsDraw = true;
    _update(() {});
    _requestFrame();
  }

  void _applyBackdrop() {
    final env = _scene.environment;
    env.clearColor = PreviewLook.clearLinear(
      _backdrop.color ?? PreviewLook.backdrop,
      exposure: env.exposure,
    );
  }

  /// Shows the picked emitter's shape over the preview, or not.
  void setShowShape(bool show) {
    _update(
      () => _showShape = ParticleEffectWorkspaceState._lastShowShape = show,
    );
  }

  /// Puts a floor under the effect (lit by its light), or takes it away.
  void setFloor(bool floor) {
    _floor = ParticleEffectWorkspaceState._lastFloor = floor;
    _placeFloor();
    _needsDraw = true;
    _update(() {});
    _requestFrame();
  }

  void _placeFloor() {
    final instance = _floorInstance;
    _scene.instances.clear();
    if (instance == null || !_floor) return;
    final across = math.max(2.0, _extent * 8);
    final m = Matrix4.diagonal3Values(across, 1, across)
      ..setTranslationRaw(0, _sim.groundY, 0);
    instance.setWorld(m);
    _scene.instances.add(instance);
  }

  // ── Framing ───────────────────────────────────────────────────────────

  /// How far [file] reaches from its origin, metres, guessed from its
  /// emitters' shapes, speeds, lives and sizes: what the preview frames.
  static double extentOf(ParticleEffectFile file) {
    var reach = 0.0;
    for (final e in file.emitters) {
      if (!e.enabled) continue;
      final s = e.shape;
      final shape = switch (s.kind) {
        ParticleShapeKind.point => 0.0,
        ParticleShapeKind.box =>
          math.max(s.size.$1, math.max(s.size.$2, s.size.$3)) / 2,
        ParticleShapeKind.edge => s.length / 2,
        _ => s.radius,
      };
      final (ox, oy, oz) = s.offset;
      final offset = math.sqrt(ox * ox + oy * oy + oz * oz);
      // Drag holds it back (about 1/drag metres a m/s at the most), and
      // gravity brings it down (a throw's range, v²/g, at the most).
      final life = e.lifetime.max;
      final speed = e.speed.max.abs();
      var travel = e.drag > 0
          ? speed * math.min(life, 1 / e.drag)
          : speed * life;
      final g = e.gravity.min * 9.81;
      if (g > 0.5) travel = math.min(travel, speed * speed / g);
      var grow = 1.0;
      for (final (_, v) in e.sizeOverLife.keys) {
        grow = math.max(grow, v);
      }
      final size = e.size.max * grow * math.max(1, e.aspect.max);
      reach = math.max(reach, offset + shape + travel * 0.6 + size / 2);
    }
    return reach.clamp(0.12, 30).toDouble();
  }

  double _groundFor(ParticleAim aim) =>
      aim == ParticleAim.up ? 0 : math.max(0.2, _extent * 0.7);

  /// Frames the effect again as it is now: turned and zoomed as it
  /// started, as far out as it reaches.
  void fit() {
    _extent = extentOf(effect);
    _sim.setAim(_aim, groundY: _groundFor(_aim));
    _yaw = ParticleEffectWorkspaceState._startYaw;
    _pitch = ParticleEffectWorkspaceState._startPitch;
    _zoom = 1;
    _placeFloor();
    _shapeChanged();
    _frameView();
  }

  /// A step closer (+1) or further (-1).
  void zoomBy(int steps) => _zoomTo(_zoom * math.pow(1.25, steps));

  void _zoomTo(num zoom) {
    final next = zoom.clamp(0.2, 8.0).toDouble();
    if (next == _zoom) return;
    _zoom = next;
    _frameView();
  }

  /// How close the preview is, as a share of the framed view.
  double get zoom => _zoom;

  bool get _atStart =>
      _yaw == ParticleEffectWorkspaceState._startYaw &&
      _pitch == ParticleEffectWorkspaceState._startPitch &&
      _zoom == 1;

  // The camera round the effect's middle, as turned and zoomed; the
  // overlays follow, and a frame is drawn.
  void _frameView() {
    if (_size.isEmpty) return;
    final w = math.max(16, (_size.width * _pixelRatio).round());
    final h = math.max(16, (_size.height * _pixelRatio).round());
    const fov = math.pi / 4;
    final fitDistance = _extent / math.sin(fov / 2) * 1.05;
    final distance = fitDistance / _zoom;
    if (_aim == ParticleAim.up) {
      _centre.setValues(0, -_extent * 0.45, 0);
    } else {
      _centre.setValues(0, 0, _extent * 0.3);
    }
    final eye =
        Vector3(
            -math.cos(_pitch) * math.sin(_yaw),
            math.sin(_pitch),
            -math.cos(_pitch) * math.cos(_yaw),
          )
          ..scale(distance)
          ..add(_centre);
    _view
      ..width = w
      ..height = h
      ..lookAt(eye, _centre);
    _view.projection.setPerspectiveYDown(
      fov,
      w / h,
      math.max(0.005, distance * 0.01),
      distance + _extent * 10,
    );
    _projectionView = _view.projection.multiplied(_view.view);
    _needsDraw = true;
    _framing.value++;
    _requestFrame();
  }

  void _shapeChanged() {
    final e = emitter;
    final turn = _aim == ParticleAim.up
        ? Particles3D.turnTowards(Vector3(0, -1, 0))
        : null;
    final reach = math.max(0.1, _extent * 0.5);
    _shapeLines = e == null
        ? Float64List(0)
        : ParticleShapeLines.of(e.shape, turn: turn, reach: reach);
    _forwardLines = ParticleShapeLines.forward(turn: turn, reach: reach);
    _framing.value++;
  }

  // ── The pane ──────────────────────────────────────────────────────────

  Widget _previewPane() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _toolbar(),
      Expanded(
        child: Stack(
          children: [
            Positioned.fill(
              key: const ValueKey('preview:area'),
              child: _viewport(),
            ),
            Positioned(left: 10, top: 8, child: _numbersChip()),
            Positioned(left: 10, right: 10, bottom: 8, child: _chips()),
          ],
        ),
      ),
      ValueListenableBuilder<int>(
        valueListenable: _numbers,
        builder: (context, _, _) => _transport(),
      ),
    ],
  );

  Widget _toolbar() {
    // Each at its own size: in a wrap a segmented control takes the line.
    Widget own(Widget child) =>
        Row(mainAxisSize: MainAxisSize.min, children: [child]);
    final left = <Widget>[
      own(
        EditorSegmented<ParticleAim>(
          key: const ValueKey('preview:aim'),
          value: _aim,
          options: [for (final a in ParticleAim.values) (a, a.label)],
          tooltips: const {
            ParticleAim.forward:
                "Its forward across the view: a muzzle's flash, a spray",
            ParticleAim.up:
                'Its forward straight up from the ground: a fire, a hit on '
                'a floor',
          },
          onChanged: setAim,
        ),
      ),
      const ToolSeparator(),
      own(
        EditorSegmented<ParticleQualityLevel>(
          key: const ValueKey('preview:quality'),
          value: _sim.quality,
          options: const [
            (ParticleQualityLevel.low, 'Low'),
            (ParticleQualityLevel.medium, 'Medium'),
            (ParticleQualityLevel.high, 'High'),
          ],
          tooltips: const {
            ParticleQualityLevel.low:
                'Low-end phones and the web: about a third of the particles, '
                'the emitters shown from Low',
            ParticleQualityLevel.medium:
                'Most phones: about two thirds of the particles',
            ParticleQualityLevel.high: 'Desktops and consoles: everything',
          },
          onChanged: setQuality,
        ),
      ),
    ];
    final right = <Widget>[
      own(
        EditorSegmented<PreviewBackdrop>(
          value: _backdrop,
          options: const [
            (PreviewBackdrop.dark, 'Dark'),
            (PreviewBackdrop.bright, 'Bright'),
          ],
          tooltips: const {
            PreviewBackdrop.dark: 'A dark background: light added shows',
            PreviewBackdrop.bright: 'A light background: smoke and dust show',
          },
          onChanged: setBackdrop,
        ),
      ),
      const SizedBox(width: 4),
      EditorChip(
        label: 'Floor',
        icon: Icons.crop_square,
        tooltip: _noGpu
            ? 'A floor the light falls on (needs the GPU)'
            : 'A floor under it: what its light falls on',
        selected: _floor,
        onTap: () => setFloor(!_floor),
      ),
      const SizedBox(width: 4),
      EditorChip(
        label: 'Shape',
        icon: Icons.category_outlined,
        tooltip: "The picked emitter's shape, and the effect's forward (G)",
        selected: _showShape,
        onTap: () => setShowShape(!_showShape),
      ),
      const ToolSeparator(),
      ValueListenableBuilder<int>(
        valueListenable: _framing,
        builder: (context, _, _) => ZoomControls(
          label: Text('${(_zoom * 100).round()}%', style: _label),
          onZoomOut: () => zoomBy(-1),
          onZoomIn: () => zoomBy(1),
          steps: [
            ZoomStep(
              'Fit',
              'Frame it again as it reaches now (F; double-click)',
              selected: _atStart,
              onTap: fit,
            ),
          ],
        ),
      ),
      const ToolSeparator(),
      ShortcutsHint(ParticleEffectWorkspaceState.shortcuts),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 6,
        children: [
          Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: left,
          ),
          Wrap(
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: right,
          ),
        ],
      ),
    );
  }

  Widget _viewport() => LayoutBuilder(
    builder: (context, constraints) {
      final size = Size(constraints.maxWidth, constraints.maxHeight);
      final ratio = math.min(MediaQuery.devicePixelRatioOf(context), 2.0);
      if ((size != _size || ratio != _pixelRatio) &&
          size.width > 0 &&
          size.height > 0) {
        final first = _size.isEmpty;
        _size = size;
        _pixelRatio = ratio;
        _resized?.cancel();
        // Drawn at the new size once it stops changing (a panel being
        // dragged); the first at once.
        if (first) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _frameView();
          });
        } else {
          _resized = Timer(const Duration(milliseconds: 120), () {
            if (mounted) _frameView();
          });
        }
      }
      return Listener(
        onPointerSignal: (event) {
          if (event is! PointerScrollEvent) return;
          _zoomTo(_zoom * math.pow(0.999, event.scrollDelta.dy));
        },
        child: GestureDetector(
          onPanUpdate: (d) {
            _yaw += d.delta.dx * 0.01;
            _pitch = (_pitch - d.delta.dy * 0.01).clamp(-1.5, 1.5);
            _frameView();
          },
          onDoubleTap: fit,
          // The grid's lines reach past the view: kept inside it.
          child: ClipRect(
            child: ColoredBox(
              color: _backdrop.color ?? PreviewLook.backdrop,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(
                    child: CustomPaint(
                      painter: _PreviewPicture(this, repaint: _frames),
                    ),
                  ),
                  IgnorePointer(
                    child: RepaintBoundary(
                      child: ValueListenableBuilder<int>(
                        valueListenable: _framing,
                        builder: (context, _, _) => CustomPaint(
                          painter: _PreviewGround(
                            projectionView: _projectionView,
                            groundY: _sim.groundY,
                            step: PreviewGrid3D.stepFor(_extent * 2.5),
                            background: _backdrop.color ?? PreviewLook.backdrop,
                          ),
                          foregroundPainter: _showShape
                              ? ParticleShapePainter(
                                  projectionView: _projectionView,
                                  shape: _shapeLines,
                                  forward: _forwardLines,
                                  color: EditorTheme.accent.withValues(
                                    alpha: 0.85,
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                  if (_noGpu)
                    Center(
                      child: Text(
                        'No GPU for a picture: the simulation still runs.',
                        style: _label,
                      ),
                    )
                  else if (_renderer == null)
                    const PreviewLoader(label: 'Starting the preview…'),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _numbersChip() => ValueListenableBuilder<int>(
    valueListenable: _numbers,
    builder: (context, _, _) {
      final n = _sim.liveParticles;
      return Tooltip(
        message:
            'Particles alive now · milliseconds a frame spends moving them · '
            'draw calls a frame takes',
        child: PreviewChip(
          '$n particle${n == 1 ? '' : 's'} · '
          '${_sim.simulationMs.toStringAsFixed(2)} ms · '
          '$_drawCalls draw call${_drawCalls == 1 ? '' : 's'}',
          icon: Icons.speed,
        ),
      );
    },
  );

  Widget _chips() {
    final hidden = [
      for (final e in drawn.emitters)
        if (e.enabled && e.minQuality.index > _sim.quality.index) e.name,
    ];
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        if (_drawError case final error?)
          PreviewChip('$error', icon: Icons.warning_amber_rounded, warn: true),
        if (hidden.isNotEmpty)
          PreviewChip(
            'Not shown at ${_sim.quality.name}: ${hidden.join(', ')}',
            icon: Icons.visibility_off_outlined,
          ),
        const PreviewChip(
          'Drag to turn · scroll to zoom · double-click to frame it again',
          icon: Icons.threed_rotation,
        ),
      ],
    );
  }

  static const List<double> _speeds = [0.05, 0.1, 0.25, 0.5, 1, 2];

  Widget _transport() {
    final playing = _sim.playing;
    final length = _sim.length;
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: EditorTheme.border)),
      ),
      child: Row(
        children: [
          EditorIconButton(
            key: const ValueKey('preview:play'),
            icon: playing ? Icons.pause : Icons.play_arrow,
            tooltip: playing ? 'Pause (Space)' : 'Play (Space)',
            onTap: togglePlay,
          ),
          EditorIconButton(
            key: const ValueKey('preview:restart'),
            icon: Icons.replay,
            tooltip: 'From the beginning (R)',
            onTap: restart,
          ),
          EditorIconButton(
            icon: Icons.skip_next_outlined,
            tooltip: 'A step on (.)',
            onTap: stepOnce,
          ),
          const SizedBox(width: 6),
          Expanded(child: _scrubBar()),
          const SizedBox(width: 8),
          SizedBox(
            width: 92,
            child: Text(
              '${_sim.time.clamp(0, length).toStringAsFixed(2)} / '
              '${length.toStringAsFixed(2)} s',
              textAlign: TextAlign.right,
              style: _label.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 70,
            child: EditorDropdown<double>(
              key: const ValueKey('preview:speed'),
              value: _speeds.contains(_sim.speed) ? _sim.speed : 1,
              tooltip: 'How fast it plays',
              options: [
                for (final s in _speeds)
                  EditorDropdownOption(value: s, label: '${_trim(s)}×'),
              ],
              onChanged: setSpeed,
            ),
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: _sim.endless
                ? 'Starts over at the end of the bar (L)'
                : 'Plays it again when it is over (L)',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                EditorToggle(
                  key: const ValueKey('preview:loop'),
                  value: _sim.loop,
                  label: 'Loop',
                  onChanged: setLoop,
                ),
                const SizedBox(width: 4),
                Text('Loop', style: _label),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _scrubBar() => LayoutBuilder(
    builder: (context, c) {
      double at(double x) => (x / c.maxWidth).clamp(0.0, 1.0) * _sim.length;
      return GestureDetector(
        key: const ValueKey('preview:scrub'),
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => seek(at(d.localPosition.dx)),
        onHorizontalDragStart: (d) {
          _scrubbing = true;
          _playingBeforeScrub = _sim.playing;
          _sim.pause();
          seek(at(d.localPosition.dx));
        },
        onHorizontalDragUpdate: (d) => seek(at(d.localPosition.dx)),
        onHorizontalDragEnd: (_) {
          _scrubbing = false;
          if (_playingBeforeScrub) _sim.play();
          _numbers.value++;
          _requestFrame();
        },
        child: SizedBox(
          height: 24,
          child: CustomPaint(
            painter: _ScrubPainter(
              _sim,
              repaint: _clock,
              track: EditorTheme.textPrimary.withValues(alpha: 0.12),
              fill: EditorTheme.accent.withValues(alpha: 0.45),
              head: _scrubbing ? Colors.white : EditorTheme.accent,
              ticks: EditorTheme.textPrimary.withValues(alpha: 0.25),
            ),
          ),
        ),
      );
    },
  );
}

/// The preview's picture: the surface's last presented frame, scaled to
/// the view. Painted again when a frame is presented, nothing built.
final class _PreviewPicture extends CustomPainter {
  _PreviewPicture(this.state, {required super.repaint});

  final ParticleEffectWorkspaceState state;
  final Paint _paint = Paint()..filterQuality = FilterQuality.medium;

  @override
  void paint(Canvas canvas, Size size) {
    final image = state._surface?.image;
    if (image == null) return;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      _paint,
    );
    image.dispose();
  }

  @override
  bool shouldRepaint(_PreviewPicture old) => !identical(old.state, state);
}

/// The ground's grid under the effect, through the preview's view.
final class _PreviewGround extends CustomPainter {
  _PreviewGround({
    required this.projectionView,
    required this.groundY,
    required this.step,
    required this.background,
  });

  final Matrix4? projectionView;
  final double groundY, step;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    final m = projectionView;
    if (m == null) return;
    PreviewGrid3D.paint(
      canvas,
      size,
      m,
      groundY: groundY,
      step: step,
      background: background,
    );
  }

  @override
  bool shouldRepaint(_PreviewGround old) =>
      !identical(old.projectionView, projectionView) ||
      old.groundY != groundY ||
      old.step != step ||
      old.background != background;
}

/// The scrub bar: the effect's length, a tick a tenth of a second (or a
/// second), what has played and the playhead. Painted each step.
final class _ScrubPainter extends CustomPainter {
  _ScrubPainter(
    this.sim, {
    required super.repaint,
    required this.track,
    required this.fill,
    required this.head,
    required this.ticks,
  });

  final ParticlePreview sim;
  final Color track, fill, head, ticks;
  final Paint _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final length = sim.length;
    final mid = size.height / 2;
    final bar = Rect.fromLTWH(0, mid - 2, size.width, 4);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bar, const Radius.circular(2)),
      _paint..color = track,
    );
    // Ticks a tenth of a second apart, or a second for a long effect.
    final every = length > 3 ? 1.0 : 0.1;
    final n = (length / every).floor();
    if (n > 0 && n < 200) {
      _paint
        ..color = ticks
        ..strokeWidth = 1;
      for (var i = 1; i <= n; i++) {
        final x = i * every / length * size.width;
        canvas.drawLine(Offset(x, mid + 4), Offset(x, mid + 7), _paint);
      }
    }
    final t = (sim.time / length).clamp(0.0, 1.0);
    final x = t * size.width;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, mid - 2, x, 4),
        const Radius.circular(2),
      ),
      _paint..color = fill,
    );
    canvas.drawCircle(Offset(x, mid), 5, _paint..color = head);
  }

  @override
  bool shouldRepaint(_ScrubPainter old) =>
      !identical(old.sim, sim) ||
      old.track != track ||
      old.fill != fill ||
      old.head != head;
}
