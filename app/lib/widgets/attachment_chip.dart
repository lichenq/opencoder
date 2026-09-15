import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../api/models.dart';

String formatAttachmentSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

class AttachmentChip extends StatelessWidget {
  final PendingAttachment attachment;
  final VoidCallback onRemove;

  const AttachmentChip(
      {super.key, required this.attachment, required this.onRemove});

  bool get _isImage => attachment.mime.startsWith('image/');

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        _thumb(),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(attachment.filename,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(formatAttachmentSize(attachment.size),
                  style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        IconButton(
          icon: const Icon(Icons.close, size: 18),
          tooltip: '移除附件',
          onPressed: onRemove,
        ),
      ]),
    );
  }

  Widget _thumb() {
    if (!_isImage) {
      return const Icon(Icons.insert_drive_file, size: 32);
    }
    final Uint8List bytes;
    try {
      bytes = base64Decode(attachment.dataUrl.split('base64,').last);
    } on FormatException {
      return const Icon(Icons.broken_image, size: 32);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Image.memory(bytes,
          width: 40, height: 40, fit: BoxFit.cover, cacheWidth: 80),
    );
  }
}
