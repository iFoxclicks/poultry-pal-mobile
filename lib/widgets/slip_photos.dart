import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/api_client.dart';
import 'package:image/image.dart' as img;
import '../services/driver_slip_service.dart';
import '../theme.dart';

/// Camera-only (no gallery) picker for weight slip photos. Photos stay in [photos] until the
/// entry is saved; the screen then uploads them with [uploadSlips].
class SlipPhotoPicker extends StatefulWidget {
  final List<Uint8List> photos;
  final int existingCount; // photos already saved on the entry (edit mode)
  final int max;
  final String? label; // Optional label to display
  const SlipPhotoPicker({super.key, required this.photos, this.existingCount = 0, this.max = 4, this.label});

  @override
  State<SlipPhotoPicker> createState() => _SlipPhotoPickerState();
}

class _SlipPhotoPickerState extends State<SlipPhotoPicker> {
  Future<void> _add() async {
    try {
      final f = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 1280,
        imageQuality: 70,
      );
      if (f == null) return;
      final bytes = await f.readAsBytes();
      if (!mounted) return;
      setState(() => widget.photos.add(bytes));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Could not open the camera')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.existingCount + widget.photos.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (widget.label != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(widget.label!,
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
        ),
      if (widget.existingCount > 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text('${widget.existingCount} photo(s) already saved',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
        ),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (var i = 0; i < widget.photos.length; i++)
          Stack(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(widget.photos[i], width: 84, height: 84, fit: BoxFit.cover),
            ),
            Positioned(
              right: 0,
              top: 0,
              child: GestureDetector(
                onTap: () => setState(() => widget.photos.removeAt(i)),
                child: const CircleAvatar(
                    radius: 11,
                    backgroundColor: Colors.black54,
                    child: Icon(Icons.close, size: 14, color: Colors.white)),
              ),
            ),
          ]),
        if (total < widget.max)
          InkWell(
            onTap: _add,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.textSecondary.withOpacity(0.4)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.photo_camera_outlined),
                SizedBox(height: 4),
                Text('Add photo', style: TextStyle(fontSize: 11.5)),
              ]),
            ),
          ),
      ]),
    ]);
  }
}

/// Uploads every picked photo to a saved entry. Returns how many failed (so the caller can warn).
Future<int> uploadSlips(String kind, String draftId, List<Uint8List> photos) async {
  var failed = 0;
  for (final p in photos) {
    try {
      await DriverSlipService.upload(kind, draftId, p);
    } catch (_) {
      failed++;
    }
  }
  return failed;
}

/// Reason the last slip upload failed (shown to the driver so a failure is not a mystery).
String lastSlipUploadError = '';

/// Makes any picked photo (PNG / HEIC / huge browser files) a small JPEG the server accepts.
Uint8List normalizeSlipJpeg(Uint8List bytes) {
  try {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return bytes;
    final resized = decoded.width > 1280 ? img.copyResize(decoded, width: 1280) : decoded;
    return Uint8List.fromList(img.encodeJpg(resized, quality: 70));
  } catch (_) {
    return bytes;
  }
}

/// Uploads every picked photo to a saved entry and returns the list of slip IDs.
Future<List<String>> uploadSlipsWithIds(String kind, String draftId, List<Uint8List> photos) async {
  final ids = <String>[];
  for (final p in photos) {
    try {
      final id = await DriverSlipService.upload(kind, draftId, p, label: 'item_slip');
      if (id.isNotEmpty) ids.add(id);
    } catch (e) {
      lastSlipUploadError = slipErr(e);
    }
  }
  return ids;
}

String slipErr(Object e) => e is ApiException ? e.message : 'Could not load photo';

/// One camera photo (odometer) with a thumbnail preview. A newly taken photo is shown right
/// away; on an entry that is being edited, the saved photo ([savedId]) is loaded and shown.
/// Tap the preview to view it full screen.
class OdometerPhotoTile extends StatefulWidget {
  final String label;
  final bool hasSaved;
  final String savedId;
  final ValueChanged<Uint8List?> onChanged;
  const OdometerPhotoTile(
      {super.key,
      required this.label,
      required this.onChanged,
      this.hasSaved = false,
      this.savedId = ''});

  @override
  State<OdometerPhotoTile> createState() => _OdometerPhotoTileState();
}

class _OdometerPhotoTileState extends State<OdometerPhotoTile> {
  Uint8List? _bytes; // photo taken now
  Uint8List? _saved; // photo already saved on the entry
  bool _loadingSaved = false;

  @override
  void initState() {
    super.initState();
    if (widget.savedId.isNotEmpty) _loadSaved();
  }

  Future<void> _loadSaved() async {
    setState(() => _loadingSaved = true);
    try {
      final b = await DriverSlipService.fetch(widget.savedId);
      if (!mounted) return;
      setState(() {
        _saved = b;
        _loadingSaved = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingSaved = false);
    }
  }

  void _openFull(Uint8List bytes) {
    showDialog(
      context: context,
      builder: (_) => Dialog(child: InteractiveViewer(child: Image.memory(bytes))),
    );
  }

  Widget _box({required Widget child, VoidCallback? onTap}) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 110,
          width: double.infinity,
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.textSecondary.withOpacity(0.4)),
            borderRadius: BorderRadius.circular(10),
          ),
          child: child,
        ),
      );

  Future<void> _take() async {
    try {
      final f = await ImagePicker()
          .pickImage(source: ImageSource.camera, maxWidth: 1280, imageQuality: 70);
      if (f == null) return;
      final b = await f.readAsBytes();
      if (!mounted) return;
      setState(() => _bytes = b);
      widget.onChanged(b);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Could not open the camera')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = _bytes ?? _saved;
    final Widget preview;
    if (shown != null) {
      preview = _box(
        onTap: () => _openFull(shown),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(fit: StackFit.expand, children: [
            Image.memory(shown, fit: BoxFit.cover),
            if (_bytes != null)
              const Positioned(
                left: 6,
                bottom: 6,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.all(Radius.circular(6))),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text('New',
                        style: TextStyle(fontSize: 10.5, color: Colors.white)),
                  ),
                ),
              ),
          ]),
        ),
      );
    } else if (_loadingSaved) {
      preview = _box(child: const Center(child: CircularProgressIndicator(strokeWidth: 2)));
    } else {
      preview = _box(
        onTap: _take,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(widget.hasSaved ? Icons.image_not_supported_outlined : Icons.photo_camera_outlined,
              color: AppColors.textSecondary),
          const SizedBox(height: 4),
          Text(widget.hasSaved ? 'Saved (preview unavailable)' : 'Tap to take photo',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
        ]),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(widget.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
      const SizedBox(height: 6),
      preview,
      TextButton.icon(
        onPressed: _take,
        icon: const Icon(Icons.photo_camera_outlined, size: 18),
        label: Text(shown != null || widget.hasSaved ? 'Retake' : 'Take photo'),
      ),
    ]);
  }
}

/// Accountant / admin view: tap "View" to open each saved slip photo full screen.
class SlipPhotoViewer extends StatelessWidget {
  final List<String> slipIds;
  final String odoStartId;
  final String odoEndId;
  const SlipPhotoViewer(
      {super.key, required this.slipIds, this.odoStartId = '', this.odoEndId = ''});

  Future<void> _open(BuildContext context, String id) async {
    try {
      final bytes = await DriverSlipService.fetch(id);
      if (!context.mounted) return;
      if (bytes == null) return;
      await showDialog(
        context: context,
        builder: (_) => Dialog(
          child: InteractiveViewer(child: Image.memory(bytes)),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(slipErr(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (slipIds.isEmpty && odoStartId.isEmpty && odoEndId.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 8, children: [
      if (odoStartId.isNotEmpty)
        OutlinedButton.icon(
          onPressed: () => _open(context, odoStartId),
          icon: const Icon(Icons.speed_outlined, size: 18),
          label: const Text('Start odometer'),
        ),
      if (odoEndId.isNotEmpty)
        OutlinedButton.icon(
          onPressed: () => _open(context, odoEndId),
          icon: const Icon(Icons.speed_outlined, size: 18),
          label: const Text('End odometer'),
        ),
      for (var i = 0; i < slipIds.length; i++)
        OutlinedButton.icon(
          onPressed: () => _open(context, slipIds[i]),
          icon: const Icon(Icons.receipt_long_outlined, size: 18),
          label: Text('Slip ${i + 1}'),
        ),
    ]);
  }
}