import 'package:flutter/material.dart';
import '../api/models.dart';

class PermissionSheet extends StatelessWidget {
  final PermissionRequest request;
  final ValueChanged<PermissionResponse> onReply;
  const PermissionSheet(
      {super.key, required this.request, required this.onReply});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('权限请求',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text('${request.permission} 访问',
                style: Theme.of(context).textTheme.bodyLarge),
            Text(request.patterns.join('\n'),
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => onReply(PermissionResponse.reject),
                  child: const Text('拒绝'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonal(
                  onPressed: () => onReply(PermissionResponse.once),
                  child: const Text('批准'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: () => onReply(PermissionResponse.always),
                  child: const Text('批准并记住'),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
