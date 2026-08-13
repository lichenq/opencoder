import 'package:flutter/material.dart';
import '../api/models.dart';
import 'tool_card.dart';

class MessageBubble extends StatelessWidget {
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
                message.parts.map((p) => _partWidget(context, p)).toList(),
          ),
        ),
      ),
    );
  }

  Widget _partWidget(BuildContext context, Part p) {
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
}
