import 'dart:async';
import 'dart:convert';

import 'package:just_editor_core/io.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show RunningGame;

import 'profiler_link.dart';

/// A game in a debug or profile build running elsewhere — on this computer
/// or on a phone — reached over the Dart VM service `flutter run` opens.
final class VmServiceLink implements ProfilerLink {
  VmServiceLink._(this._socket) {
    _heard = _socket.listen(
      _onMessage,
      onDone: _onGone,
      onError: (Object _) => _onGone(),
      cancelOnError: true,
    );
  }

  /// Connects to the game [address] names, in any of the forms it is
  /// printed in. Throws a [ProfilerRefusal] that says what is wrong.
  static Future<VmServiceLink> connect(String address) async {
    final uri = RunningGame.socketOf(address);
    if (uri == null) {
      throw const ProfilerRefusal(
        'That is no address of a running game. It is the one that '
        '`just game run --profile` prints after "Dart VM Service".',
      );
    }
    final WebSocket socket;
    try {
      socket = await WebSocket.connect(
        '$uri',
      ).timeout(const Duration(seconds: 5));
    } on Object {
      throw ProfilerRefusal(
        'Nothing answers at ${uri.host}:${uri.port}: the game there has '
        'ended, or runs as a release build.',
      );
    }
    final link = VmServiceLink._(socket);
    try {
      await link._findGame();
      return link;
    } on Object {
      await link.close();
      rethrow;
    }
  }

  final WebSocket _socket;
  late final StreamSubscription<dynamic> _heard;
  final Map<String, Completer<Map<String, Object?>>> _waiting = {};
  final Completer<void> _gone = Completer();
  int _asked = 0;
  late String _isolate, _extension;
  Map<String, String> _about = const {};

  /// Done once the game has ended or the connection broke.
  Future<void> get gone => _gone.future;

  @override
  String get name =>
      [_about['Device'] ?? 'Running game', ?_about['Build']].join(', ');

  @override
  bool get isElsewhere => true;

  void _onMessage(dynamic message) {
    if (message is! String) return;
    final json = jsonDecode(message);
    if (json is! Map) return;
    final waiting = _waiting.remove(json['id']);
    if (waiting == null) return;
    if (json['result'] case final Map<String, Object?> result) {
      waiting.complete(result);
    } else {
      final error = json['error'];
      waiting.completeError(
        ProfilerRefusal(
          error is Map
              ? '${(error['data'] as Map?)?['details'] ?? error['message']}'
              : 'The game gave no answer',
        ),
      );
    }
  }

  void _onGone() {
    if (!_gone.isCompleted) _gone.complete();
    final waiting = [..._waiting.values];
    _waiting.clear();
    for (final one in waiting) {
      one.completeError(const ProfilerRefusal('The game has ended'));
    }
  }

  Future<Map<String, Object?>> _call(
    String method, {
    Map<String, Object?> params = const {},
    Duration patience = const Duration(seconds: 15),
  }) {
    if (_gone.isCompleted) {
      return Future.error(const ProfilerRefusal('The game has ended'));
    }
    final id = '${_asked++}';
    final answer = _waiting[id] = Completer();
    _socket.add(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        'params': params,
      }),
    );
    return answer.future.timeout(
      patience,
      onTimeout: () {
        _waiting.remove(id);
        throw const ProfilerRefusal('The game took too long to answer');
      },
    );
  }

  /// Finds the engine that runs: a program can have made several, and one
  /// that has ended still says so.
  Future<void> _findGame() async {
    final vm = await _call('getVM');
    for (final isolate in (vm['isolates'] as List? ?? const []).cast<Map>()) {
      final id = isolate['id'] as String;
      final Map<String, Object?> its;
      try {
        its = await _call('getIsolate', params: {'isolateId': id});
      } on ProfilerRefusal {
        continue; // Ended since.
      }
      final offered = [
        for (final name in (its['extensionRPCs'] as List? ?? const []))
          if (name is String &&
              name.startsWith(ProfilerService.extensionPrefix))
            name,
      ];
      for (final name in offered.reversed) {
        _isolate = id;
        _extension = name;
        try {
          final info = await _ask('info');
          _about = (info['about']! as Map).cast();
          return;
        } on ProfilerRefusal {
          continue;
        }
      }
    }
    throw const ProfilerRefusal(
      'The program there has no running game that can be profiled. It takes '
      'just_game_engine 2.3.0 or later, in a debug or profile build, with '
      'its engine started.',
    );
  }

  Future<Map<String, Object?>> _ask(
    String question, {
    Map<String, String> args = const {},
    Duration patience = const Duration(seconds: 15),
  }) async {
    final answer = await _call(
      _extension,
      params: {'isolateId': _isolate, 'ask': question, ...args},
      patience: patience,
    );
    if (answer['error'] case final String reason) throw ProfilerRefusal(reason);
    return answer;
  }

  @override
  Future<Map<String, String>> about() async => _about;

  @override
  Future<void> record({required bool on}) =>
      _ask('record', args: {'on': '$on'});

  @override
  Future<List<ProfileFrame>> frames({required int since}) async =>
      ProfileCapture.framesFromJson(
        await _ask('frames', args: {'since': '$since'}),
      );

  @override
  Future<MemoryReport> memory() async =>
      MemoryReport.fromJson(await _ask('memory', args: {'count': '1000'}));

  @override
  Future<GpuCosts> gpu() async => GpuCosts.fromAnswer(
    await _ask('gpu', patience: const Duration(minutes: 2)),
  );

  @override
  Future<void> close() async {
    _onGone();
    await _heard.cancel();
    await _socket.close();
  }
}
