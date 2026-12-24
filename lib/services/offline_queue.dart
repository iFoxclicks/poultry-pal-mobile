import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'driver_purchase_service.dart';
import 'driver_sale_service.dart';
import 'driver_slip_service.dart';
import 'offline_store.dart';

/// Driver entries typed while there is no network. They are kept on the phone and sent
/// automatically later (app start, app resume, every minute, or "Sync now").
///
/// Only NEW entries are queued (kind 'purchase' | 'sale'); edits need the network.
/// An entry rejected by the server (validation error) is kept as `failed` with the message
/// so it never retries forever; the driver can discard it.
class OfflineQueue {
  static const _file = 'offline_queue';
  static final ValueNotifier<int> pending = ValueNotifier<int>(0);
  static final ValueNotifier<int> failed = ValueNotifier<int>(0);
  static bool _syncing = false;

  static String? _owner;

  /// Entries belong to the driver who typed them. Entries queued before this
  /// was added have no owner and go to whoever is logged in.
  static void setOwner(String? id) {
    _owner = id;
    unawaited(refreshCounts());
  }

  static bool _mine(Map<String, dynamic> x) =>
      _owner != null && (x['owner'] == null || x['owner'] == _owner);

  // One read-modify-write at a time, so a sync never overwrites a new entry.
  static Future<void> _tail = Future<void>.value();

  static Future<void> _change(void Function(List<Map<String, dynamic>>) edit) {
    final next = _tail.then((_) async {
      final items = await _load();
      edit(items);
      await _save(items);
    });
    _tail = next.catchError((_) {});
    return next;
  }

  static Future<void> _persist(Map<String, dynamic> it) => _change((items) {
        final i = items.indexWhere((x) => x['id'] == it['id']);
        if (i >= 0) items[i] = it;
      });

  static Future<List<Map<String, dynamic>>> _load() async {
    final raw = await OfflineStore.read(_file);
    return raw is List ? raw.whereType<Map<String, dynamic>>().toList() : <Map<String, dynamic>>[];
  }

  static Future<void> _save(List<Map<String, dynamic>> items) async {
    await OfflineStore.write(_file, items);
    pending.value = items.where((x) => _mine(x) && x['failed'] != true).length;
    failed.value = items.where((x) => _mine(x) && x['failed'] == true).length;
  }

  /// Call once when the driver home opens so the banner shows what is waiting.
  static Future<void> refreshCounts() => _change((_) {});

  /// True when [e] means "no network" (as opposed to the server refusing the entry).
  static bool isOffline(Object e) => e is! ApiException || e.temporary;

  /// One id per entry: used for the first try and every retry.
  static String newKey() => 'drv-${DateTime.now().microsecondsSinceEpoch}';

  static Future<void> enqueue({
    required String key,
    required String kind,
    required Map<String, dynamic> body,
    List<Uint8List> slips = const [],
    Map<String, Uint8List> odometers = const {},
    Map<int, List<Uint8List>> itemSlips = const {},
  }) async {
    final entry = <String, dynamic>{
      'owner': _owner,
      'id': key,
      'kind': kind,
      'body': body,
      'slips': [for (final s in slips) base64Encode(s)],
      'odo': {for (final e in odometers.entries) e.key: base64Encode(e.value)},
      'itemSlips': {
        for (final e in itemSlips.entries)
          e.key.toString(): [for (final s in e.value) base64Encode(s)]
      },
      'createdAt': DateTime.now().toIso8601String(),
    };
    await _change((items) => items.add(entry));
  }

  /// Sends everything that is waiting. Returns how many entries were delivered.
  static Future<int> syncAll() async {
    if (_syncing) return 0;
    _syncing = true;
    var sent = 0;
    try {
      final items = await _load();
      final owner = _owner;
      for (final it in items) {
        if (_owner != owner) break; // another user logged in meanwhile
        if (!_mine(it) || it['failed'] == true) continue;
        final kind = it['kind'] as String;
        final body = Map<String, dynamic>.from(it['body'] as Map);
        try {
          // Step 1: the entry itself (skipped when an earlier attempt already created it).
          var serverId = (it['serverId'] ?? '').toString();
          if (serverId.isEmpty) {
            serverId = kind == 'purchase'
                ? await DriverPurchaseService.submit(body, key: it['id'].toString())
                : await DriverSaleService.submit(body, key: it['id'].toString());
            it['serverId'] = serverId;
            await _persist(it);
          }
          // Step 2: photos (each removed from the queue once uploaded).
          final slips = (it['slips'] as List).cast<String>();
          while (slips.isNotEmpty && serverId.isNotEmpty) {
            await DriverSlipService.upload(kind, serverId, base64Decode(slips.first));
            slips.removeAt(0);
            await _persist(it);
          }
          // Step 2b: item-specific slips
          final itemSlipsMap = Map<String, dynamic>.from(it['itemSlips'] as Map? ?? {});
          for (final itemIndex in itemSlipsMap.keys.toList()) {
            final itemSlipList = (itemSlipsMap[itemIndex] as List).cast<String>();
            while (itemSlipList.isNotEmpty && serverId.isNotEmpty) {
              final id = await DriverSlipService.upload(kind, serverId, base64Decode(itemSlipList.first), label: 'item_slip');
              // Record the photo's id at once, so a dropped network can't lose it.
              final idx = int.tryParse(itemIndex) ?? 0;
              final itemsList = body['items'] as List? ?? [];
              if (idx < itemsList.length) {
                final itemMap = Map<String, dynamic>.from(itemsList[idx] as Map);
                itemMap['slipIds'] = [...?(itemMap['slipIds'] as List?), id];
                itemsList[idx] = itemMap;
                it['body'] = body;
              }
              itemSlipList.removeAt(0);
              it['itemSlips'] = itemSlipsMap;
              await _persist(it);
            }
            if (itemSlipList.isEmpty) {
              itemSlipsMap.remove(itemIndex);
              it['itemSlips'] = itemSlipsMap;
              await _persist(it);
            }
          }
          // Step 2c: link the uploaded item photos to their items on the server.
          final hasItemSlipIds = (body['items'] as List? ?? const [])
              .any((x) => x is Map && x['slipIds'] is List && (x['slipIds'] as List).isNotEmpty);
          if (hasItemSlipIds && it['slipsLinked'] != true && serverId.isNotEmpty) {
            if (kind == 'purchase') {
              await DriverPurchaseService.update(serverId, body);
            } else {
              await DriverSaleService.update(serverId, body);
            }
            it['slipsLinked'] = true;
            await _persist(it);
          }
          final odo = Map<String, dynamic>.from(it['odo'] as Map);
          for (final label in odo.keys.toList()) {
            if (serverId.isNotEmpty) {
              await DriverSlipService.upload(kind, serverId, base64Decode(odo[label] as String),
                  label: label);
            }
            odo.remove(label);
            it['odo'] = odo;
            await _persist(it);
          }
          await _change((all) => all.removeWhere((x) => x['id'] == it['id']));
          sent++;
        } catch (e) {
          // No network or login expired: stop and try again later.
          if (isOffline(e) || (e is ApiException && e.statusCode == 401)) break;
          // Server fault: keep this entry waiting and carry on with the rest.
          if (e is ApiException && (e.statusCode ?? 0) >= 500) continue;
          it['failed'] = true;
          it['error'] = e.toString();
          await _persist(it);
        }
      }
    } finally {
      _syncing = false;
    }
    return sent;
  }

  /// Removes entries the server refused.
  static Future<void> discardFailed() => _change(
      (items) => items.removeWhere((x) => _mine(x) && x['failed'] == true));
}
