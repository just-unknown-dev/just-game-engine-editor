part of 'decal_workspace.dart';

/// The decal window's preview: the decal laid on the stage's test
/// surfaces, laid with a click or sprayed, under a choice of light, with
/// its numbers.
///
/// A frame lays what was asked for and draws — with the window's renderer,
/// only when something changed (an edit, a decal laid, a fade's step, the
/// box sliding, the view moved), skipped while the GPU is still busy with
/// the last.
extension DecalWorkspacePreview on DecalWorkspaceState {
  void _initPreview() {
    _preview
      ..moving = DecalWorkspaceState._lastMoving
      ..setQuality(DecalWorkspaceState._lastQuality);
    _lighting.apply(_scene);
    _scene.environment.clearColor = PreviewLook.clearLinear(
      PreviewLook.backdrop,
      exposure: _scene.environment.exposure,
    );
  }

  /// What the preview lays: for tests.
  DecalPreview get previewDecals => _preview;

  /// Draw calls the last frame took (the decals' meshes and the stage's
  /// without a GPU).
  int get drawCalls => _drawCalls;

  /// Whether the preview's ticker runs.
  bool get previewTicking => _ticker.isActive;

  /// Whether the GPU has presented a picture of the preview.
  bool get previewHasPicture => _hasPicture;

  /// Whether a press lays many while held (else one a click).
  bool get spraying => _spray;

  /// How the stage is lit.
  DecalLighting get lighting => _lighting;

  Future<void> _previewLoaded() async {
    _frameView();
    await _connectRenderer();
    if (!mounted) return;
    _preview.show(decal);
    // Something to look at: the decal on each surface.
    layOnEach();
    _needsDraw = true;
    _requestFrame();
  }

  Future<void> _connectRenderer() async {
    final holder = widget.renderer;
    Renderer3D? renderer;
    try {
      renderer = await holder?.renderer();
    } on Object catch (error) {
      _drawError = error;
    }
    if (!mounted) return;
    if (renderer == null) {
      // No picture, but the decals are still laid: their numbers count.
      final counting = await DecalPreviewRenderer.counting();
      if (!mounted) return;
      _preview.attach(counting);
      _update(() => _noGpu = true);
      return;
    }
    _renderer = renderer;
    _preview.attach(
      renderer,
      textures: renderer.decalTextures,
      readShapeTexture: _readProjectFile,
    );
    _update(() {});
  }

  // ── Running ───────────────────────────────────────────────────────────

  // Something to show: the ticker runs until nothing is left to do.
  void _requestFrame() {
    if (!mounted || _ticker.isActive) return;
    _lastTick = -1;
    _numbersAt = 0;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final now = elapsed.inMicroseconds;
    final dt = _lastTick < 0 ? 0.0 : (now - _lastTick) / 1e6;
    _lastTick = now;
    // Edits made since the last frame: the last, once.
    if (_pendingShow case final file?) {
      _pendingShow = null;
      _preview.show(file);
      _needsDraw = true;
    }
    if (_spraying) _sprayOn(math.min(dt, 0.1));
    if (_preview.step(math.min(dt, 0.1))) _needsDraw = true;
    if (_needsDraw || _preview.changing) _draw();
    final idle =
        !_preview.moving &&
        !_spraying &&
        !_needsDraw &&
        _pendingShow == null &&
        !_preview.changing;
    if (idle || now - _numbersAt >= 125000) {
      _numbersAt = now;
      _numbers.value++;
    }
    if (idle) _ticker.stop();
  }

  // The stage and its decals filled, and drawn when the GPU is free.
  void _draw() {
    final renderer = _renderer;
    if (renderer != null && renderer.isBusy) return;
    _preview.write(_scene);
    final rebuilt = _preview.rebuilds != _drawnRebuilds;
    _drawnRebuilds = _preview.rebuilds;
    if (renderer == null || _size.isEmpty) {
      _drawCalls = _scene.instances.length + _scene.decals.length;
      _needsDraw = false;
      return;
    }
    // A fade that moved no step changes nothing to draw.
    if (!_needsDraw && !rebuilt) return;
    final surface = _surface ??= renderer.device.createSurface(
      _view.width,
      _view.height,
    );
    if (surface.width != _view.width || surface.height != _view.height) {
      surface.resize(_view.width, _view.height);
    }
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
    _ghostChanged();
    _requestFrame();
  }

  void _disposePreview() {
    _ticker.dispose();
    _resized?.cancel();
    _frames.dispose();
    _numbers.dispose();
    _framing.dispose();
    _preview.dispose();
  }

  // ── Laying ────────────────────────────────────────────────────────────

  /// Lays the decal on each surface of the stage — a few round each point
  /// for a small one — as clicks there would.
  void layOnEach() {
    if (!_preview.attached) return;
    final f = drawn;
    final size = f.size.$2;
    final spread = size < 0.25 ? size * 1.8 : 0.0;
    final mover = _preview.instances.last.world.storage;
    final points = <(DecalStagePart, Vector3, Vector3)>[
      (DecalStagePart.wall, Vector3(-0.7, -1.35, 2), Vector3(0, 0, -1)),
      (DecalStagePart.wall, Vector3(0.95, -0.75, 2), Vector3(0, 0, -1)),
      (DecalStagePart.floor, Vector3(1.0, 0, 0.1), Vector3(0, -1, 0)),
      (DecalStagePart.corner, Vector3(-1.55, -0.7, 0.264), Vector3(0, 0, -1)),
      (DecalStagePart.cylinder, Vector3(1.6, -1.05, 0.83), Vector3(0, 0, -1)),
      (
        DecalStagePart.sphere,
        Vector3(0.45, -0.63, 0.836),
        Vector3(0, -0.5, -0.866),
      ),
      (
        DecalStagePart.mover,
        Vector3(mover[12], mover[13], mover[14] - 0.3),
        Vector3(0, 0, -1),
      ),
    ];
    for (final (part, at, n) in points) {
      _preview.layOn(part, at, n);
      if (spread <= 0) continue;
      // A few round it, cast onto the surface as clicks there would be: a
      // curved or turned one is met where it is.
      final box = DecalBox.facing(at, n, 1, 1, 1, 0);
      final r = Vector3(box.right.$1, box.right.$2, box.right.$3);
      final u = Vector3(box.up.$1, box.up.$2, box.up.$3);
      for (final (a, b) in const [(1.0, 0.3), (-0.8, 0.6), (0.2, -1.0)]) {
        final p = at + r * (a * spread) + u * (b * spread);
        _preview.layToward(p + n * 0.5, -n);
      }
    }
    _needsDraw = true;
    _numbers.value++;
    _requestFrame();
  }

  /// Takes every decal away.
  void clearDecals() {
    _preview.clear();
    _needsDraw = true;
    _numbers.value++;
    _requestFrame();
  }

  /// Lays one where [at] (a point on the preview) meets the stage; whether
  /// it met it.
  bool layAt(Offset at) {
    final ray = rayAt(at);
    if (ray == null || !_preview.layAlong(ray)) return false;
    _needsDraw = true;
    _numbers.value++;
    _requestFrame();
    return true;
  }

  /// The ray from the eye through [at], a point on the preview; null before
  /// the view is framed.
  Ray3D? rayAt(Offset at) {
    final inverse = _unproject;
    if (inverse == null || _size.isEmpty) return null;
    final x = at.dx / _size.width * 2 - 1;
    final y = at.dy / _size.height * 2 - 1;
    final s = inverse.storage;
    final px = s[0] * x + s[4] * y + s[8] * 0.5 + s[12];
    final py = s[1] * x + s[5] * y + s[9] * 0.5 + s[13];
    final pz = s[2] * x + s[6] * y + s[10] * 0.5 + s[14];
    final pw = s[3] * x + s[7] * y + s[11] * 0.5 + s[15];
    if (pw.abs() < 1e-12) return null;
    final direction = Vector3(px / pw, py / pw, pz / pw) - _eye;
    if (direction.length < 1e-9) return null;
    return Ray3D.originDirection(_eye, direction..normalize());
  }

  // A spray: about thirty a second, round where the pointer is.
  static const double _sprayRate = 30;

  void _sprayOn(double dt) {
    _sprayCarry += dt;
    final radius = math.min(_size.width, _size.height) * 0.06;
    while (_sprayCarry >= 1 / _sprayRate) {
      _sprayCarry -= 1 / _sprayRate;
      final a = _sprayRandom.nextDouble() * math.pi * 2;
      final r = math.sqrt(_sprayRandom.nextDouble()) * radius;
      final ray = rayAt(_sprayAt + Offset(math.cos(a) * r, math.sin(a) * r));
      if (ray != null) _preview.layAlong(ray);
    }
    _needsDraw = true;
  }

  /// Lays many while a press is held (or one a click).
  void setSpray(bool spray) =>
      _update(() => _spray = DecalWorkspaceState._lastSpray = spray);

  /// Slides the box to and fro, or stops it where it is.
  void setMoving(bool moving) {
    _preview.moving = DecalWorkspaceState._lastMoving = moving;
    _update(() {});
    _requestFrame();
  }

  /// Keeps as many as [quality] does.
  void setQuality(DecalPreviewQuality quality) {
    DecalWorkspaceState._lastQuality = quality;
    _preview.setQuality(quality);
    _needsDraw = true;
    _update(() {});
    _requestFrame();
  }

  /// Lights the stage as [lighting] does.
  void setLighting(DecalLighting lighting) {
    _lighting = DecalWorkspaceState._lastLighting = lighting;
    lighting.apply(_scene);
    _needsDraw = true;
    _update(() {});
    _requestFrame();
  }

  /// Draws the box a click lays where the pointer is, or not.
  void setShowBox(bool show) {
    _update(() => _showBox = DecalWorkspaceState._lastShowBox = show);
    _ghostChanged();
  }

  // ── Framing ───────────────────────────────────────────────────────────

  static final Vector3 _centre = Vector3(0, -0.75, 0.75);

  /// Frames the stage again as it started.
  void fit() {
    _yaw = DecalWorkspaceState._startYaw;
    _pitch = DecalWorkspaceState._startPitch;
    _zoom = 1;
    _frameView();
  }

  /// A step closer (+1) or further (-1).
  void zoomBy(int steps) => _zoomTo(_zoom * math.pow(1.25, steps));

  void _zoomTo(num zoom) {
    final next = zoom.clamp(0.4, 12.0).toDouble();
    if (next == _zoom) return;
    _zoom = next;
    _frameView();
  }

  /// How close the preview is, as a share of the framed view.
  double get zoom => _zoom;

  bool get _atStart =>
      _yaw == DecalWorkspaceState._startYaw &&
      _pitch == DecalWorkspaceState._startPitch &&
      _zoom == 1;

  // The camera round the stage's middle, as turned and zoomed.
  void _frameView() {
    if (_size.isEmpty) return;
    final w = math.max(16, (_size.width * _pixelRatio).round());
    final h = math.max(16, (_size.height * _pixelRatio).round());
    const fov = math.pi / 4;
    final distance = 4.8 / _zoom;
    final eye =
        Vector3(
            -math.cos(_pitch) * math.sin(_yaw),
            math.sin(_pitch),
            -math.cos(_pitch) * math.cos(_yaw),
          )
          ..scale(distance)
          ..add(_centre);
    _eye.setFrom(eye);
    _view
      ..width = w
      ..height = h
      ..lookAt(eye, _centre);
    _view.projection.setPerspectiveYDown(fov, w / h, 0.03, 60);
    final pv = _projectionView = _view.projection.multiplied(_view.view);
    _unproject = Matrix4.copy(pv)..invert();
    _needsDraw = true;
    _ghostChanged();
    _requestFrame();
  }

  // The box a click would lay where the pointer is: the decal's largest,
  // facing out of the surface there, as deep as it reaches.
  void _ghostChanged() {
    final hover = _hover;
    final ray = hover == null || !_showBox ? null : rayAt(hover);
    final hit = ray == null ? null : _preview.hit(ray);
    if (hit == null) {
      _ghost = Float32List(0);
    } else {
      final f = drawn;
      final width = f.size.$2;
      final turn = f.rotation.$1 == f.rotation.$2
          ? f.rotation.$1 * math.pi / 180
          : 0.0;
      final box = DecalBox.facing(
        hit.point,
        hit.normal,
        width,
        width * f.aspect,
        f.depth,
        turn,
      );
      final n = Vector3(box.out.$1, box.out.$2, box.out.$3);
      _ghost = DecalProjection(
        origin: hit.point + n * (f.depth / 2),
        right: Vector3(box.right.$1, box.right.$2, box.right.$3),
        up: Vector3(box.up.$1, box.up.$2, box.up.$3),
        forward: -n,
        halfWidth: width / 2,
        halfHeight: width * f.aspect / 2,
        reach: f.depth,
      ).lines();
    }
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
    ],
  );

  Widget _toolbar() {
    Widget own(Widget child) =>
        Row(mainAxisSize: MainAxisSize.min, children: [child]);
    final left = <Widget>[
      own(
        EditorSegmented<bool>(
          key: const ValueKey('preview:spray'),
          value: _spray,
          options: const [(false, 'Click'), (true, 'Spray')],
          tooltips: const {
            false: 'A click lays one where it lands',
            true: 'Hold and drag to lay many, as a spray (S)',
          },
          onChanged: setSpray,
        ),
      ),
      Tooltip(
        message:
            'Lays it on each surface: wall, floor, corner, column, ball and '
            'the moving box',
        child: EditorButton(
          key: const ValueKey('preview:each'),
          label: 'On each',
          icon: Icons.scatter_plot_outlined,
          kind: EditorButtonKind.ghost,
          onPressed: layOnEach,
        ),
      ),
      Tooltip(
        message: 'Takes every decal away (C)',
        child: EditorButton(
          key: const ValueKey('preview:clear'),
          label: 'Clear',
          icon: Icons.layers_clear_outlined,
          kind: EditorButtonKind.ghost,
          onPressed: clearDecals,
        ),
      ),
      const ToolSeparator(),
      own(
        EditorSegmented<DecalPreviewQuality>(
          key: const ValueKey('preview:quality'),
          value: _preview.quality,
          options: [for (final q in DecalPreviewQuality.values) (q, q.label)],
          tooltips: {
            for (final q in DecalPreviewQuality.values)
              q:
                  'Keeps ${q.quality.maxDecals} laid by game code, as '
                  '${switch (q) {
                    DecalPreviewQuality.low => 'a low-end phone or the web',
                    DecalPreviewQuality.medium => 'most phones',
                    DecalPreviewQuality.high => 'a desktop',
                  }} does: past it the oldest fade',
          },
          onChanged: setQuality,
        ),
      ),
    ];
    final right = <Widget>[
      SizedBox(
        width: 112,
        child: EditorDropdown<DecalLighting>(
          key: const ValueKey('preview:lighting'),
          value: _lighting,
          tooltip: 'How the stage is lit',
          options: [
            for (final l in DecalLighting.values)
              EditorDropdownOption(value: l, label: l.label, detail: l.detail),
          ],
          onChanged: setLighting,
        ),
      ),
      const SizedBox(width: 4),
      EditorChip(
        key: const ValueKey('preview:moving'),
        label: 'Move',
        icon: Icons.swap_horiz,
        tooltip:
            'Slides the box to and fro: what is laid on it rides along (M)',
        selected: _preview.moving,
        onTap: () => setMoving(!_preview.moving),
      ),
      const SizedBox(width: 4),
      EditorChip(
        label: 'Box',
        icon: Icons.check_box_outline_blank,
        tooltip: 'The box a click lays, where the pointer is (B)',
        selected: _showBox,
        onTap: () => setShowBox(!_showBox),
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
              'Frame the stage again (F)',
              selected: _atStart,
              onTap: fit,
            ),
          ],
        ),
      ),
      const ToolSeparator(),
      ShortcutsHint(DecalWorkspaceState.shortcuts),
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
        onPointerDown: _pointerDown,
        onPointerMove: _pointerMove,
        onPointerUp: _pointerUp,
        onPointerCancel: (_) => _pointerEnd(),
        onPointerHover: (e) {
          _hover = e.localPosition;
          _ghostChanged();
        },
        onPointerSignal: (event) {
          if (event is! PointerScrollEvent) return;
          _zoomTo(_zoom * math.pow(0.999, event.scrollDelta.dy));
        },
        child: MouseRegion(
          cursor: _spray
              ? SystemMouseCursors.precise
              : SystemMouseCursors.click,
          onExit: (_) {
            _hover = null;
            _ghostChanged();
          },
          child: ClipRect(
            child: ColoredBox(
              color: PreviewLook.backdrop,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(
                    child: CustomPaint(
                      painter: _DecalPicture(this, repaint: _frames),
                    ),
                  ),
                  IgnorePointer(
                    child: RepaintBoundary(
                      child: ValueListenableBuilder<int>(
                        valueListenable: _framing,
                        builder: (context, _, _) => CustomPaint(
                          painter: _GhostPainter(
                            projectionView: _projectionView,
                            lines: _ghost,
                            color: DecalWorkspaceState._ghostColor,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_noGpu)
                    Center(
                      child: Text(
                        'No GPU for a picture: the decals are still laid.',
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

  void _pointerDown(PointerDownEvent e) {
    _downAt = e.localPosition;
    _downButtons = e.buttons;
    _dragging = false;
    if (_spray && e.buttons == kPrimaryButton) {
      _spraying = true;
      _sprayAt = e.localPosition;
      _sprayCarry = 1 / DecalWorkspacePreview._sprayRate;
      _requestFrame();
    }
  }

  void _pointerMove(PointerMoveEvent e) {
    _hover = e.localPosition;
    if (_spraying) {
      _sprayAt = e.localPosition;
      _ghostChanged();
      return;
    }
    final down = _downAt;
    if (down == null) return;
    if (!_dragging && (e.localPosition - down).distance < 4) return;
    _dragging = true;
    _yaw += e.delta.dx * 0.01;
    _pitch = (_pitch - e.delta.dy * 0.01).clamp(-1.45, 0.2);
    _frameView();
  }

  void _pointerUp(PointerUpEvent e) {
    final click =
        _downAt != null &&
        !_dragging &&
        !_spraying &&
        _downButtons == kPrimaryButton;
    _pointerEnd();
    if (click) layAt(e.localPosition);
  }

  void _pointerEnd() {
    _downAt = null;
    _dragging = false;
    if (_spraying) {
      _spraying = false;
      _numbers.value++;
    }
  }

  Widget _numbersChip() => ValueListenableBuilder<int>(
    valueListenable: _numbers,
    builder: (context, _, _) {
      final p = _preview;
      final n = p.liveDecals;
      return Tooltip(
        message:
            'Decals laid · triangles they were cut into · meshes they are '
            'drawn as (a draw call each) · meshes built so far · '
            'milliseconds the last cut took · draw calls a frame takes',
        child: PreviewChip(
          '$n decal${n == 1 ? '' : 's'} · ${p.triangles} triangles · '
          '${p.meshes} mesh${p.meshes == 1 ? '' : 'es'} · '
          '${p.rebuilds} built · ${p.layMs.toStringAsFixed(2)} ms · '
          '$_drawCalls draw call${_drawCalls == 1 ? '' : 's'}',
          icon: Icons.speed,
        ),
      );
    },
  );

  Widget _chips() => Wrap(
    spacing: 6,
    runSpacing: 4,
    children: [
      if (_drawError case final error?)
        PreviewChip('$error', icon: Icons.warning_amber_rounded, warn: true),
      PreviewChip(
        _spray
            ? 'Hold and drag to spray · right-drag to turn · scroll to zoom'
            : 'Click to lay one · drag to turn · scroll to zoom',
        icon: Icons.ads_click,
      ),
    ],
  );
}

/// The preview's picture: the surface's last presented frame, scaled to
/// the view. Painted again when a frame is presented, nothing built.
final class _DecalPicture extends CustomPainter {
  _DecalPicture(this.state, {required super.repaint});

  final DecalWorkspaceState state;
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
  bool shouldRepaint(_DecalPicture old) => !identical(old.state, state);
}

/// The box a click would lay, through the preview's view.
final class _GhostPainter extends CustomPainter {
  _GhostPainter({
    required this.projectionView,
    required this.lines,
    required this.color,
  });

  final Matrix4? projectionView;
  final Float32List lines;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final m = projectionView;
    if (m == null || lines.isEmpty) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..isAntiAlias = true;
    for (var i = 0; i + 5 < lines.length; i += 6) {
      final a = PreviewGrid3D.project(
        m,
        size,
        lines[i],
        lines[i + 1],
        lines[i + 2],
      );
      final b = PreviewGrid3D.project(
        m,
        size,
        lines[i + 3],
        lines[i + 4],
        lines[i + 5],
      );
      if (a == null || b == null) continue;
      canvas.drawLine(a, b, paint);
    }
  }

  @override
  bool shouldRepaint(_GhostPainter old) =>
      !identical(old.projectionView, projectionView) ||
      !identical(old.lines, lines) ||
      old.color != color;
}
