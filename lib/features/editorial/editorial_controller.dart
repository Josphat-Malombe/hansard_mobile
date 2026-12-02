import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/errors/api_failure.dart';
import '../operations/domain.dart';
import '../operations/operations.dart';

const editorialRoot = 'editorial/';
const workingRoot = '${editorialRoot}working-transcripts/';

final editorialSessionProvider = Provider<EditorialSession?>((ref) {
  final op = ref.watch(operationsProvider);
  if (op == null) return null;
  final session = EditorialSession(op);
  ref.onDispose(session.dispose);
  return session;
});

class EditorialSession {
  EditorialSession(this.op) {
    op.cleanup.add(clearSensitive);
    op.accessLost.add(clearSensitive);
  }
  final Operations op;
  final Map<String, EditorialController> editors = {};
  final Map<String, WorkflowMutation> workflows = {};
  final Map<String, Future<Json>> recordingContexts = {};
  Future<Json> recordingContext(String id) =>
      recordingContexts.putIfAbsent(id, () async {
        final recording = await op.get('recordings/$id/');
        final proceeding = await op.get(
          'proceedings/${recording['proceeding']}/',
        );
        return {'recording': recording, 'proceeding': proceeding};
      });
  EditorialController editor(String id) =>
      editors.putIfAbsent(id, () => EditorialController(op, id));
  WorkflowMutation workflow(String path) =>
      workflows.putIfAbsent(path, WorkflowMutation.new);
  void clearSensitive() {
    recordingContexts.clear();
    for (final editor in editors.values) {
      editor.clearSensitive();
    }
    for (final action in workflows.values) {
      action.pending = null;
    }
  }

  void dispose() {
    for (final editor in editors.values) {
      editor.dispose();
    }
    for (final action in workflows.values) {
      action.pending = null;
    }
    editors.clear();
    workflows.clear();
    recordingContexts.clear();
    op.cleanup.remove(clearSensitive);
    op.accessLost.remove(clearSensitive);
  }
}

/// Python/backend spans count Unicode code points. Reject a caret inside a
/// surrogate pair instead of rounding it onto a different character.
int codePointOffset(String text, int utf16) {
  if (utf16 < 0 || utf16 > text.length) {
    throw RangeError.range(utf16, 0, text.length);
  }
  var units = 0, points = 0;
  for (final rune in text.runes) {
    if (units == utf16) return points;
    units += rune > 0xffff ? 2 : 1;
    if (units > utf16) {
      throw ArgumentError('Selection bisects a Unicode character.');
    }
    points++;
  }
  return points;
}

int utf16Offset(String text, int codePoints) {
  if (codePoints < 0) throw RangeError.value(codePoints);
  var units = 0, points = 0;
  for (final rune in text.runes) {
    if (points == codePoints) return units;
    units += rune > 0xffff ? 2 : 1;
    points++;
  }
  if (points != codePoints) throw RangeError.value(codePoints);
  return units;
}

String codePointSlice(String text, int start, int end) =>
    text.substring(utf16Offset(text, start), utf16Offset(text, end));

Json detached(Json value) => object(jsonDecode(jsonEncode(value)));

enum SaveState {
  unsaved,
  saving,
  saved,
  interrupted,
  conflict,
  failed,
  readOnly,
}

/// One immutable attempt. A retry always sends byte-equivalent JSON and the
/// original operation identity, including after a lost successful response.
class EditorialAttempt {
  EditorialAttempt(this.path, Json payload) : body = detached(payload);
  final String path;
  final Json body;
}

class EditorialController extends ChangeNotifier {
  EditorialController(
    this.op,
    this.id, {
    this.debounce = const Duration(milliseconds: 850),
  }) {
    op.cleanup.add(clearSensitive);
    op.accessLost.add(clearSensitive);
    op.addListener(_lifecycle);
    op.mutationDenied.add(_verifyReadAccess);
  }
  final Operations op;
  final String id;
  final Duration debounce;
  String get base => '$workingRoot$id/';
  Json? document;
  List<Json> blocks = [];
  List<Json> serverBlocks = [];
  bool conflictLoaded = false;
  final Map<String, String> drafts = {};
  final Map<String, String> originals = {};
  List<Json> speakers = [];
  String? suggestionRequestId;
  String? next;
  int count = 0, epoch = 0;
  ApiFailure? failure;
  SaveState state = SaveState.readOnly;
  bool loading = false, closed = false, revoked = false;
  EditorialAttempt? pending;
  Map<String, String> _sentText = {};
  Timer? _timer;
  Future<bool>? _sending;
  int get revision => document?['revision_number'] as int? ?? 0;
  bool get editable => !revoked && !op.closed && allows(document ?? {}, 'edit');
  bool get dirty => drafts.isNotEmpty || pending != null || _sending != null;
  bool get canChange =>
      editable &&
      state != SaveState.conflict &&
      pending == null &&
      _sending == null;
  String textFor(Json block) =>
      drafts[block['id']] ?? block['text'] as String? ?? '';

  Future<void> load({bool append = false}) async {
    if (closed ||
        revoked ||
        op.closed ||
        loading ||
        state == SaveState.conflict) {
      return;
    }
    loading = true;
    _notify();
    try {
      final data = await op.get(base);
      if (document != null &&
          data['revision_number'] != revision &&
          (dirty || append)) {
        state = SaveState.conflict;
        await inspectConflict();
        return;
      }
      final page = await op.page(append ? next! : '${base}blocks/');
      final checked = await op.get(base);
      if (closed || revoked) return;
      if (checked['revision_number'] != data['revision_number']) {
        state = SaveState.conflict;
        await inspectConflict();
        return;
      }
      document = data;
      blocks = append ? [...blocks, ...page.items] : page.items;
      count = page.count;
      next = page.next;
      if (op.access().has('editorial.view_workingspeaker')) {
        await refreshSpeakers();
      }
      failure = null;
      if (pending == null) {
        state = !editable
            ? SaveState.readOnly
            : drafts.isEmpty
            ? SaveState.saved
            : SaveState.unsaved;
      }
    } on Object catch (error) {
      if (!revoked) failure = ApiFailure.from(error);
    } finally {
      loading = false;
      _notify();
    }
  }

  void editText(String blockId, String text) {
    if (!editable) return;
    final block = blocks.where((b) => b['id'] == blockId).firstOrNull;
    if (block == null) return;
    originals.putIfAbsent(blockId, () => block['text'] as String? ?? '');
    drafts[blockId] = text;
    if (pending == null && _sending == null && state != SaveState.conflict) {
      state = SaveState.unsaved;
      _timer?.cancel();
      _timer = Timer(debounce, save);
    }
    _notify();
  }

  Future<bool> save() {
    _timer?.cancel();
    if (_sending != null) return _sending!;
    if (closed || revoked || state == SaveState.conflict) {
      return Future.value(false);
    }
    if (pending != null) {
      return Future.value(false); // explicit identical retry only
    }
    if (drafts.isEmpty) return Future.value(true);
    if (!editable) return Future.value(false);
    _sentText = Map.fromEntries(drafts.entries.take(50));
    pending = EditorialAttempt('${base}operations/', {
      'expected_revision': revision,
      'client_operation_id': const Uuid().v4(),
      'operations': [
        for (final entry in _sentText.entries)
          {
            'type': 'update_block',
            'block_id': entry.key,
            'changes': {'text': entry.value},
          },
      ],
    });
    return _start();
  }

  Future<bool> retry() => _sending ?? (pending == null ? save() : _start());

  Future<bool> _start() {
    final future = _send();
    _sending = future;
    return future.whenComplete(() {
      _sending = null;
      if (!closed &&
          editable &&
          pending == null &&
          drafts.isNotEmpty &&
          state != SaveState.conflict) {
        _timer = Timer(debounce, save);
      }
      _notify();
    });
  }

  Future<bool> _send() async {
    state = SaveState.saving;
    failure = null;
    _notify();
    final attempt = pending!;
    try {
      final result = await op.mutate(attempt.path, detached(attempt.body));
      if (closed || revoked || op.closed) return false;
      if (result['selected_block_ids'] != null) {
        suggestionRequestId = result['id'] as String?;
      }
      final returned =
          result['current_revision'] ??
          object(result['snapshot'])['revision_number'];
      if (returned is int) {
        document = {...?document, 'revision_number': returned};
      }
      for (final entry in _sentText.entries) {
        if (drafts[entry.key] == entry.value) {
          drafts.remove(entry.key);
          originals.remove(entry.key);
        }
        final index = blocks.indexWhere((b) => b['id'] == entry.key);
        if (index >= 0) blocks[index] = {...blocks[index], 'text': entry.value};
        if (drafts.containsKey(entry.key)) originals[entry.key] = entry.value;
      }
      pending = null;
      _sentText = {};
      state = drafts.isEmpty ? SaveState.saved : SaveState.unsaved;
      final ownRevision = object(result['operation'])['resulting_revision'];
      if (drafts.isNotEmpty &&
          returned is int &&
          ownRevision is int &&
          returned > ownRevision) {
        state = SaveState.conflict;
        await inspectConflict();
        return false;
      }
      // Refresh only the already loaded range. Local drafts are a separate overlay;
      // text controllers keep selection/focus through this refresh.
      try {
        await refreshLoaded();
      } on Object catch (error) {
        // A failed follow-up read cannot undo a confirmed save or turn it into
        // an uncertain write. Keep the acknowledged state and expose refresh.
        if (!revoked && !closed) failure = ApiFailure.from(error);
      }
      return !revoked && !closed && state != SaveState.conflict;
    } on Object catch (error) {
      if (closed || revoked || op.closed) return false;
      failure = ApiFailure.from(error);
      if (failure!.status == 409) {
        state = SaveState.conflict;
        await inspectConflict();
      } else {
        state = !editable
            ? SaveState.readOnly
            : failure!.temporary || failure!.code == 'cancelled'
            ? SaveState.interrupted
            : SaveState.failed;
      }
      return false;
    } finally {
      _notify();
    }
  }

  Future<void> refreshLoaded() async {
    final desired = blocks.length;
    final data = await op.get(base);
    var page = await op.page('${base}blocks/');
    final rows = [...page.items];
    while (rows.length < desired && page.next != null) {
      page = await op.page(page.next!);
      rows.addAll(page.items);
    }
    if (closed || revoked) return;
    final checked = await op.get(base);
    if (closed || revoked) return;
    if (checked['revision_number'] != data['revision_number'] ||
        (drafts.isNotEmpty && data['revision_number'] != revision)) {
      state = SaveState.conflict;
      await inspectConflict();
      return;
    }
    document = data;
    blocks = rows;
    next = page.next;
    count = page.count;
    if (op.access().has('editorial.view_workingspeaker')) {
      await refreshSpeakers();
    }
    state = !editable
        ? SaveState.readOnly
        : drafts.isEmpty
        ? SaveState.saved
        : SaveState.unsaved;
    _notify();
  }

  Future<void> refreshSpeakers() async {
    var page = await op.page('${base}speakers/');
    final rows = [...page.items];
    while (page.next != null) {
      page = await op.page(page.next!);
      rows.addAll(page.items);
    }
    if (!closed && !revoked) speakers = rows;
  }

  Future<void> inspectConflict() async {
    _timer?.cancel();
    conflictLoaded = false;
    try {
      final data = await op.get(base);
      var page = await op.page('${base}blocks/');
      final rows = [...page.items];
      while (page.next != null &&
          (rows.length < blocks.length ||
              drafts.keys.any((id) => !rows.any((b) => b['id'] == id)))) {
        page = await op.page(page.next!);
        rows.addAll(page.items);
      }
      if (closed || revoked) return;
      final checked = await op.get(base);
      if (closed || revoked) return;
      if (checked['revision_number'] != data['revision_number']) {
        failure = const ApiFailure(
          'The document is still changing. Reload the comparison before reconciling.',
        );
        return;
      }
      document = data;
      serverBlocks = rows;
      conflictLoaded = true;
      next = page.next;
      count = page.count;
    } on Object catch (error) {
      if (!revoked) failure = ApiFailure.from(error);
    }
    _notify();
  }

  /// Explicit per-block decisions only. Missing/deleted server blocks cannot be
  /// resurrected by a text overwrite. Structural conflicts must be re-entered.
  bool reconcile(Map<String, bool> keepMine) {
    if (state != SaveState.conflict || !conflictLoaded) {
      return false;
    }
    if (!editable && keepMine.values.any((keep) => keep)) return false;
    if (!drafts.keys.every(keepMine.containsKey)) return false;
    for (final id in drafts.keys.toList()) {
      final current = serverBlocks.where((b) => b['id'] == id).firstOrNull;
      if (keepMine[id] == true && current == null) return false;
      if (keepMine[id] != true) {
        drafts.remove(id);
        originals.remove(id);
      }
      if (current != null && keepMine[id] == true) {
        originals[id] = current['text'] as String? ?? '';
      }
    }
    blocks = serverBlocks;
    serverBlocks = [];
    conflictLoaded = false;
    pending = null;
    _sentText = {};
    state = !editable
        ? SaveState.readOnly
        : drafts.isEmpty
        ? SaveState.saved
        : SaveState.unsaved;
    _notify();
    return true;
  }

  /// A definite validation rejection has no server side effect. Keep text drafts
  /// while allowing the reporter to correct the rejected input.
  void releaseRejectedAttempt() {
    if (failure?.status != 400 && failure?.status != 413) return;
    pending = null;
    _sentText = {};
    state = drafts.isEmpty ? SaveState.saved : SaveState.unsaved;
    failure = null;
    _notify();
  }

  Future<bool> flush() async {
    if (_sending != null && !await _sending!) return false;
    while (drafts.isNotEmpty) {
      if (!await save()) return false;
    }
    return pending == null && !revoked && !op.closed;
  }

  Future<bool> operation(
    List<Json> operations, {
    String? path,
    Json body = const {},
  }) async {
    if (!await flush() || !editable || operations.length > 50) return false;
    final latest = await op.get(base);
    if (closed || revoked) return false;
    if (latest['revision_number'] != revision) {
      state = SaveState.conflict;
      await inspectConflict();
      _notify();
      return false;
    }
    document = latest;
    if (!editable) {
      state = SaveState.readOnly;
      _notify();
      return false;
    }
    pending = EditorialAttempt(path ?? '${base}operations/', {
      'expected_revision': revision,
      'client_operation_id': const Uuid().v4(),
      if (path == null) 'operations': operations,
      ...body,
    });
    return _start();
  }

  void _lifecycle() {
    if (!op.foreground) _timer?.cancel();
    if (op.foreground &&
        editable &&
        pending == null &&
        drafts.isNotEmpty &&
        state == SaveState.unsaved) {
      _timer?.cancel();
      _timer = Timer(debounce, save);
    }
  }

  Future<void> _verifyReadAccess() async {
    if (closed || revoked || op.closed || document == null) return;
    try {
      final fresh = await op.get(base);
      if (closed || revoked || op.closed) return;
      // This is an authorization check, not a rebase of unsaved edits.
      document = {
        ...?document,
        'permitted_actions': fresh['permitted_actions'],
        'status': fresh['status'],
      };
      if (!editable) state = SaveState.readOnly;
      _notify();
    } on ApiFailure {
      // A denied read invokes normal sensitive cleanup. A connection failure
      // cannot establish revocation and must preserve the authorized draft.
    }
  }

  void clearSensitive() {
    revoked = true;
    _timer?.cancel();
    document = null;
    blocks = [];
    serverBlocks = [];
    speakers = [];
    suggestionRequestId = null;
    conflictLoaded = false;
    drafts.clear();
    originals.clear();
    pending = null;
    _sentText = {};
    state = SaveState.readOnly;
    epoch++;
    _notify();
  }

  void _notify() {
    if (!closed) notifyListeners();
  }

  @override
  void dispose() {
    clearSensitive();
    closed = true;
    op.cleanup.remove(clearSensitive);
    op.accessLost.remove(clearSensitive);
    op.removeListener(_lifecycle);
    op.mutationDenied.remove(_verifyReadAccess);
    super.dispose();
  }
}

/// Workflow transitions never share transcript revision numbers. Dialogs retain
/// an attempt until confirmed; failed network calls require an explicit retry.
class WorkflowMutation {
  EditorialAttempt? pending;
  Future<Json> send(Operations op, String path, Json body) async {
    final candidate = detached(body);
    if (pending != null &&
        (pending!.path != path ||
            jsonEncode(pending!.body) != jsonEncode(candidate))) {
      throw const ApiFailure(
        'Retry the original pending action before changing its details.',
      );
    }
    pending ??= EditorialAttempt(path, candidate);
    try {
      final result = await op.mutate(pending!.path, detached(pending!.body));
      pending = null;
      return result;
    } on ApiFailure catch (e) {
      if ([400, 409, 413].contains(e.status)) pending = null;
      rethrow;
    }
  }
}
