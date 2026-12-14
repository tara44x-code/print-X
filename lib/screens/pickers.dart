import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/sources.dart';
import '../theme/neon_theme.dart';
import '../widgets/neon.dart';

bool get hasCamera => Platform.isAndroid || Platform.isIOS;

/// اختيار ملفات PDF وصور (متعدد).
Future<List<({String name, Uint8List bytes})>> pickDocuments() async {
  final result = await FilePicker.platform.pickFiles(
    allowMultiple: true,
    type: FileType.custom,
    allowedExtensions: ['pdf', ...imageExtensions],
    withData: true,
  );
  if (result == null) return [];
  final out = <({String name, Uint8List bytes})>[];
  for (final f in result.files) {
    var bytes = f.bytes;
    if (bytes == null && f.path != null) {
      bytes = await File(f.path!).readAsBytes();
    }
    if (bytes != null) out.add((name: f.name, bytes: bytes));
  }
  return out;
}

/// تصوير بالكاميرا (أندرويد فقط).
Future<({String name, Uint8List bytes})?> takePhoto() async {
  final x = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 95);
  if (x == null) return null;
  return (name: x.name, bytes: await x.readAsBytes());
}

/// اختيار صورة واحدة: من الكاميرا أو المعرض/الملفات.
Future<Uint8List?> pickSingleImage(BuildContext context) async {
  if (!hasCamera) {
    final r = await FilePicker.platform.pickFiles(
        type: FileType.custom, allowedExtensions: imageExtensions, withData: true);
    final f = r?.files.firstOrNull;
    if (f == null) return null;
    return f.bytes ?? (f.path != null ? await File(f.path!).readAsBytes() : null);
  }
  final p = NeonScope.of(context).palette;
  final choice = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: p.surface,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: NeonCard(
                onTap: () => Navigator.pop(ctx, 'camera'),
                child: Column(children: [
                  Icon(Icons.photo_camera_rounded, size: 36, color: p.primary),
                  const SizedBox(height: 8),
                  const Text('الكاميرا'),
                ]),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: NeonCard(
                color: p.secondary,
                onTap: () => Navigator.pop(ctx, 'gallery'),
                child: Column(children: [
                  Icon(Icons.photo_library_rounded, size: 36, color: p.secondary),
                  const SizedBox(height: 8),
                  const Text('المعرض'),
                ]),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (choice == null) return null;
  final x = await ImagePicker().pickImage(
      source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
      imageQuality: 95);
  return x?.readAsBytes();
}
