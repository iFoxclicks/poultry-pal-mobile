import 'dart:async';

import 'package:flutter/material.dart';

import '../services/offline_queue.dart';

/// Shown on the driver home while entries are waiting to be sent. Syncs on start, on app resume
/// and every minute; "Sync now" does it on demand.
class OfflineSyncBanner extends StatefulWidget {
  const OfflineSyncBanner({super.key});

  @override
  State<OfflineSyncBanner> createState() => _OfflineSyncBannerState();
}

class _OfflineSyncBannerState extends State<OfflineSyncBanner> with WidgetsBindingObserver {
  Timer? _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    OfflineQueue.refreshCounts().then((_) => _sync(silent: true));
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => _sync(silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sync(silent: true);
  }

  Future<void> _sync({bool silent = false}) async {
    if (_busy || OfflineQueue.pending.value == 0) return;
    setState(() => _busy = true);
    final sent = await OfflineQueue.syncAll();
    if (!mounted) return;
    setState(() => _busy = false);
    if (!silent || sent > 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(sent > 0
            ? '$sent offline entr${sent == 1 ? 'y' : 'ies'} sent'
            : 'Still no network. Entries are safe on this phone.'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: OfflineQueue.pending,
      builder: (context, pending, _) => ValueListenableBuilder<int>(
        valueListenable: OfflineQueue.failed,
        builder: (context, failed, _) {
          if (pending == 0 && failed == 0) return const SizedBox.shrink();
          return Material(
            color: failed > 0 ? Colors.red.shade50 : Colors.orange.shade50,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(children: [
                  Icon(failed > 0 ? Icons.error_outline : Icons.cloud_off_outlined, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      [
                        if (pending > 0) '$pending entr${pending == 1 ? 'y' : 'ies'} waiting to send',
                        if (failed > 0) '$failed rejected by the server',
                      ].join(' · '),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (pending > 0)
                    TextButton(
                      onPressed: _busy ? null : () => _sync(),
                      child: Text(_busy ? 'Sending…' : 'Sync now'),
                    ),
                  if (failed > 0)
                    TextButton(onPressed: OfflineQueue.discardFailed, child: const Text('Discard')),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}
