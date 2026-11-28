import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/data_services.dart';
import '../theme.dart';

/// In-memory cache of the staff-uploaded photos (bird types, items, expense
/// heads), keyed by lower-case name. Loaded once per app run and refreshed
/// with [reload]; widgets listening to [version] repaint when it arrives.
class NamePhotoCache {
  NamePhotoCache._();

  static final ValueNotifier<int> version = ValueNotifier<int>(0);
  static final Map<String, Uint8List> _bytes = {};
  static bool _loaded = false;
  static bool _loading = false;

  static Future<void> ensureLoaded() async {
    if (_loaded || _loading) return;
    await reload();
  }

  static Future<void> reload() async {
    if (_loading) return;
    _loading = true;
    try {
      final raw = await BirdImageService.list();
      _bytes.clear();
      raw.forEach((k, v) {
        try {
          _bytes[k.toLowerCase()] = base64Decode(v);
        } catch (_) {}
      });
      _loaded = true;
      version.value++;
    } catch (_) {
      // Offline or not allowed: photos are optional, keep the icon fallback.
    } finally {
      _loading = false;
    }
  }

  static Uint8List? of(String name) => _bytes[name.trim().toLowerCase()];
}

/// Round/rounded photo for [name], or [fallback] icon when none is set.
class NamePhoto extends StatelessWidget {
  final String name;
  final double size;
  final IconData fallback;
  final double radius;
  final Color? background;
  const NamePhoto({
    super.key,
    required this.name,
    this.size = 40,
    this.fallback = Icons.inventory_2_outlined,
    this.radius = 10,
    this.background,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: NamePhotoCache.version,
      builder: (_, __, ___) {
        final b = name.isEmpty ? null : NamePhotoCache.of(name);
        return Container(
          width: size,
          height: size,
          clipBehavior: Clip.antiAlias,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: background ?? AppColors.primaryLight,
            borderRadius: BorderRadius.circular(radius),
          ),
          child: b != null
              ? Image.memory(b,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, __, ___) => Icon(fallback,
                      size: size * 0.5, color: AppColors.primary))
              : Icon(fallback, size: size * 0.5, color: AppColors.primary),
        );
      },
    );
  }
}

/// Searchable picker that shows a photo next to each name (tile grid).
/// Returns the chosen name, or null if dismissed.
Future<String?> pickWithPhotos(
  BuildContext context,
  String title,
  List<String> options, {
  IconData fallback = Icons.inventory_2_outlined,
}) {
  NamePhotoCache.ensureLoaded();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) {
      String q = '';
      return StatefulBuilder(builder: (ctx, setS) {
        final list = options
            .where((o) => o.toLowerCase().contains(q.trim().toLowerCase()))
            .toList();
        return Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.75,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(title,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    onChanged: (v) => setS(() => q = v),
                    decoration: const InputDecoration(
                      hintText: 'Search',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: list.isEmpty
                      ? const Center(child: Text('Nothing found'))
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 130,
                            mainAxisExtent: 130,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                          ),
                          itemCount: list.length,
                          itemBuilder: (_, i) => InkWell(
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            onTap: () => Navigator.pop(ctx, list[i]),
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius:
                                    BorderRadius.circular(AppRadius.md),
                                boxShadow: AppShadow.card,
                              ),
                              padding: const EdgeInsets.all(8),
                              child: Column(
                                children: [
                                  Expanded(
                                    child: LayoutBuilder(
                                      builder: (_, c) => NamePhoto(
                                        name: list[i],
                                        size: c.maxHeight,
                                        fallback: fallback,
                                        radius: 10,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(list[i],
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700)),
                                ],
                              ),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        );
      });
    },
  );
}