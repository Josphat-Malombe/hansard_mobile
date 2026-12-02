import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/api/private_delivery.dart';
import '../../core/errors/api_failure.dart';
import '../operations/domain.dart';
import '../operations/operations.dart';
import '../recordings/upload_service.dart' show fileChecksum;

final documentsProvider = Provider<PrivateDocuments?>((ref) {
  final op = ref.watch(operationsProvider);
  if (op == null) return null;
  final service = PrivateDocuments(op);
  ref.onDispose(service.dispose);
  return service;
});

class PrivateDocuments extends ChangeNotifier {
  PrivateDocuments(
    this.op, {
    this.directory = getTemporaryDirectory,
    this.anonymousTransport,
  }) {
    op.cleanup.add(clear);
    op.accessLost.add(clear);
  }
  final Operations op;
  final Future<Directory> Function() directory;
  final Dio Function()? anonymousTransport;
  final Map<String, String> files = {};
  final Map<String, CancelToken> tokens = {};
  final Map<String, double?> progress = {};
  Future<Directory>? _root;
  int epoch = 0;
  bool closed = false;

  Future<Directory> _initialize() async {
    final parent = Directory('${(await directory()).path}/hansard_documents');
    await parent.create(recursive: true);
    final root = await parent.resolveSymbolicLinks();
    // This app-owned directory contains only disposable previews/downloads.
    // New account sessions remove abandoned files from terminated sessions.
    await for (final entity in parent.list(followLinks: false)) {
      if (entity is Directory &&
          entity.path
              .split(Platform.pathSeparator)
              .last
              .startsWith('session_')) {
        final resolved = await entity.resolveSymbolicLinks();
        if (resolved.startsWith('$root${Platform.pathSeparator}')) {
          await entity.delete(recursive: true);
        }
      }
    }
    final session = Directory('$root/session_${const Uuid().v4()}');
    await session.create();
    return session;
  }

  Future<String> download(String id, {bool publication = false}) async {
    final key = '${publication ? 'publication' : 'document'}:$id';
    if (closed || op.closed) throw ApiFailure.cancelled;
    if (tokens.containsKey(key)) {
      throw const ApiFailure('This download is already in progress.');
    }
    final generation = epoch;
    final cancel = CancelToken();
    tokens[key] = cancel;
    progress[key] = null;
    _notify();
    String? path;
    PrivateResponse? delivery;
    try {
      final base = 'reports/${publication ? 'publications' : 'documents'}/$id/';
      final metadata = await op.get(base, cancel: cancel);
      if (publication && !allows(metadata, 'download')) {
        throw const ApiFailure('This publication is unavailable for download.');
      }
      final document = publication
          ? <String, dynamic>{'format': 'pdf'}
          : metadata;
      // Publication-only readers may not possess artifact-directory rights.
      // The publication endpoint itself remains the authority for its bytes.
      final root = await (_root ??= _initialize());
      final format = publication ? 'pdf' : document['format'];
      if (!['pdf', 'docx'].contains(format)) {
        throw const ApiFailure('Unsupported document format.');
      }
      path = '${root.path}/${const Uuid().v4()}.$format';
      delivery = await openPrivateStream(
        op.api.dio,
        '${base}download/',
        cancel: cancel,
        anonymousTransport: anonymousTransport,
      );
      final response = delivery.response;
      final expected =
          document['file_size'] as int? ??
          int.tryParse(response.headers.value('content-length') ?? '');
      if (expected != null && expected > 100 * 1024 * 1024) {
        throw const ApiFailure(
          'This document exceeds the private download limit.',
        );
      }
      var received = 0;
      var lastProgress = -1.0;
      final target = File(path).openWrite();
      Stream<List<int>> checked() async* {
        await for (final bytes in response.data!.stream) {
          if (closed ||
              op.closed ||
              generation != epoch ||
              cancel.isCancelled) {
            throw ApiFailure.cancelled;
          }
          received += bytes.length;
          if (received > 100 * 1024 * 1024) {
            throw const ApiFailure('Document size limit exceeded.');
          }
          progress[key] = expected == null || expected == 0
              ? null
              : received / expected;
          if (progress[key] != null && progress[key]! >= lastProgress + .01) {
            lastProgress = progress[key]!;
            _notify();
          }
          yield bytes;
        }
      }

      try {
        await target.addStream(checked());
      } finally {
        await target.flush();
        await target.close();
      }
      if (expected != null && received != expected) {
        throw const ApiFailure('The document download was incomplete.');
      }
      final checksum = publication
          ? metadata['document_checksum']
          : document['checksum'];
      if (checksum != null && await fileChecksum(path) != checksum) {
        throw const ApiFailure('The document integrity check failed.');
      }
      if (closed || op.closed || generation != epoch || cancel.isCancelled) {
        throw ApiFailure.cancelled;
      }
      final previous = files[key];
      files[key] = path;
      if (previous != null) await _remove(previous);
      progress[key] = 1;
      return path;
    } on Object catch (error) {
      if (path != null) await _remove(path);
      throw ApiFailure.from(error);
    } finally {
      delivery?.close();
      tokens.remove(key);
      _notify();
    }
  }

  void cancel(String key) => tokens[key]?.cancel();
  Future<void> release(String path) async {
    files.removeWhere((_, value) => value == path);
    await _remove(path);
    _notify();
  }

  Future<void> _remove(String path) async {
    final file = File(path);
    if (!await file.exists() || _root == null) return;
    final root = await (await _root!).resolveSymbolicLinks();
    final actual = await file.resolveSymbolicLinks();
    if (actual.startsWith('$root${Platform.pathSeparator}')) {
      await file.delete();
    }
  }

  void clear() {
    epoch++;
    for (final token in tokens.values.toList()) {
      token.cancel();
    }
    final retained = files.values.toList();
    files.clear();
    progress.clear();
    for (final path in retained) {
      unawaited(_remove(path));
    }
    _notify();
  }

  void _notify() {
    if (!closed) notifyListeners();
  }

  @override
  void dispose() {
    clear();
    closed = true;
    op.cleanup.remove(clear);
    op.accessLost.remove(clear);
    super.dispose();
  }
}
