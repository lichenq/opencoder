import 'package:flutter/material.dart';
import '../api/models.dart';

class QuestionSheet extends StatefulWidget {
  final QuestionRequest request;
  final ValueChanged<List<List<String>>> onAnswer;
  final VoidCallback onReject;
  const QuestionSheet({
    super.key,
    required this.request,
    required this.onAnswer,
    required this.onReject,
  });

  @override
  State<QuestionSheet> createState() => _QuestionSheetState();
}

class _QuestionSheetState extends State<QuestionSheet> {
  late final List<Set<String>> _selections;
  late final List<TextEditingController> _custom;

  @override
  void initState() {
    super.initState();
    _selections = List.generate(
        widget.request.questions.length, (_) => <String>{});
    _custom = List.generate(
        widget.request.questions.length, (_) => TextEditingController());
  }

  @override
  void dispose() {
    for (final c in _custom) {
      c.dispose();
    }
    super.dispose();
  }

  void _toggle(int qIdx, String label, bool multiple) {
    setState(() {
      final sel = _selections[qIdx];
      if (multiple) {
        if (!sel.add(label)) sel.remove(label);
      } else {
        sel.clear();
        sel.add(label);
      }
    });
  }

  List<List<String>> _collect() {
    return List.generate(widget.request.questions.length, (i) {
      final q = widget.request.questions[i];
      final ans = <String>[..._selections[i]];
      if (q.custom) {
        final t = _custom[i].text.trim();
        if (t.isNotEmpty) ans.add(t);
      }
      return ans;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 480),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('需要你确认', style: theme.textTheme.titleMedium),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (var i = 0; i < widget.request.questions.length; i++)
                      _questionTile(context, i),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: widget.onReject,
                    child: const Text('拒绝'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: () => widget.onAnswer(_collect()),
                    child: const Text('提交'),
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _questionTile(BuildContext context, int i) {
    final q = widget.request.questions[i];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(q.header.isEmpty ? '问题 ${i + 1}' : q.header,
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 2),
          Text(q.question,
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 6),
          for (final o in q.options)
            InkWell(
              onTap: () => _toggle(i, o.label, q.multiple),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Row(children: [
                  Icon(
                    _selections[i].contains(o.label)
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    size: 18,
                    color: _selections[i].contains(o.label)
                        ? Theme.of(context).colorScheme.primary
                        : null,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(o.label),
                        if (o.description.isNotEmpty)
                          Text(o.description,
                              style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                ]),
              ),
            ),
          if (q.custom)
            TextField(
              controller: _custom[i],
              decoration: const InputDecoration(
                hintText: '自定义回答…',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
        ],
      ),
    );
  }
}
