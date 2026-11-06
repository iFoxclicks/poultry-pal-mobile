import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../services/api_client.dart';
import '../services/driver_expense_service.dart';
import '../theme.dart';

const int kMaxReceipts = 10;

/// Receipt photos chosen on the driver's expense form: the ones already saved on the
/// server (when editing) and the new ones picked in this session.
class ReceiptController extends ChangeNotifier {
  /// Ids of receipts already saved for this expense (editing).
  final List<String> existingIds;
  final Set<String> removedIds = {};
  final List<Uint8List> newPhotos = [];

  ReceiptController({List<String> existingIds = const []}) : existingIds = List.of(existingIds);

  List<String> get keptIds => existingIds.where((i) => !removedIds.contains(i)).toList();
  int get total => keptIds.length + newPhotos.length;
  bool get canAddMore => total < kMaxReceipts;

  List<String> get newBase64 => [for (final b in newPhotos) base64Encode(b)];

  void add(Uint8List b) {
    if (!canAddMore) return;
    newPhotos.add(b);
    notifyListeners();
  }

  void removeNew(int i) {
    newPhotos.removeAt(i);
    notifyListeners();
  }

  void removeSaved(String id) {
    removedIds.add(id);
    notifyListeners();
  }
}

/// Full-screen viewer for the receipt photos of one driver expense
/// (swipe between photos, pinch to zoom).
Future<void> showReceiptViewer(
  BuildContext context,
  String expenseId,
  List<String> receiptIds, {
  String title = 'Receipt',
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.all(12),
      clipBehavior: Clip.antiAlias,
      child: _ReceiptViewer(expenseId: expenseId, receiptIds: receiptIds, title: title),
    ),
  );
}

class _ReceiptViewer extends StatefulWidget {
  final String expenseId;
  final List<String> receiptIds;
  final String title;
  const _ReceiptViewer({required this.expenseId, required this.receiptIds, required this.title});

  @override
  State<_ReceiptViewer> createState() => _ReceiptViewerState();
}

class _ReceiptViewerState extends State<_ReceiptViewer> {
  final _page = PageController();
  final Map<int, Future<Uint8List>> _cache = {};
  int _index = 0;

  Future<Uint8List> _photo(int i) => _cache.putIfAbsent(
        i,
        () => DriverExpenseService.loadReceipt(widget.expenseId,
            receiptId: widget.receiptIds.isEmpty ? null : widget.receiptIds[i]),
      );

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  Widget _pageFor(int i) {
    return FutureBuilder<Uint8List>(
      future: _photo(i),
      builder: (context, snap) {
        if (snap.hasError) {
          final e = snap.error;
          return Center(
              child: Text(e is ApiException ? e.message : 'Could not load this photo',
                  textAlign: TextAlign.center));
        }
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        return InteractiveViewer(
          minScale: 0.8,
          maxScale: 5,
          child: Image.memory(snap.data!, fit: BoxFit.contain),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.receiptIds.isEmpty ? 1 : widget.receiptIds.length;
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.75,
      child: Column(
        children: [
          ListTile(
            title: Text(count > 1 ? '${widget.title} (${_index + 1}/$count)' : widget.title,
                maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: PageView.builder(
              controller: _page,
              itemCount: count,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (_, i) => _pageFor(i),
            ),
          ),
          if (count > 1)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < count; i++)
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == _index ? AppColors.primary : AppColors.border,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// "Receipt photos" card for the driver's expense form: take photos or pick several from
/// the gallery in one go, preview them, remove any.
class ReceiptPickerCard extends StatelessWidget {
  final ReceiptController controller;

  /// Set when editing an expense (used to open the receipts already saved).
  final String? expenseId;
  const ReceiptPickerCard({super.key, required this.controller, this.expenseId});

  void _toast(BuildContext context, String m) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
    }
  }

  Future<void> _addBytes(BuildContext context, List<XFile> files) async {
    var skipped = 0;
    for (final x in files) {
      if (!controller.canAddMore) {
        _toast(context, 'You can attach up to $kMaxReceipts photos.');
        break;
      }
      final bytes = await x.readAsBytes();
      if (bytes.length > 2 * 1024 * 1024) {
        skipped++;
        continue;
      }
      controller.add(bytes);
    }
    if (skipped > 0) _toast(context, '$skipped photo(s) were too large and were skipped.');
  }

  Future<void> _camera(BuildContext context) async {
    try {
      // maxWidth / imageQuality shrink each photo to a few hundred KB before upload.
      final x = await ImagePicker()
          .pickImage(source: ImageSource.camera, maxWidth: 1280, maxHeight: 1280, imageQuality: 72);
      if (x == null || !context.mounted) return;
      await _addBytes(context, [x]);
    } catch (_) {
      _toast(context, 'Could not open the camera');
    }
  }

  Future<void> _gallery(BuildContext context) async {
    try {
      final xs = await ImagePicker()
          .pickMultiImage(maxWidth: 1280, maxHeight: 1280, imageQuality: 72);
      if (xs.isEmpty || !context.mounted) return;
      await _addBytes(context, xs);
    } catch (_) {
      _toast(context, 'Could not open the gallery');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final saved = controller.keptIds;
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Expanded(
                  child: Text('Receipt photos (optional)',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                ),
                if (controller.total > 0)
                  Text('${controller.total}/$kMaxReceipts',
                      style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
              ]),
              const SizedBox(height: 4),
              const Text(
                  'Add one or more photos of the bill / receipt so the accountant can check the expense.',
                  style: TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
              const SizedBox(height: 12),
              if (saved.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < saved.length; i++)
                        InputChip(
                          avatar: const Icon(Icons.attach_file_rounded, size: 16),
                          label: Text('Saved photo ${i + 1}'),
                          onPressed: expenseId == null
                              ? null
                              : () => showReceiptViewer(context, expenseId!, controller.keptIds,
                                  title: 'Receipt'),
                          onDeleted: () => controller.removeSaved(saved[i]),
                        ),
                    ],
                  ),
                ),
              if (controller.newPhotos.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < controller.newPhotos.length; i++)
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                              child: Image.memory(controller.newPhotos[i],
                                  width: 84, height: 84, fit: BoxFit.cover),
                            ),
                            Positioned(
                              right: -6,
                              top: -6,
                              child: InkWell(
                                onTap: () => controller.removeNew(i),
                                child: Container(
                                  padding: const EdgeInsets.all(3),
                                  decoration: const BoxDecoration(
                                      color: AppColors.danger, shape: BoxShape.circle),
                                  child: const Icon(Icons.close_rounded,
                                      size: 14, color: Colors.white),
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: controller.canAddMore ? () => _camera(context) : null,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Take photo'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: controller.canAddMore ? () => _gallery(context) : null,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Gallery'),
                  ),
                ),
              ]),
            ],
          ),
        );
      },
    );
  }
}
