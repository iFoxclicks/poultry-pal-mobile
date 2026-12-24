import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../services/api_client.dart';
import '../../services/data_services.dart';
import '../../theme.dart';
import '../../widgets/name_photo.dart';

/// Staff screen: set a photo for each bird type / item. Customers see these
/// photos on their order screen instead of the plain bird icon.
class BirdPhotosScreen extends StatefulWidget {
  const BirdPhotosScreen({super.key});

  @override
  State<BirdPhotosScreen> createState() => _BirdPhotosScreenState();
}

class _BirdPhotosScreenState extends State<BirdPhotosScreen> {
  bool _loading = true;
  String? _error;
  List<String> _names = [];
  List<String> _heads = [];
  int _tab = 0; // 0 = birds / items, 1 = expense heads
  Map<String, String> _images = {}; // lower-case name -> base64
  String _busy = '';
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final stock = await StockService.getStock();
      final images = await BirdImageService.list();
      final heads = await BirdImageService.heads();
      final set = <String>{};
      for (final s in stock) {
        final n = s.name.trim();
        if (n.isNotEmpty) set.add(n);
      }
      final names = set.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      if (!mounted) return;
      setState(() {
        _names = names;
        _heads = heads;
        _images = images;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException ? e.message : 'Could not load bird types';
        _loading = false;
      });
    }
  }

  void _toast(String m) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(m)));

  Future<void> _pick(String name, ImageSource source) async {
    try {
      final f = await ImagePicker().pickImage(
        source: source,
        maxWidth: 480,
        maxHeight: 480,
        imageQuality: 70,
      );
      if (f == null) return;
      final bytes = await f.readAsBytes();
      if (mounted) setState(() => _busy = name);
      await BirdImageService.save(name, base64Encode(bytes));
      if (!mounted) return;
      setState(() {
        _images[name.toLowerCase()] = base64Encode(bytes);
        _busy = '';
      });
      NamePhotoCache.reload();
      _toast('Photo saved for $name');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = '');
      _toast(e is ApiException ? e.message : 'Could not save the photo');
    }
  }

  Future<void> _remove(String name) async {
    try {
      setState(() => _busy = name);
      await BirdImageService.remove(name);
      if (!mounted) return;
      setState(() {
        _images.remove(name.toLowerCase());
        _busy = '';
      });
      NamePhotoCache.reload();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = '');
      _toast(e is ApiException ? e.message : 'Could not remove the photo');
    }
  }

  void _options(String name) {
    final has = _images.containsKey(name.toLowerCase());
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Text(name,
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w800)),
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded),
              title: const Text('Take a photo'),
              onTap: () {
                Navigator.pop(context);
                _pick(name, ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: const Text('Choose from gallery'),
              onTap: () {
                Navigator.pop(context);
                _pick(name, ImageSource.gallery);
              },
            ),
            if (has)
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded,
                    color: Colors.red),
                title: const Text('Remove photo'),
                onTap: () {
                  Navigator.pop(context);
                  _remove(name);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final source = _tab == 0 ? _names : _heads;
    final shown = source.where((n) => n.toLowerCase().contains(q)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Bird photos')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!),
                      const SizedBox(height: 8),
                      OutlinedButton(
                          onPressed: _load, child: const Text('Retry')),
                    ],
                  ),
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Row(children: [
                        ChoiceChip(
                          label: const Text('Birds & items'),
                          selected: _tab == 0,
                          onSelected: (_) => setState(() => _tab = 0),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('Expense heads'),
                          selected: _tab == 1,
                          onSelected: (_) => setState(() => _tab = 1),
                        ),
                      ]),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: TextField(
                        onChanged: (v) => setState(() => _query = v),
                        decoration: const InputDecoration(
                          hintText: 'Search bird type',
                          prefixIcon: Icon(Icons.search_rounded),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: Text(
                        'Tap one to add a photo. Customers and drivers see it when choosing birds, items and expense heads.',
                        style: TextStyle(
                            fontSize: 12.5, color: AppColors.textMuted),
                      ),
                    ),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: _load,
                        child: GridView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 220,
                            mainAxisExtent: 170,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                          ),
                          itemCount: shown.length,
                          itemBuilder: (_, i) {
                            final name = shown[i];
                            final b64 = _images[name.toLowerCase()];
                            Uint8List? bytes;
                            if (b64 != null) {
                              try {
                                bytes = base64Decode(b64);
                              } catch (_) {}
                            }
                            return InkWell(
                              borderRadius:
                                  BorderRadius.circular(AppRadius.lg),
                              onTap: _busy.isNotEmpty
                                  ? null
                                  : () => _options(name),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius:
                                      BorderRadius.circular(AppRadius.lg),
                                  boxShadow: AppShadow.card,
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(
                                      child: _busy == name
                                          ? const Center(
                                              child:
                                                  CircularProgressIndicator())
                                          : bytes != null
                                              ? Image.memory(bytes,
                                                  fit: BoxFit.cover,
                                                  gaplessPlayback: true)
                                              : Container(
                                                  color:
                                                      const Color(0xFFF1F0F5),
                                                  child: const Icon(
                                                      Icons
                                                          .add_a_photo_rounded,
                                                      size: 34,
                                                      color: Colors.black38),
                                                ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Text(
                                        name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 14),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}