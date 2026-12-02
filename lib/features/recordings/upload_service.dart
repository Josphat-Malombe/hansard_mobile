import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/errors/api_failure.dart';
import '../operations/domain.dart';
import '../operations/operations.dart';

Future<String> fileChecksum(String path, {int? start, int? end}) => Isolate.run(
  () async =>
      (await sha256.bind(File(path).openRead(start, end)).first).toString(),
);
List<int> missingPartNumbers(Json session) =>
    (object(session['progress'])['missing_parts'] as List? ?? []).cast<int>();

class UploadService extends ChangeNotifier {
  UploadService(this.op, {this.directory = getApplicationSupportDirectory}) {
    op.cleanup.add(close);
    op.addListener(_lifecycle);
  }
  final Operations op;
  final Future<Directory> Function() directory;
  final Set<String> busy = {};
  final Map<String, CancelToken> _cancel = {};
  final Map<String, String> messages = {};
  final Map<String, int> accepted = {};
  bool closed = false;
  Future<List<Json>> pending() async {
    await op.loadJournal();
    return objects(op.journal['uploads']);
  }

  Future<String> privatePath(String extension) async {
    final root = Directory('${(await directory()).path}/hansard_audio');
    await root.create(recursive: true);
    return '${root.path}/${const Uuid().v4()}.$extension';
  }

  Future<Json> importFile(
    String path,
    String name,
    String proceeding,
    String title,
    Json capabilities, {
    String source = 'imported',
    bool alreadyPrivate = false,
  }) async {
    final file = File(path);
    final size = await file.length();
    final formats = (capabilities['formats'] as List? ?? []).cast<String>();
    final extension = name.split('.').last.toLowerCase();
    if (size <= 0 || size > (capabilities['max_bytes'] as num? ?? 0)) {
      throw const ApiFailure(
        'This file is empty or exceeds the server upload limit.',
      );
    }
    if (!formats.contains(extension)) {
      throw const ApiFailure(
        'This audio format is not accepted by the server.',
      );
    }
    final destination = alreadyPrivate ? path : await privatePath(extension);
    if (!alreadyPrivate) await file.copy(destination);
    final item = <String, dynamic>{
      'local_id': const Uuid().v4(),
      'path': destination,
      'owned': true,
      'name': name,
      'size': size,
      'proceeding': proceeding,
      'payload': {'title': title, 'source': source, 'original_filename': name},
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };
    await op.loadJournal();
    final rows = objects(op.journal['uploads'])..add(item);
    op.journal['uploads'] = rows;
    await op.saveJournal();
    _notify();
    return item;
  }

  Future<void> saveCapture(String path, String proceeding, String title) async {
    await op.loadJournal();
    final rows = objects(op.journal['captures']);
    rows.add({
      'path': path,
      'proceeding': proceeding,
      'title': title,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
    op.journal['captures'] = rows;
    await op.saveJournal();
  }

  Future<void> _save(Json item) async {
    final rows = objects(op.journal['uploads']);
    final index = rows.indexWhere((r) => r['local_id'] == item['local_id']);
    if (index < 0) throw ApiFailure.cancelled;
    rows[index] = Map<String, dynamic>.from(item);
    op.journal['uploads'] = rows;
    await op.saveJournal();
  }

  Future<void> run(Json item) async {
    final key = item['local_id'] as String;
    if (busy.contains(key) || closed) return;
    busy.add(key);
    final cancel = CancelToken();
    _cancel[key] = cancel;
    messages[key] = 'Checking private audio…';
    _notify();
    void check() {
      if (closed || op.closed || !op.foreground || cancel.isCancelled) {
        throw ApiFailure.cancelled;
      }
    }

    try {
      final file = File(item['path'] as String);
      if (!await file.exists() || await file.length() != item['size']) {
        throw const ApiFailure(
          'The retained audio is missing or has changed. Select the original file again.',
        );
      }
      final checksum = await fileChecksum(file.path);
      check();
      if (item['checksum'] != null && item['checksum'] != checksum) {
        throw const ApiFailure(
          'The retained file checksum changed. Upload has been stopped.',
        );
      }
      item['checksum'] = checksum;
      await _save(item);
      check();
      if (item['recording'] == null) {
        messages[key] = 'Creating recording…';
        _notify();
        item['creation_id'] ??= const Uuid().v4();
        await _save(item);
        final record = await op.mutate(
          'proceedings/${item['proceeding']}/recordings/',
          {
            ...object(item['payload']),
            'client_creation_id': item['creation_id'],
          },
          cancel: cancel,
        );
        check();
        item['recording'] = record['id'];
        await _save(item);
      }
      final current = await op.get(
        'recordings/${item['recording']}/',
        cancel: cancel,
      );
      if (current['has_original'] == true) {
        await _finished(item);
        return;
      }
      if (!allows(current, 'upload')) {
        throw const ApiFailure(
          'This recording is no longer available for upload.',
        );
      }
      Json session = {};
      if (item['session'] != null) {
        try {
          session = await op.get('uploads/${item['session']}/', cancel: cancel);
        } on ApiFailure catch (e) {
          if (e.status != 404) rethrow;
        }
      }
      if (session.isEmpty ||
          session['is_expired'] == true ||
          ['expired', 'failed', 'aborted'].contains(session['status'])) {
        session = await op.mutate('recordings/${item['recording']}/uploads/', {
          'expected_file_size': item['size'],
          'expected_checksum': checksum,
        }, cancel: cancel);
        item['session'] = session['id'];
        await _save(item);
      }
      final partSize = session['part_size'] as int;
      if (partSize <= 0) {
        throw const ApiFailure(
          'The server returned an invalid upload part size.',
        );
      }
      for (final number in missingPartNumbers(session)) {
        check();
        final start = (number - 1) * partSize,
            end = (number * partSize).clamp(0, item['size'] as int);
        if (start < 0 || end <= start) {
          throw const ApiFailure(
            'The server returned an invalid upload part number.',
          );
        }
        final digest = await fileChecksum(file.path, start: start, end: end);
        check();
        messages[key] = 'Uploading part $number of ${session['total_parts']}';
        _notify();
        Stream<List<int>> body() => file.openRead(start, end);
        await op.api.dio.put<dynamic>(
          'uploads/${item['session']}/parts/$number/',
          data: body(),
          cancelToken: cancel,
          options: Options(
            contentType: 'application/octet-stream',
            headers: {'Content-Length': end - start, 'X-Part-SHA256': digest},
            extra: {'body_factory': body},
          ),
        );
        check();
        session = await op.get('uploads/${item['session']}/', cancel: cancel);
        accepted[key] =
            (object(session['progress'])['accepted_bytes'] as num? ?? 0)
                .toInt();
        _notify();
      }
      check();
      messages[key] = 'Finalizing and validating audio…';
      _notify();
      final finalized = await op.mutate(
        'uploads/${item['session']}/complete/',
        {},
        cancel: cancel,
      );
      check();
      if (finalized['has_original'] != true) {
        throw const ApiFailure(
          'Finalization has not yet been confirmed. Resume to check the server.',
        );
      }
      await _finished(item);
    } on Object catch (error) {
      messages[key] = ApiFailure.from(error).code == 'cancelled'
          ? 'Paused. Your audio is retained.'
          : ApiFailure.from(error).message;
    } finally {
      busy.remove(key);
      _cancel.remove(key);
      _notify();
    }
  }

  Future<void> _finished(Json item) async {
    messages[item['local_id'] as String] =
        'Upload finalized. Original accepted by server.';
    op.journal['uploads'] = objects(op.journal['uploads'])
        .where((r) => r['local_id'] != item['local_id'])
        .toList();
    await op.saveJournal();
    // Delete only our imported copy after server confirmation. Captured originals
    // remain until an explicit retention decision in the private-audio manager.
    if (object(item['payload'])['source'] != 'recorded') {
      await _deleteOwned(item);
    }
  }

  void pause(String id) {
    _cancel[id]?.cancel();
  }

  Future<void> abort(Json item) async {
    pause(item['local_id'] as String);
    if (item['session'] != null) {
      await op.mutate('uploads/${item['session']}/abort/', {});
    }
    item.remove('session');
    await _save(item);
    messages[item['local_id'] as String] =
        'Upload cancelled. Private audio retained.';
    _notify();
  }

  Future<void> discard(Json item) async {
    if (busy.contains(item['local_id'])) {
      throw const ApiFailure(
        'Pause this upload before removing its private copy.',
      );
    }
    await _deleteOwned(item);
    op.journal['uploads'] = objects(op.journal['uploads'])
        .where((r) => r['local_id'] != item['local_id'])
        .toList();
    await op.saveJournal();
    _notify();
  }

  Future<void> _deleteOwned(Json item) async {
    final root = await Directory('${(await directory()).path}/hansard_audio')
        .resolveSymbolicLinks();
    final file = File(item['path'] as String).absolute;
    if (item['owned'] == true && await file.exists()) {
      final canonical = await file.resolveSymbolicLinks();
      if (canonical.toLowerCase().startsWith(
        '$root${Platform.pathSeparator}'.toLowerCase(),
      )) {
        await file.delete();
      }
    }
  }

  Future<void> removeCapture(Json capture) async {
    await _deleteOwned({...capture, 'owned': true});
    op.journal['captures'] = objects(op.journal['captures'])
        .where((c) => c['path'] != capture['path'])
        .toList();
    await op.saveJournal();
    _notify();
  }

  void _lifecycle() {
    if (!op.foreground) {
      for (final cancel in _cancel.values) {
        cancel.cancel();
      }
    }
  }

  void _notify() {
    if (!closed) notifyListeners();
  }

  void close() {
    if (closed) return;
    closed = true;
    for (final cancel in _cancel.values) {
      cancel.cancel();
    }
    messages.clear();
    accepted.clear();
  }

  @override
  void dispose() {
    close();
    op.cleanup.remove(close);
    op.removeListener(_lifecycle);
    super.dispose();
  }
}
