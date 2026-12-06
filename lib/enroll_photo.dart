import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// Shown to a student who has no face photo yet (new sign-ups, and anyone an admin asked to retake it).
/// The photo must be taken with the camera right now; choosing from the gallery is not offered.
class EnrollPhoto extends StatefulWidget {
  final String uid, name, rollNo;
  const EnrollPhoto(
      {super.key, required this.uid, required this.name, required this.rollNo});
  @override
  State<EnrollPhoto> createState() => _EnrollPhotoState();
}

class _EnrollPhotoState extends State<EnrollPhoto> {
  Uint8List? _bytes;
  bool _consent = false, _busy = false;
  String? _error;

  Future<void> _take() async {
    try {
      final x = await ImagePicker().pickImage(
          source: ImageSource.camera,
          preferredCameraDevice: CameraDevice.front,
          maxWidth: 480,
          maxHeight: 480,
          imageQuality: 70);
      if (x == null) return;
      final b = await x.readAsBytes();
      if (!mounted) return;
      setState(() {
        _bytes = b.length > 200000 ? null : b;
        _error = b.length > 200000
            ? 'That photo is too large. Please try again.'
            : null;
      });
    } catch (_) {
      if (mounted)
        setState(() => _error =
            'Could not open the camera. Allow camera access and try again.');
    }
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await FirebaseFirestore.instance
          .doc('faceEnrollments/${widget.uid}')
          .set({
        'photo': base64Encode(_bytes!),
        'consent': true,
        'name': widget.name,
        'rollNo': widget.rollNo,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      if (mounted)
        setState(() => _error =
            'Could not save the photo. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Add your photo'), actions: [
        IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: FirebaseAuth.instance.signOut)
      ]),
      body: SafeArea(
          child: Center(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(children: [
                      Text(
                          'The mess camera uses this photo to recognise you when you return your plate.',
                          textAlign: TextAlign.center,
                          style: t.bodyMedium),
                      const SizedBox(height: 20),
                      CircleAvatar(
                          radius: 80,
                          backgroundColor: cs.surfaceContainerHighest,
                          backgroundImage:
                              _bytes == null ? null : MemoryImage(_bytes!),
                          child: _bytes == null
                              ? Icon(Icons.face, size: 72, color: cs.outline)
                              : null),
                      const SizedBox(height: 16),
                      FilledButton.tonalIcon(
                          onPressed: _busy ? null : _take,
                          icon: const Icon(Icons.photo_camera),
                          label:
                              Text(_bytes == null ? 'Take photo' : 'Retake')),
                      const SizedBox(height: 8),
                      Text(
                          'Look straight at the camera in good light. No sunglasses, mask or cap.',
                          textAlign: TextAlign.center,
                          style: t.bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant)),
                      const SizedBox(height: 16),
                      CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: _consent,
                          onChanged: (v) =>
                              setState(() => _consent = v ?? false),
                          title: const Text(
                              'I agree that my photo is stored and used by the mess system to recognise me. Only the mess admin and the system can see it.')),
                      if (_error != null)
                        Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(_error!,
                                style: TextStyle(color: cs.error))),
                      const SizedBox(height: 16),
                      SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                              onPressed: _bytes == null || !_consent || _busy
                                  ? null
                                  : _save,
                              child: Text(_busy ? 'Saving…' : 'Continue'))),
                    ]),
                  )))),
    );
  }
}
