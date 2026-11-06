import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Tiny JSON-file storage in the app's documents folder (no extra packages).
class OfflineStore {
  static Future<File> _file(String name) async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$name.json');
  }

  static Future<dynamic> read(String name) async {
    try {
      final f = await _file(name);
      if (!await f.exists()) return null;
      return jsonDecode(await f.readAsString());
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String name, dynamic data) async {
    try {
      final f = await _file(name);
      await f.writeAsString(jsonEncode(data), flush: true);
    } catch (_) {
      // Best effort: a failed cache write must never break the app.
    }
  }
}
