import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';

/// Result of [DraftQueue.post]: either the server's reply, or "kept on the phone as a draft".
class DraftReply {
  /// True when there was no internet and the form was stored as a draft.
  final bool queued;

  /// The server's JSON reply (null when [queued]).
  final dynamic data;
  const DraftReply.sent(this.data) : queued = false;
  const DraftReply.draft()
      : queued = true,
        data = null;
}

/// One waiting form.
class DraftItem {
  final String id;
  final String owner;
  final String form; // e.g. 'Purchase', 'Voucher'
  final String summary; // e.g. 'Ravi Traders · ₹12,400'
  final String path;
  final Map<String, dynamic> body;
  final DateTime createdAt;
  final bool failed;
  final String error;

  DraftItem({
    required this.id,
    required this.owner,
    required this.form,
    required this.summary,
    required this.path,
    required this.body,
    required this.createdAt,
    this.failed = false,
    this.error = '',
  });

  factory DraftItem.fromJson(Map<String, dynamic> j) => DraftItem(
        id: (j['id'] ?? '').toString(),
        owner: (j['owner'] ?? '').toString(),
        form: (j['form'] ?? '').toString(),
        summary: (j['summary'] ?? '').toString(),
        path: (j['path'] ?? '').toString(),
        body: Map<String, dynamic>.from((j['body'] as Map?) ?? const {}),
        createdAt: DateTime.tryParse((j['createdAt'] ?? '').toString()) ?? DateTime.now(),
        failed: j['failed'] == true,
        error: (j['error'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'owner': owner,
        'form': form,
        'summary': summary,
        'path': path,
        'body': body,
        'createdAt': createdAt.toIso8601String(),
        'failed': failed,
        'error': error,
      };

  DraftItem copyWith({bool? failed, String? error}) => DraftItem(
        id: id,
        owner: owner,
        form: form,
        summary: summary,
        path: path,
        body: body,
        createdAt: createdAt,
        failed: failed ?? this.failed,
        error: error ?? this.error,
      );
}

/// Draft-on-no-internet for any "create" form.
///
/// A form calls [DraftQueue.post] instead of [ApiClient.post]. With internet it behaves
/// exactly the same. Without internet the request is kept on the phone (shared_preferences,
/// so it also works for Flutter web) and is sent automatically later: when the app opens,
/// when it comes back to the foreground, every 30 seconds, or on "Send now".
///
/// A draft the server REFUSES (validation error, e.g. 400/403/404/409/422) is marked
/// `failed` with the server's message and is never retried by itself; the user can look at
/// it on the Drafts screen and discard it. Network errors, 5xx, 401, 408 and 429 keep the
/// draft waiting.
class DraftQueue {
  static const _key = 'draft_queue_v1';
  static const _sendTimeout = Duration(seconds: 25);

  /// Drafts of the current user that still wait to be sent.
  static final ValueNotifier<int> pending = ValueNotifier<int>(0);

  /// Drafts of the current user that the server refused.
  static final ValueNotifier<int> failed = ValueNotifier<int>(0);

  /// Bumped after every sync that delivered something, so open lists can reload.
  static final ValueNotifier<int> delivered = ValueNotifier<int>(0);

  static String? _owner;
  static bool _syncing = false;
  static Timer? _timer;

  // ── who is logged in ──────────────────────────────────────────
  static void setOwner(String? id) {
    _owner = (id == null || id.isEmpty) ? null : id;
    refreshCounts();
    if (_owner == null) {
      _timer?.cancel();
      _timer = null;
    } else {
      _startTimer();
      // Try straight away (e.g. app just started with drafts left from last time).
      unawaited(syncAll());
    }
  }

  static void _startTimer() {
    _timer ??= Timer.periodic(const Duration(seconds: 30), (_) {
      if (pending.value > 0) unawaited(syncAll());
    });
  }

  /// Call from a lifecycle observer when the app returns to the foreground.
  static void onResume() {
    if (_owner != null && pending.value > 0) unawaited(syncAll());
  }

  // ── storage ───────────────────────────────────────────────────
  static Future<List<DraftItem>> _loadAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return [];
      final list = jsonDecode(raw);
      if (list is! List) return [];
      return list
          .whereType<Map>()
          .map((m) => DraftItem.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _saveAll(List<DraftItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(items.map((e) => e.toJson()).toList()));
    _updateCounts(items);
  }

  static void _updateCounts(List<DraftItem> all) {
    final mine = all.where((x) => x.owner == _owner).toList();
    pending.value = _owner == null ? 0 : mine.where((x) => !x.failed).length;
    failed.value = _owner == null ? 0 : mine.where((x) => x.failed).length;
  }

  static Future<void> refreshCounts() async => _updateCounts(await _loadAll());

  // Every change goes through here: read -> change -> write, one at a time, so a draft
  // saved while a sync is running can never be overwritten by the sync.
  static Future<void> _lock = Future.value();
  static Future<void> _update(void Function(List<DraftItem> all) change) {
    final run = _lock.then((_) async {
      final all = await _loadAll();
      change(all);
      await _saveAll(all);
    });
    _lock = run.catchError((_) {});
    return run;
  }

  /// Drafts of the logged-in user, oldest first.
  static Future<List<DraftItem>> list() async {
    final all = await _loadAll();
    final mine = all.where((x) => x.owner == _owner).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return mine;
  }

  // ── errors ────────────────────────────────────────────────────
  /// True when [e] means "could not reach the server" (no internet, timeout, DNS ...).
  static bool isNetworkError(Object e) {
    if (e is ApiException) return false;
    if (e is FormatException || e is TypeError || e is StateError) return false;
    return true; // SocketException, ClientException, TimeoutException, HandshakeException ...
  }

  /// True when the server answered but the answer means "try again later".
  static bool _isTemporary(ApiException e) {
    final c = e.statusCode ?? 0;
    return c >= 500 || c == 401 || c == 408 || c == 429;
  }

  // ── public API ────────────────────────────────────────────────
  /// POSTs [body] to [path]. With no internet the form is kept as a draft and
  /// `DraftReply.queued` is true. Server errors are thrown as usual.
  ///
  /// Pass [allowDraft] false for a save that must not wait (it needs the server's answer
  /// to finish its own job); it then behaves exactly like [ApiClient.post].
  ///
  /// [form] is the label on the Drafts screen ('Purchase'); [summary] is one line that
  /// identifies the entry ('Ravi Traders · ₹12,400').
  static Future<DraftReply> post({
    required String form,
    required String summary,
    required String path,
    required Map<String, dynamic> body,
    bool allowDraft = true,
  }) async {
    // Same id for the first try and every retry, so the server can spot a repeat.
    final id = '${_owner ?? ''}-${DateTime.now().microsecondsSinceEpoch}';
    try {
      final res = await ApiClient.post(path, body,
          timeout: allowDraft ? _sendTimeout : null, idempotencyKey: id);
      return DraftReply.sent(res);
    } catch (e) {
      if (!allowDraft || !isNetworkError(e) || _owner == null) rethrow;
      final item = DraftItem(
        id: id,
        owner: _owner!,
        form: form,
        summary: summary,
        path: path,
        body: body,
        createdAt: DateTime.now(),
      );
      await _update((all) => all.add(item));
      return const DraftReply.draft();
    }
  }

  /// Sends every waiting draft of the current user. Returns how many were delivered.
  static Future<int> syncAll() async {
    if (_syncing || _owner == null) return 0;
    _syncing = true;
    var sent = 0;
    try {
      final mine = (await _loadAll())
          .where((x) => x.owner == _owner && !x.failed)
          .toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      for (final d in mine) {
        try {
          await ApiClient.post(d.path, d.body,
              timeout: _sendTimeout, idempotencyKey: d.id);
          await _update((all) => all.removeWhere((x) => x.id == d.id));
          sent++;
        } on ApiException catch (e) {
          if (_isTemporary(e)) break; // server down / logged out: try again later
          await _markFailed(d.id, e.message);
        } catch (e) {
          if (isNetworkError(e)) break; // still no internet
          await _markFailed(d.id, e.toString());
        }
      }
      if (sent > 0) delivered.value++;
    } finally {
      _syncing = false;
    }
    return sent;
  }

  static Future<void> _markFailed(String id, String message) => _update((all) {
        final i = all.indexWhere((x) => x.id == id);
        if (i >= 0) all[i] = all[i].copyWith(failed: true, error: message);
      });

  /// Removes one draft (used for "Discard").
  static Future<void> discard(String id) =>
      _update((all) => all.removeWhere((x) => x.id == id));

  /// Puts a refused draft back in the waiting line (used for "Retry").
  static Future<void> retry(String id) => _update((all) {
        final i = all.indexWhere((x) => x.id == id);
        if (i >= 0) all[i] = all[i].copyWith(failed: false, error: '');
      });
}

/// Hooks the app lifecycle to the queue (call once from the root widget's state).
class DraftLifecycle with WidgetsBindingObserver {
  DraftLifecycle() {
    WidgetsBinding.instance.addObserver(this);
  }

  void dispose() => WidgetsBinding.instance.removeObserver(this);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) DraftQueue.onResume();
  }
}