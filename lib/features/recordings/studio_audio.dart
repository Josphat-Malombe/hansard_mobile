// StreamAudioSource is pinned to just_audio 0.10.x and covered by transport tests.
// ignore_for_file: experimental_member_use
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/errors/api_failure.dart';
import '../../core/widgets/studio_widgets.dart';
import '../operations/domain.dart';
import '../operations/operations.dart';

class AuthenticatedAudioSource extends StreamAudioSource {
  AuthenticatedAudioSource(
    this.op,
    this.path,
    this.tokens, {
    this.anonymousTransport,
  });
  final Operations op;
  final String path;
  final Set<CancelToken> tokens;
  final Dio Function()? anonymousTransport;
  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    if (op.closed || !op.foreground) throw ApiFailure.cancelled;
    final cancel = CancelToken();
    tokens.add(cancel);
    Dio? signedClient;
    try {
      final rangeHeaders = <String, Object>{
        if (start != null || end != null)
          'Range': 'bytes=${start ?? 0}-${end == null ? '' : end - 1}',
      };
      var response = await op.api.dio.get<ResponseBody>(
        path,
        cancelToken: cancel,
        options: Options(
          responseType: ResponseType.stream,
          headers: rangeHeaders,
          followRedirects: false,
          validateStatus: (status) =>
              status != null &&
              ((status >= 200 && status < 300) ||
                  const [302, 303, 307, 308].contains(status)),
        ),
      );
      if (const [302, 303, 307, 308].contains(response.statusCode)) {
        final location = Uri.tryParse(response.headers.value('location') ?? '');
        await response.data?.stream.drain<void>();
        if (location == null ||
            location.scheme != 'https' ||
            location.host.isEmpty ||
            location.userInfo.isNotEmpty ||
            location.hasFragment) {
          throw const ApiFailure(
            'The audio server returned an invalid delivery address.',
          );
        }
        // A backend-issued signed URL is used only in memory by an anonymous
        // transport. API credentials never travel to the object storage origin.
        signedClient =
            anonymousTransport?.call() ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 25),
                receiveTimeout: const Duration(seconds: 25),
                sendTimeout: const Duration(seconds: 25),
                followRedirects: false,
              ),
            );
        response = await signedClient.get<ResponseBody>(
          location.toString(),
          cancelToken: cancel,
          options: Options(
            responseType: ResponseType.stream,
            followRedirects: false,
            headers: rangeHeaders,
          ),
        );
      }
      if (op.closed) {
        cancel.cancel();
        throw ApiFailure.cancelled;
      }
      final range = response.headers.value('content-range');
      final total = range == null
          ? int.tryParse(response.headers.value('content-length') ?? '')
          : int.tryParse(range.split('/').last);
      final offset = range == null
          ? 0
          : int.tryParse(range.split(' ').last.split('-').first) ?? 0;
      final length = int.tryParse(
        response.headers.value('content-length') ?? '',
      );
      if (total == null || length == null) {
        throw const ApiFailure(
          'The audio server did not provide a seekable byte range.',
        );
      }
      Stream<List<int>> stream() async* {
        try {
          await for (final bytes in response.data!.stream) {
            if (op.closed) throw ApiFailure.cancelled;
            yield bytes;
          }
        } finally {
          tokens.remove(cancel);
          signedClient?.close(force: true);
        }
      }

      return StreamAudioResponse(
        sourceLength: total,
        contentLength: length,
        offset: offset,
        stream: stream(),
        contentType: 'audio/flac',
      );
    } on Object {
      tokens.remove(cancel);
      signedClient?.close(force: true);
      rethrow;
    }
  }
}

class StudioAudioController extends ChangeNotifier {
  StudioAudioController(this.op) {
    op.cleanup.add(close);
    op.accessLost.add(_accessLost);
    op.addListener(_lifecycle);
    _subscriptions.add(player.positionStream.listen((_) => _notify()));
    _subscriptions.add(player.playerStateStream.listen((_) => _notify()));
    _subscriptions.add(
      player.errorStream.listen((_) {
        failure = const ApiFailure(
          'Audio playback stopped. Reload to check your access and connection.',
        );
        _notify();
      }),
    );
  }
  final Operations op;
  final player = AudioPlayer();
  final Set<CancelToken> tokens = {};
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  int baseMs = 0;
  int? maxMs;
  String? recording;
  ApiFailure? failure;
  bool loading = false, closed = false;
  int get positionMs => baseMs + player.position.inMilliseconds;
  int? get durationMs => maxMs ?? player.duration?.inMilliseconds;
  Future<void> load(String id, {Json? chunk}) async {
    if (closed) return;
    loading = true;
    failure = null;
    _notify();
    try {
      for (final token in tokens) {
        token.cancel();
      }
      tokens.clear();
      await player.stop();
      final record = await op.get('recordings/$id/');
      if (!allows(record, 'playback')) {
        throw const ApiFailure(
          'Prepared audio is unavailable or your playback permission has changed.',
        );
      }
      final proceeding = await op.get('proceedings/${record['proceeding']}/');
      final own = objects(proceeding['current_user_assignments']);
      final scoped = op.access().has('proceedings.report_proceeding');
      if (scoped &&
          !own.any(
            (a) =>
                a['scope'] == 'whole_proceeding' && a['status'] != 'cancelled',
          )) {
        if (chunk == null) {
          throw const ApiFailure(
            'This account has interval-scoped reporting access. Choose an audio chunk wholly contained within your assignment.',
          );
        }
        final intervals = AudioInterval.fromAssignments(
          own,
          record['timeline_offset_ms'] as int?,
          record['duration_ms'] as int?,
        );
        if (!intervals.any(
          (i) => i.covers(
            chunk['start_offset_ms'] as int,
            chunk['end_offset_ms'] as int,
          ),
        )) {
          throw const ApiFailure(
            'This chunk extends outside your assigned interval. The server does not currently provide interval-clipped audio.',
          );
        }
      }
      recording = id;
      baseMs = chunk?['start_offset_ms'] as int? ?? 0;
      maxMs = chunk == null
          ? record['duration_ms'] as int?
          : (chunk['end_offset_ms'] as int) - baseMs;
      final uri = Uri(
        path: 'recordings/$id/playback/',
        queryParameters: chunk == null
            ? null
            : {'chunk_id': chunk['id'].toString()},
      );
      await player.setAudioSource(
        AuthenticatedAudioSource(op, uri.toString(), tokens),
      );
      if (closed) await player.stop();
    } on Object catch (error) {
      failure = error is ApiFailure
          ? error
          : const ApiFailure(
              'Unable to open prepared audio. Check access, connectivity and stream delivery configuration.',
            );
    } finally {
      loading = false;
      _notify();
    }
  }

  Future<void> seekRecording(int milliseconds) async {
    if (recording == null || failure != null) return;
    final local = milliseconds - baseMs;
    if (local < 0 || (durationMs != null && local > durationMs!)) {
      failure = const ApiFailure(
        'This timestamp is outside the currently authorized audio source.',
      );
      _notify();
      return;
    }
    await player.seek(Duration(milliseconds: local));
  }

  Future<void> toggle() async {
    if (player.playing) {
      await player.pause();
    } else {
      unawaited(player.play());
    }
  }

  void _lifecycle() {
    if (!op.foreground) {
      unawaited(player.pause());
      for (final token in tokens.toList()) {
        token.cancel();
      }
    }
  }

  void _accessLost() {
    for (final token in tokens.toList()) {
      token.cancel();
    }
    unawaited(player.stop());
    recording = null;
    failure = const ApiFailure(
      'Audio access changed. Reload the workspace to continue.',
    );
    _notify();
  }

  void _notify() {
    if (!closed) notifyListeners();
  }

  void close() {
    if (closed) return;
    closed = true;
    for (final token in tokens) {
      token.cancel();
    }
    tokens.clear();
    for (final sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    unawaited(player.dispose());
    recording = null;
  }

  @override
  void dispose() {
    close();
    op.cleanup.remove(close);
    op.accessLost.remove(_accessLost);
    op.removeListener(_lifecycle);
    super.dispose();
  }
}

class StudioAudioPlayer extends StatelessWidget {
  const StudioAudioPlayer({
    super.key,
    required this.controller,
    required this.recording,
    this.compact = false,
  });
  final StudioAudioController controller;
  final String recording;
  final bool compact;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final duration = controller.durationMs;
      final position = controller.player.position.inMilliseconds;
      return Card(
        child: Padding(
          padding: EdgeInsets.all(compact ? 6 : 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (controller.failure != null)
                FailureNotice(controller.failure!),
              if (controller.loading ||
                  controller.player.processingState ==
                      ProcessingState.buffering)
                const LinearProgressIndicator(minHeight: 2),
              Row(
                children: [
                  IconButton(
                    tooltip: 'Back ten seconds',
                    onPressed: () => controller.seekRecording(
                      (controller.positionMs - 10000).clamp(
                        controller.baseMs,
                        controller.baseMs + (duration ?? 0),
                      ),
                    ),
                    icon: const Icon(Icons.replay_10),
                  ),
                  IconButton(
                    tooltip: controller.player.playing ? 'Pause' : 'Play',
                    onPressed: controller.loading
                        ? null
                        : () async {
                            if (controller.recording != recording ||
                                controller.failure != null) {
                              await controller.load(recording);
                            }
                            if (controller.failure == null) {
                              await controller.toggle();
                            }
                          },
                    icon: Icon(
                      controller.player.playing
                          ? Icons.pause_circle_outline
                          : Icons.play_circle_outline,
                    ),
                    iconSize: 36,
                  ),
                  IconButton(
                    tooltip: 'Forward ten seconds',
                    onPressed: () => controller.seekRecording(
                      (controller.positionMs + 10000).clamp(
                        controller.baseMs,
                        controller.baseMs + (duration ?? 0),
                      ),
                    ),
                    icon: const Icon(Icons.forward_10),
                  ),
                  const Spacer(),
                  DropdownButton<double>(
                    value: controller.player.speed,
                    items: [
                      for (final speed in [.75, 1.0, 1.25, 1.5, 2.0])
                        DropdownMenuItem(value: speed, child: Text('$speed×')),
                    ],
                    onChanged: (speed) {
                      if (speed != null) controller.player.setSpeed(speed);
                    },
                  ),
                ],
              ),
              if (!compact)
                Slider(
                  value: duration == null || duration <= 0
                      ? 0
                      : (position / duration).clamp(0, 1),
                  onChanged: duration == null
                      ? null
                      : (value) => controller.seekRecording(
                          controller.baseMs + (value * duration).round(),
                        ),
                ),
              Text(
                '${timeLabel(controller.positionMs)} / ${timeLabel(duration == null ? null : controller.baseMs + duration)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (compact)
                Slider(
                  value: duration == null || duration <= 0
                      ? 0
                      : (position / duration).clamp(0, 1),
                  onChanged: duration == null
                      ? null
                      : (value) => controller.seekRecording(
                          controller.baseMs + (value * duration).round(),
                        ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
