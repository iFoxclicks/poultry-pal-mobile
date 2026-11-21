import 'package:flutter/material.dart';

import '../services/draft_queue.dart';

/// Thin bar shown above every screen while forms saved without internet are waiting
/// (or were refused by the server). Hidden when there is nothing to show.
class DraftSyncBanner extends StatefulWidget {
  /// Opens the Drafts screen.
  final VoidCallback onView;

  /// Shows a message (the app's root ScaffoldMessenger, because this bar sits above the
  /// Navigator and has no Scaffold of its own).
  final void Function(String message) onMessage;

  const DraftSyncBanner({super.key, required this.onView, required this.onMessage});

  @override
  State<DraftSyncBanner> createState() => _DraftSyncBannerState();
}

class _DraftSyncBannerState extends State<DraftSyncBanner> {
  bool _busy = false;

  Future<void> _sendNow() async {
    if (_busy) return;
    setState(() => _busy = true);
    final sent = await DraftQueue.syncAll();
    if (!mounted) return;
    setState(() => _busy = false);
    widget.onMessage(sent > 0
        ? '$sent draft${sent == 1 ? '' : 's'} sent'
        : 'Still no internet. Your drafts are safe on this phone.');
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: DraftQueue.pending,
      builder: (context, pending, _) => ValueListenableBuilder<int>(
        valueListenable: DraftQueue.failed,
        builder: (context, failed, _) {
          if (pending == 0 && failed == 0) return const SizedBox.shrink();
          final hasFailed = failed > 0;
          return Material(
            color: hasFailed ? Colors.red.shade50 : Colors.orange.shade50,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Row(children: [
                  Icon(hasFailed ? Icons.error_outline : Icons.cloud_off_outlined,
                      size: 20, color: Colors.black87),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      [
                        if (pending > 0)
                          '$pending draft${pending == 1 ? '' : 's'} waiting for internet',
                        if (failed > 0) '$failed rejected',
                      ].join(' · '),
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600, color: Colors.black87),
                    ),
                  ),
                  if (pending > 0)
                    TextButton(
                      onPressed: _busy ? null : _sendNow,
                      child: Text(_busy ? 'Sending…' : 'Send now'),
                    ),
                  TextButton(onPressed: widget.onView, child: const Text('View')),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Puts the [DraftSyncBanner] above the whole app. While the bar is visible it covers the
/// status bar, so the screens below it drop their own top padding.
class DraftShell extends StatelessWidget {
  final Widget child;
  final VoidCallback onView;
  final void Function(String message) onMessage;

  const DraftShell({
    super.key,
    required this.child,
    required this.onView,
    required this.onMessage,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: DraftQueue.pending,
      builder: (context, pending, _) => ValueListenableBuilder<int>(
        valueListenable: DraftQueue.failed,
        builder: (context, failed, _) {
          final showing = pending > 0 || failed > 0;
          return Column(children: [
            DraftSyncBanner(onView: onView, onMessage: onMessage),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: showing,
                child: child,
              ),
            ),
          ]);
        },
      ),
    );
  }
}