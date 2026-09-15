import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../api/models.dart';
import 'tool_card.dart';

class MessageBubble extends StatelessWidget {
  static final Map<String, Uint8List> _decodedImages = {};

  final Message message;
  const MessageBubble({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    final isUser = message.role == 'user';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Align(
        alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: isUser
                ? Theme.of(context).colorScheme.primaryContainer
                : Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children:
                message.parts.map((p) => _partWidget(context, p, isUser)).toList(),
          ),
        ),
      ),
    );
  }

  Widget _partWidget(BuildContext context, Part p, bool isUser) {
    switch (p.type) {
      case 'text':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: SelectableText(p.text ?? ''),
        );
      case 'reasoning':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text(
            p.text ?? '',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: Colors.grey, fontStyle: FontStyle.italic),
          ),
        );
      case 'tool':
        return ToolCard(part: p);
      case 'file':
        if (!isUser) return const SizedBox.shrink();
        return _filePart(context, p);
      case 'step-start':
      case 'step-finish':
      case 'agent':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Divider(
              height: 1,
              color: Theme.of(context).colorScheme.outlineVariant),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _filePart(BuildContext context, Part p) {
    final url = p.url ?? '';
    final isImage = (p.mime ?? '').startsWith('image/');
    Uint8List? bytes;
    if (isImage && url.startsWith('data:')) {
      bytes = _decodedImages[p.id];
      if (bytes == null) {
        try {
          bytes = base64Decode(url.split('base64,').last);
          if (_decodedImages.length > 32) _decodedImages.clear();
          _decodedImages[p.id] = bytes;
        } on FormatException {
          bytes = null;
        }
      }
    }
    if (bytes != null) {
      final data = bytes;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: GestureDetector(
          onTap: () => _showImagePreview(context, data, p.filename),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(data,
                width: 200, fit: BoxFit.cover, cacheWidth: 400),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.insert_drive_file, size: 20),
        const SizedBox(width: 6),
        Flexible(
          child: Text(p.filename ?? '附件',
              maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ]),
    );
  }

  void _showImagePreview(
      BuildContext context, Uint8List bytes, String? filename) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(children: [
          Center(
            child: InteractiveViewer(
              maxScale: 4,
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
