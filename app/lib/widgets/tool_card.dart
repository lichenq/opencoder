import 'package:flutter/material.dart';
import '../api/models.dart';

class ToolCard extends StatelessWidget {
  final Part part;
  const ToolCard({super.key, required this.part});

  @override
  Widget build(BuildContext context) {
    final running = part.state == PartState.running;
    final isQuestion = part.toolName == 'question';
    final color = switch (part.state) {
      PartState.error => Colors.redAccent,
      PartState.completed => Colors.greenAccent,
      _ => Theme.of(context).colorScheme.primary,
    };
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        leading: isQuestion
            ? Icon(Icons.help_outline, size: 18, color: color)
            : running
                ? const SizedBox(
                    height: 14,
                    width: 14,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(Icons.build_circle_outlined, size: 18, color: color),
        title: Row(children: [
          Text(
              isQuestion
                  ? '向你提问（请在下方作答）'
                  : part.toolName ?? 'tool',
              style: const TextStyle(fontSize: 13)),
          const SizedBox(width: 8),
          Text(partStateName(part.state),
              style: TextStyle(fontSize: 11, color: color)),
        ]),
        children: [
          if (!isQuestion && part.inputPreview != null && part.inputPreview!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(part.inputPreview!,
                    style: Theme.of(context).textTheme.bodySmall),
              ),
            ),
          if (!isQuestion && part.output != null && part.output!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(part.output!,
                    style: Theme.of(context).textTheme.bodySmall),
              ),
            ),
        ],
      ),
    );
  }
}
