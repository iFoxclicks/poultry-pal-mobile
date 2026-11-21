import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/draft_queue.dart';
import '../../theme.dart';

/// Forms that were saved without internet. They are sent automatically; this screen lets
/// the user see what is waiting, send now, retry a refused one, or discard it.
class DraftsScreen extends StatefulWidget {
  const DraftsScreen({super.key});

  @override
  State<DraftsScreen> createState() => _DraftsScreenState();
}

class _DraftsScreenState extends State<DraftsScreen> {
  List<DraftItem> _items = [];
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    DraftQueue.pending.addListener(_load);
    DraftQueue.failed.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    DraftQueue.pending.removeListener(_load);
    DraftQueue.failed.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final list = await DraftQueue.list();
    if (!mounted) return;
    setState(() {
      _items = list;
      _loading = false;
    });
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _sendAll() async {
    setState(() => _busy = true);
    final sent = await DraftQueue.syncAll();
    if (!mounted) return;
    setState(() => _busy = false);
    _toast(sent > 0
        ? '$sent draft${sent == 1 ? '' : 's'} sent'
        : 'Nothing sent. Check your internet and try again.');
    _load();
  }

  Future<void> _discard(DraftItem d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard draft?'),
        content: Text('${d.form}: ${d.summary}\n\nThis entry will be deleted from the phone '
            'and will NOT be saved.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await DraftQueue.discard(d.id);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _items.where((x) => !x.failed).length;
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(title: const Text('Drafts')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'No drafts.\nForms saved without internet appear here until they are sent.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    if (waiting > 0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: FilledButton.icon(
                          onPressed: _busy ? null : _sendAll,
                          icon: const Icon(Icons.cloud_upload_outlined),
                          label: Text(_busy ? 'Sending…' : 'Send all now ($waiting)'),
                        ),
                      ),
                    for (final d in _items)
                      Card(
                        child: ListTile(
                          leading: Icon(
                            d.failed ? Icons.error_outline : Icons.schedule_rounded,
                            color: d.failed ? Colors.red : Colors.orange.shade800,
                          ),
                          title: Text('${d.form}${d.summary.isEmpty ? '' : ' · ${d.summary}'}'),
                          subtitle: Text(
                            d.failed
                                ? 'Rejected: ${d.error}'
                                : 'Waiting for internet · saved ${DateFormat('dd MMM, hh:mm a').format(d.createdAt)}',
                          ),
                          isThreeLine: d.failed,
                          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                            if (d.failed)
                              IconButton(
                                tooltip: 'Retry',
                                icon: const Icon(Icons.refresh_rounded),
                                onPressed: () async {
                                  await DraftQueue.retry(d.id);
                                  _sendAll();
                                },
                              ),
                            IconButton(
                              tooltip: 'Discard',
                              icon: const Icon(Icons.delete_outline_rounded),
                              onPressed: () => _discard(d),
                            ),
                          ]),
                        ),
                      ),
                  ],
                ),
    );
  }
}