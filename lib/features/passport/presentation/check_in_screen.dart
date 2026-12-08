import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager_ndef/nfc_manager_ndef.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/passport_palette.dart';
import '../application/passport_check_in_service.dart';
import '../domain/passport_check_in.dart';

/// Check-in: scan a partner spot's QR code, tap its NFC tag, or pick a
/// photo taken there (its location and date), to stamp that spot. Closes
/// once checked in; the passport then plays the stamp moment.
class CheckInScreen extends ConsumerStatefulWidget {
  const CheckInScreen({super.key});

  @override
  ConsumerState<CheckInScreen> createState() => _CheckInScreenState();
}

class _CheckInScreenState extends ConsumerState<CheckInScreen> {
  final _scanner = MobileScannerController(formats: [BarcodeFormat.qrCode]);
  bool _busy = false;
  bool _nfcAvailable = false;
  bool _nfcListening = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _checkNfc();
  }

  Future<void> _checkNfc() async {
    try {
      final availability = await NfcManager.instance.checkAvailability();
      final enabled = availability == NfcAvailability.enabled;
      if (mounted) setState(() => _nfcAvailable = enabled);
    } catch (_) {
      // No NFC on this device.
    }
  }

  @override
  void dispose() {
    _scanner.dispose();
    if (_nfcListening) _stopNfc();
    super.dispose();
  }

  Future<void> _stopNfc() async {
    _nfcListening = false;
    try {
      await NfcManager.instance.stopSession();
    } catch (_) {
      // Already stopped.
    }
  }

  void _onDetect(BarcodeCapture capture) {
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw != null) {
        _handle(raw, CheckInMethod.qr);
        return;
      }
    }
  }

  Future<void> _listenNfc() async {
    setState(() {
      _nfcListening = true;
      _message = 'Hold the top of your phone near the Tabi tag.';
    });
    try {
      await NfcManager.instance.startSession(
        pollingOptions: {NfcPollingOption.iso14443, NfcPollingOption.iso15693},
        alertMessageIos: 'Hold your iPhone near the Tabi tag.',
        onDiscovered: (tag) async {
          final ndef = Ndef.from(tag);
          final message = ndef?.cachedMessage ?? await ndef?.read();
          final code = findCheckInCode([
            for (final record in message?.records ?? const []) record.payload,
          ]);
          await _stopNfc();
          if (!mounted) return;
          if (code == null) {
            setState(() => _message = CheckInProblem.notTabiCode.message);
          } else {
            await _handle(code, CheckInMethod.nfc);
          }
        },
      );
    } catch (_) {
      _nfcListening = false;
      if (mounted) {
        setState(() => _message = 'Could not start NFC. Try the QR code.');
      }
    }
  }

  Future<void> _handle(String raw, CheckInMethod method) =>
      _run(() => ref.read(passportCheckInServiceProvider).checkIn(raw, method));

  Future<void> _pickPhoto() async {
    if (_busy) return;
    final XFile? picked;
    try {
      // Full metadata keeps the photo's location and date.
      picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: true,
      );
    } catch (_) {
      if (mounted) setState(() => _message = 'Could not open your photos.');
      return;
    }
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    await _run(
      () => ref.read(passportCheckInServiceProvider).checkInWithPhoto(bytes),
    );
  }

  Future<void> _run(Future<CheckInResult> Function() check) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = 'Checking you in…';
    });
    final CheckInResult result;
    try {
      result = await check();
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = 'Something went wrong. Please try again.';
        });
      }
      return;
    }
    if (!mounted) return;
    if (result.ok) {
      Navigator.of(context).pop(result.spot!.name);
      return;
    }
    final problem = result.problem!;
    final meters = result.meters;
    setState(() {
      _busy = false;
      _message = problem == CheckInProblem.tooFar && meters != null
          ? '${problem.message} You are about ${meters.round()} m away from '
                '${result.spot!.name}.'
          : problem.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Check in at a spot')),
      body: ListView(
        padding: AppSpacing.page,
        children: [
          Text(
            'Partner spots have a Tabi QR code or NFC tag. Scan it on site '
            'to stamp the spot, verified.',
            style: text.bodyMedium?.copyWith(color: AppTheme.inkMuted),
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MobileScanner(controller: _scanner, onDetect: _onDetect),
                  IgnorePointer(
                    child: Center(
                      child: FractionallySizedBox(
                        widthFactor: 0.62,
                        heightFactor: 0.62,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: PassportPalette.gold,
                              width: 3,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_busy) const Center(child: CircularProgressIndicator()),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (_message case final message?)
            Text(
              message,
              textAlign: TextAlign.center,
              style: text.bodyLarge?.copyWith(color: AppTheme.ink),
            ),
          if (_nfcAvailable) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _busy || _nfcListening ? null : _listenNfc,
              icon: const Icon(Icons.nfc_rounded),
              label: Text(
                _nfcListening ? 'Waiting for the tag…' : 'Tap an NFC tag',
              ),
            ),
          ],
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _busy ? null : _pickPhoto,
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Use a photo you took there'),
          ),
          const SizedBox(height: 12),
          Text(
            'QR and NFC: you need to be at the spot, Tabi checks your '
            "location too. A photo counts by where and when it was taken "
            '(from the photo itself).',
            textAlign: TextAlign.center,
            style: text.bodySmall?.copyWith(color: AppTheme.inkMuted),
          ),
        ],
      ),
    );
  }
}
