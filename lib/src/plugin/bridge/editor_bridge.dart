import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:just_debugger/just_debugger.dart' show DebuggerLogLevel;
import 'package:just_editor_core/host.dart';
import 'package:just_editor_core/io.dart';
import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show EditorBridgeAddress;

import '../just_game_editor_plugin.dart';
import 'bridge_actions.dart';

/// Lets an AI assistant on this computer see and change the open level,
/// through `just game mcp`.
///
/// Off until the author switches it on ([enabled], in the editor's
/// settings). While on it listens on this computer only, on a port the
/// system picks, and writes where, with a secret made for this run, to
/// [EditorBridgeAddress.path]. A caller that does not show the secret first
/// is closed. Only a debug build of the editor makes one: a release has no
/// editor.
@internal
final class EditorBridge {
  EditorBridge._(this._plugin, this._root);

  /// Whether assistants may connect, by the author's choice. Its own
  /// preference, not one of the settings that are exported and imported: a
  /// settings file from someone else cannot switch it on.
  static final SettingPref<bool> enabled = SettingPref.boolean(
    'assistants.bridge',
    false,
  );

  final JustGameEditorPlugin _plugin;
  final String _root;
  late final BridgeActions _actions = BridgeActions(_plugin);

  LocalServer? _server;
  String _token = '';
  final Map<LocalConnection, String> _callers = {};

  /// The work asked for, one thing at a time, whoever asks.
  Future<void> _turn = Future.value();
  bool _wanted = false;
  Future<void> _switching = Future.value();

  /// The bridge of [plugin], in the project at [root], following [enabled]:
  /// it starts and stops as the author switches it. Null where there is no
  /// project to serve — under `flutter test` — and in any build but a debug
  /// one.
  static EditorBridge? follow(JustGameEditorPlugin plugin) {
    if (!kDebugMode || Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    return followIn(plugin, Directory.current.path);
  }

  /// [follow] in the project at [root], under `flutter test` too.
  @visibleForTesting
  static EditorBridge followIn(JustGameEditorPlugin plugin, String root) {
    final bridge = EditorBridge._(plugin, root);
    bridge._watched.addListener(bridge._sync);
    bridge._sync();
    return bridge;
  }

  late final ValueListenable<bool> _watched = _plugin.scope.prefs.watch(
    enabled,
  );

  void _sync() {
    _wanted = _watched.value;
    _switching = _switching.then((_) => _wanted ? _start() : _stop());
  }

  /// Completes once the last switch has been made.
  @visibleForTesting
  Future<void> get settled => _switching;

  File get _file => File('$_root/${EditorBridgeAddress.path}');

  Future<void> _start() async {
    if (_server != null) return;
    try {
      _token = _secret();
      final server = _server = await LocalServer.start(
        _take,
        maxLineBytes: EditorBridgeAddress.maxRequestBytes,
      );
      _file.createSync(recursive: true);
      if (!Platform.isWindows) {
        // Other people who use this computer cannot read the secret.
        Process.runSync('chmod', ['600', _file.path]);
      }
      _file.writeAsStringSync(
        EditorBridgeAddress(
          port: server.port,
          token: _token,
          pid: pid,
        ).encode(),
      );
      _publish();
      _say('AI assistants on this computer may connect (just game mcp).');
    } on Object catch (error) {
      await _stop();
      _say(
        'AI assistants cannot connect: $error',
        level: DebuggerLogLevel.error,
      );
    }
  }

  Future<void> _stop() async {
    final server = _server;
    if (server == null) return;
    _server = null;
    _token = '';
    _callers.clear();
    // Before anything is waited for: the editor may be going.
    _plugin.assistants.value = null;
    _say('AI assistants can no longer connect.');
    try {
      if (_file.existsSync()) _file.deleteSync();
    } on FileSystemException {
      // Nothing answers at what it says any more.
    }
    await server.close();
  }

  /// Closes every connection and stops listening, for good.
  void dispose() {
    _watched.removeListener(_sync);
    _wanted = false;
    unawaited(_stop());
  }

  static String _secret() {
    final random = Random.secure();
    return base64Url.encode([for (var i = 0; i < 32; i++) random.nextInt(256)]);
  }

  void _take(LocalConnection caller) {
    // Long enough for a greeting; a caller that says nothing is let go.
    final waiting = Timer(const Duration(seconds: 10), caller.close);
    unawaited(
      caller.done.whenComplete(() {
        waiting.cancel();
        final name = _callers.remove(caller);
        if (name == null) return;
        _publish();
        _say('$name disconnected.');
      }),
    );
    caller.lines.listen((line) {
      final (:id, :action, :args, :greeting) = _read(line);
      if (!_callers.containsKey(caller)) {
        final name = action == 'hello' ? _greeted(greeting) : null;
        if (name == null) {
          _answer(caller, id, error: 'Not let in.');
          caller.close();
          return;
        }
        waiting.cancel();
        _callers[caller] = name;
        _publish();
        _say('$name connected.');
        _answer(
          caller,
          id,
          ok: {'editor': true, 'protocol': EditorBridgeAddress.currentProtocol},
        );
        return;
      }
      _turn = _turn.then((_) => _do(caller, id, action, args));
    });
  }

  Future<void> _do(
    LocalConnection caller,
    Object? id,
    String action,
    Map<String, Object?> args,
  ) async {
    final by = _callers[caller];
    // Gone, or switched off, while it waited its turn.
    if (by == null || _server == null) return;
    try {
      _answer(caller, id, ok: await _actions.run(by, action, args));
    } on AssistantRefusal catch (refusal) {
      _answer(caller, id, error: refusal.why);
    } on Object catch (error, stack) {
      _say(
        '$by asked for $action, which failed: $error',
        level: DebuggerLogLevel.error,
        details: '$stack',
      );
      _answer(caller, id, error: 'The editor failed: $error');
    }
  }

  static ({
    Object? id,
    String action,
    Map<String, Object?> args,
    Map<String, Object?> greeting,
  })
  _read(String line) {
    Object? json;
    try {
      json = jsonDecode(line);
    } on FormatException {
      json = null;
    }
    final request = json is Map ? json.cast<String, Object?>() : const {};
    return (
      id: request['id'],
      action: request['do']?.toString() ?? '',
      args: switch (request['args']) {
        final Map<Object?, Object?> args => args.cast<String, Object?>(),
        _ => const {},
      },
      greeting: request.cast<String, Object?>(),
    );
  }

  /// The name of a caller that shows the secret; null for one that does not.
  String? _greeted(Map<String, Object?> greeting) {
    final shown = greeting['token'];
    if (_token.isEmpty || shown is! String || !_isToken(shown)) return null;
    final name = switch (greeting['client']) {
      final String name => name.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' '),
      _ => '',
    }.trim();
    if (name.isEmpty) return 'An assistant';
    return name.length <= 40 ? name : name.substring(0, 40);
  }

  /// Compared whole, whatever differs, so that how long it takes says
  /// nothing.
  bool _isToken(String shown) {
    var differs = shown.length ^ _token.length;
    for (var i = 0; i < _token.length; i++) {
      differs |=
          _token.codeUnitAt(i) ^ (i < shown.length ? shown.codeUnitAt(i) : 0);
    }
    return differs == 0;
  }

  void _answer(
    LocalConnection caller,
    Object? id, {
    Object? ok,
    String? error,
  }) {
    caller.send(jsonEncode({'id': id, 'ok': ?ok, 'error': ?error}));
  }

  void _publish() {
    if (_server != null) _plugin.assistants.value = [..._callers.values];
  }

  void _say(
    String message, {
    DebuggerLogLevel level = DebuggerLogLevel.info,
    String? details,
  }) => _plugin.scope.log.log(
    message,
    source: 'assistant',
    category: 'editor',
    level: level,
    details: details,
  );
}
