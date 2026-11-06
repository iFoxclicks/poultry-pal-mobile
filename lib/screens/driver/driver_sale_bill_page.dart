import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../services/sale_bill_service.dart';
import '../../theme.dart';

/// Shows the delivery bill exactly like the printed DC and lets the driver send
/// it to the customer on WhatsApp (as a picture) or as a PDF.
class DriverSaleBillPage extends StatefulWidget {
  final SaleBillData data;
  final bool justSaved; // true right after the entry was sent to the accountant
  const DriverSaleBillPage({super.key, required this.data, this.justSaved = false});

  @override
  State<DriverSaleBillPage> createState() => _DriverSaleBillPageState();
}

class _DriverSaleBillPageState extends State<DriverSaleBillPage> {
  Uint8List? _pdf;
  List<Uint8List> _imgs = const [];
  bool _loading = true;
  bool _previewFailed = false;
  bool _sharing = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _build();
  }

  Future<void> _build() async {
    try {
      final pdf = await SaleBillService.pdf(widget.data);
      var imgs = <Uint8List>[];
      var failed = false;
      try {
        imgs = await SaleBillService.images(pdf);
      } catch (_) {
        failed = true;
      }
      if (!mounted) return;
      setState(() {
        _pdf = pdf;
        _imgs = imgs;
        _previewFailed = failed || imgs.isEmpty;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not make the bill: $e';
        _loading = false;
      });
    }
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _sendWhatsApp() async {
    setState(() => _sharing = true);
    try {
      if (_imgs.isNotEmpty) {
        await SaleBillService.shareImages(widget.data, _imgs);
      } else if (_pdf != null) {
        await SaleBillService.sharePdf(widget.data, _pdf!);
      }
    } catch (e) {
      if (mounted) _toast('Could not share the bill');
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _sharePdf() async {
    if (_pdf == null) return;
    setState(() => _sharing = true);
    try {
      await SaleBillService.sharePdf(widget.data, _pdf!);
    } catch (e) {
      if (mounted) _toast('Could not share the PDF');
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(title: const Text('Delivery bill')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error.isNotEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_error, textAlign: TextAlign.center),
                  ),
                )
              : Column(
                  children: [
                    if (widget.justSaved)
                      Container(
                        width: double.infinity,
                        color: AppColors.primaryLight,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        child: const Row(children: [
                          Icon(Icons.check_circle_rounded, color: AppColors.primary),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Entry saved. Now send this bill to the customer.',
                              style: TextStyle(
                                  fontWeight: FontWeight.w600, color: AppColors.primary),
                            ),
                          ),
                        ]),
                      ),
                    Expanded(
                      child: _previewFailed
                          ? const Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Text(
                                  'Bill preview is not available on this device.\nYou can still share it as a PDF.',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            )
                          : InteractiveViewer(
                              minScale: 1,
                              maxScale: 4,
                              child: ListView(
                                padding: const EdgeInsets.all(12),
                                children: [
                                  for (final img in _imgs)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 12),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          boxShadow: AppShadow.card,
                                        ),
                                        child: Image.memory(img, fit: BoxFit.fitWidth),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: ElevatedButton.icon(
                              onPressed: _sharing ? null : _sendWhatsApp,
                              icon: const Icon(Icons.send_rounded),
                              label: const Text('Send bill on WhatsApp'),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _sharing || _pdf == null ? null : _sharePdf,
                                icon: const Icon(Icons.picture_as_pdf_outlined),
                                label: const Text('Share as PDF'),
                              ),
                            ),
                            if (widget.justSaved) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () => Navigator.of(context).pop(),
                                  child: const Text('Done'),
                                ),
                              ),
                            ],
                          ]),
                        ]),
                      ),
                    ),
                  ],
                ),
    );
  }
}
