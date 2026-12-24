import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/models.dart';
import '../../services/api_client.dart';
import '../../services/data_services.dart';
import '../../theme.dart';
import '../../utils/time_format.dart';

/// Shows the selfie + GPS location captured when an employee punched in/out
/// on their own phone. For admin / cashier / accountant.
Future<void> showAttendanceProofDialog(BuildContext context, AttendanceRecord record) {
  return showDialog<void>(
    context: context,
    builder: (_) => _ProofDialog(record: record),
  );
}

class _ProofDialog extends StatefulWidget {
  final AttendanceRecord record;
  const _ProofDialog({required this.record});

  @override
  State<_ProofDialog> createState() => _ProofDialogState();
}

class _ProofDialogState extends State<_ProofDialog> {
  late String _kind; // 'in' | 'out'
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _proof;

  @override
  void initState() {
    super.initState();
    _kind = widget.record.inPhotoId != null ? 'in' : 'out';
    _load();
  }

  Future<void> _load() async {
    final id = _kind == 'in' ? widget.record.inPhotoId : widget.record.outPhotoId;
    if (id == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final p = await SelfAttendanceService.proof(id);
      if (mounted) setState(() => _proof = p);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load the photo.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openMaps(double lat, double lng) async {
    final uri = Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.record;
    final hasIn = r.inPhotoId != null;
    final hasOut = r.outPhotoId != null;
    final p = _proof;

    return AlertDialog(
      title: Text(r.employeeName),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasIn && hasOut)
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'in', label: Text('Check in')),
                  ButtonSegment(value: 'out', label: Text('Check out')),
                ],
                selected: {_kind},
                onSelectionChanged: (s) {
                  if (mounted) setState(() => _kind = s.first);
                  _load();
                },
              ),
            const SizedBox(height: 12),
            if (_loading)
              const Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator())
            else if (_error != null)
              Text(_error!)
            else if (p != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: Image.memory(base64Decode(p['photo'] as String), height: 260, fit: BoxFit.cover),
              ),
              const SizedBox(height: 10),
              Text('${p['date']}  ·  ${fmt12(_kind == 'in' ? r.checkIn : (r.checkOut ?? ''))}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(Icons.location_on_rounded, size: 15, color: AppColors.textSecondary),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '${(p['address'] as String?)?.isNotEmpty == true ? p['address'] : '${(p['lat'] as num).toStringAsFixed(5)}, ${(p['lng'] as num).toStringAsFixed(5)}'}'
                      '${p['accuracy'] != null ? '  (±${(p['accuracy'] as num).round()} m)' : ''}',
                      style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                    ),
                  ),
                ],
              ),
              if (p['mocked'] == true) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.amberLight,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: const Text(
                    'Phone reported a mock/fake location',
                    style: TextStyle(color: AppColors.amber, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _openMaps((p['lat'] as num).toDouble(), (p['lng'] as num).toDouble()),
                icon: const Icon(Icons.map_rounded, size: 16),
                label: const Text('Open in Maps'),
              ),
            ],
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
  }
}