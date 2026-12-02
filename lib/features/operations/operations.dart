import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../../core/api/api_client.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/auth/user_profile.dart';
import '../../core/errors/api_failure.dart';
import '../../core/providers.dart';
import 'domain.dart';

final operationalIdentityProvider = Provider<String?>((ref) {
  ref.watch(sessionProvider);
  final auth = ref.watch(authProvider);
  return auth.state.phase == SessionPhase.authenticated
      ? '${auth.state.access!.user.id}:${auth.api.tokens.generation}'
      : null;
});
final operationsProvider = Provider<Operations?>((ref) {
  final identity = ref.watch(operationalIdentityProvider);
  if (identity == null) return null;
  final auth = ref.read(authProvider);
  final op = Operations(
    auth.api,
    () => auth.state.access!,
    recovery: ProtectedRecovery(
      '${ref.read(configProvider).baseUri}:${auth.state.access!.user.id}',
    ),
  );
  ref.onDispose(op.dispose);
  return op;
});

abstract interface class RecoveryStore {
  Future<Json> read();
  Future<void> write(Json data);
}

class ProtectedRecovery implements RecoveryStore {
  ProtectedRecovery(String identity)
    : key = 'hansard.operations.v2.${Uri.encodeComponent(identity)}';
  final String key;
  final storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );
  @override
  Future<Json> read() async {
    final value = await storage.read(key: key);
    return value == null ? {} : object(jsonDecode(value));
  }

  @override
  Future<void> write(Json data) =>
      storage.write(key: key, value: jsonEncode(data));
}

class Operations extends ChangeNotifier with WidgetsBindingObserver {
  Operations(this.api, this.access, {required this.recovery}) {
    WidgetsBinding.instance.addObserver(this);
  }
  final ApiClient api;
  final WorkspaceAccess Function() access;
  final RecoveryStore recovery;
  final Set<CancelToken> _tokens = {};
  final List<void Function()> cleanup = [];
  final List<void Function()> accessLost = [];
  final List<Future<void> Function()> mutationDenied = [];
  bool foreground = true, closed = false;
  ApiFailure? accessFailure;
  Json _journal = {};
  Future<void>? _loaded;
  Future<void> _writing = Future.value();
  final Map<String, Future<Json>> _creating = {};
  Future<void> loadJournal() => _loaded ??= recovery.read().then((data) {
    if (!closed) _journal = data;
  });
  Json get journal => _journal;
  Future<void> saveJournal() {
    final snapshot = jsonDecode(jsonEncode(_journal)) as Json;
    final future = _writing.then((_) => recovery.write(snapshot));
    _writing = future.catchError((Object _) {});
    return future;
  }

  Future<T> _request<T>(
    Future<T> Function(CancelToken) perform, {
    CancelToken? cancel,
    bool mutation = false,
  }) async {
    if (closed || !foreground) throw ApiFailure.cancelled;
    final token = cancel ?? CancelToken();
    _tokens.add(token);
    try {
      final result = await perform(token);
      if (closed) throw ApiFailure.cancelled;
      return result;
    } on Object catch (error) {
      final failure = ApiFailure.from(error);
      if (failure.status == 403 || failure.status == 404) {
        if (mutation) {
          // An action can be forbidden while the underlying document remains
          // readable. Confirm read access before discarding unsaved content.
          for (final confirm in mutationDenied.toList()) {
            await confirm();
          }
        } else {
          accessFailure = failure;
          for (final callback in accessLost.toList()) {
            callback();
          }
        }
      }
      throw failure;
    } finally {
      _tokens.remove(token);
    }
  }

  Future<Json> get(String path, {Json query = const {}, CancelToken? cancel}) =>
      _request(
        (t) async => object(
          (await api.dio.get<dynamic>(
            path,
            queryParameters: query,
            cancelToken: t,
          )).data,
        ),
        cancel: cancel,
      );
  Future<RecordPage> page(
    String path, {
    Json query = const {},
    CancelToken? cancel,
  }) => _request(
    (t) async => RecordPage.parse(
      (await api.dio.get<dynamic>(
        path,
        queryParameters: query,
        cancelToken: t,
      )).data,
    ),
    cancel: cancel,
  );
  Future<Json> mutate(
    String path,
    Json body, {
    String method = 'POST',
    CancelToken? cancel,
  }) => _request(
    (t) async => object(
      (await api.dio.request<dynamic>(
        path,
        data: body,
        options: Options(method: method),
        cancelToken: t,
      )).data,
    ),
    cancel: cancel,
    mutation: true,
  );
  Future<Json> create(String key, String path, Json payload) {
    return _creating[key] ??= _create(key, path, payload).whenComplete(() {
      _creating.remove(key);
    });
  }

  Future<Json> _create(String key, String path, Json payload) async {
    await loadJournal();
    final pending = object(_journal['creations']);
    final existing = object(pending[key]);
    if (existing.isNotEmpty &&
        jsonEncode(existing['input']) != jsonEncode(payload)) {
      throw const ApiFailure(
        'An earlier creation is awaiting confirmation. Retry with the original details before starting another.',
      );
    }
    if (closed) throw ApiFailure.cancelled;
    final entry = existing.isNotEmpty
        ? existing
        : {'path': path, 'input': payload, 'id': const Uuid().v4()};
    pending[key] = entry;
    _journal['creations'] = pending;
    await saveJournal();
    final result = await mutate(path, {
      ...payload,
      'client_creation_id': entry['id'],
    });
    if (closed) throw ApiFailure.cancelled;
    final latest = object(_journal['creations']);
    latest.remove(key);
    _journal['creations'] = latest;
    await saveJournal();
    return result;
  }

  Future<Json> retryCreation(String key) async {
    await loadJournal();
    final entry = object(object(_journal['creations'])[key]);
    return create(key, entry['path'] as String, object(entry['input']));
  }

  Future<void> releaseRejectedCreation(String key, ApiFailure failure) async {
    if (failure.status != 400 && failure.status != 413) {
      throw const ApiFailure(
        'An uncertain creation must retain its original identity and payload.',
      );
    }
    await loadJournal();
    if (closed) throw ApiFailure.cancelled;
    final entries = object(_journal['creations']);
    entries.remove(key);
    _journal['creations'] = entries;
    await saveJournal();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (!foreground) {
      for (final token in _tokens.toList()) {
        token.cancel();
      }
    }
    if (!closed) notifyListeners();
  }

  @override
  void dispose() {
    closed = true;
    foreground = false;
    for (final token in _tokens.toList()) {
      token.cancel();
    }
    for (final callback in cleanup.toList()) {
      callback();
    }
    _journal = {};
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

class ResourceController extends ChangeNotifier {
  ResourceController(
    this.op,
    this.path, {
    this.query = const {},
    this.poll = false,
  }) {
    op.addListener(_lifecycle);
    op.cleanup.add(_clearSensitive);
    op.accessLost.add(_clearSensitive);
  }
  final Operations op;
  final String path;
  Json query;
  final bool poll;
  Json? detail;
  List<Json> items = [];
  int count = 0;
  String? next;
  ApiFailure? failure;
  bool loading = false, closed = false;
  int revision = 0, attempts = 0;
  CancelToken? _cancel;
  Timer? _timer;
  bool get pollingScheduled => _timer?.isActive ?? false;
  Future<void> refresh({bool append = false, bool list = false}) async {
    final version = ++revision;
    _cancel?.cancel();
    _timer?.cancel();
    final token = _cancel = CancelToken();
    loading = true;
    failure = null;
    _notify();
    try {
      if (list) {
        final page = await op.page(
          append ? next! : path,
          query: append ? {} : query,
          cancel: token,
        );
        if (version != revision || closed) return;
        items = append ? [...items, ...page.items] : page.items;
        count = page.count;
        next = page.next;
      } else {
        final data = await op.get(path, query: query, cancel: token);
        if (version != revision || closed) return;
        detail = data;
      }
      attempts = 0;
    } on Object catch (error) {
      if (version == revision && !closed) {
        final value = ApiFailure.from(error);
        if (value.code != 'cancelled') failure = value;
        if (value.status == 403 || value.status == 404) {
          detail = null;
          items = [];
          next = null;
        }
        attempts++;
      }
    } finally {
      if (version == revision && !closed) {
        loading = false;
        _notify();
        _schedule(list);
      }
    }
  }

  void _schedule(bool list) {
    if (!poll || closed || !op.foreground || op.closed) return;
    if (failure != null && !failure!.temporary) return;
    final active = list
        ? items.any(activeJob)
        : (detail != null && activeJob(detail!));
    if (!active && failure == null) return;
    final seconds = failure?.status == 429
        ? int.tryParse(failure?.retryAfter ?? '') ?? 30
        : [3, 6, 12, 20, 30][attempts.clamp(0, 4)];
    _timer = Timer(
      Duration(seconds: seconds.clamp(3, 120)),
      () => refresh(list: list),
    );
  }

  void _lifecycle() {
    if (!op.foreground) {
      _timer?.cancel();
      _cancel?.cancel();
    } else if (!closed) {
      refresh(list: detail == null);
    }
  }

  void _notify() {
    if (!closed) notifyListeners();
  }

  void _clearSensitive() {
    revision++;
    _cancel?.cancel();
    _timer?.cancel();
    items = [];
    detail = null;
    next = null;
    count = 0;
    loading = false;
    failure =
        op.accessFailure ??
        const ApiFailure(
          'This workspace was cleared because the authorized session or resource access changed.',
        );
    _notify();
  }

  @override
  void dispose() {
    closed = true;
    revision++;
    _cancel?.cancel();
    _timer?.cancel();
    op.removeListener(_lifecycle);
    op.cleanup.remove(_clearSensitive);
    op.accessLost.remove(_clearSensitive);
    items = [];
    detail = null;
    super.dispose();
  }
}
