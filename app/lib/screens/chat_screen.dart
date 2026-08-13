import 'package:flutter/material.dart';
import '../api/models.dart';
import '../state/app_state.dart';
import '../widgets/message_bubble.dart';
import '../widgets/permission_sheet.dart';

class ChatScreen extends StatefulWidget {
  final AppState state;
  const ChatScreen({super.key, required this.state});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    widget.state.send(text);
  }

  void _chooseAgent() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final a in widget.state.agents)
            ListTile(
              title: Text(a.name),
              trailing: widget.state.activeAgent == a.name
                  ? const Icon(Icons.check)
                  : null,
              onTap: () {
                widget.state.activeAgent = a.name;
                widget.state.notifyListeners();
                Navigator.pop(ctx);
              },
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    final pending = st.pendingPermissions.isNotEmpty
        ? st.pendingPermissions.last
        : null;
    return Scaffold(
      appBar: AppBar(
        title: Text(st.activeSessionId ?? '会话',
            maxLines: 1, overflow: TextOverflow.ellipsis),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: st.closeSession,
        ),
        actions: [
          if (st.activeRunning)
            TextButton.icon(
              onPressed: st.abort,
              icon: const Icon(Icons.stop),
              label: const Text('停止'),
            ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: st.activeMessages.length,
            itemBuilder: (context, i) =>
                MessageBubble(message: st.activeMessages[i]),
          ),
        ),
        if (pending != null)
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: PermissionSheet(
              request: pending,
              onReply: (r) => st.reply(pending, r),
            ),
          ),
        _inputBar(context),
      ]),
    );
  }

  Widget _inputBar(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Row(children: [
          IconButton(
            icon: const Icon(Icons.tune),
            tooltip: 'Agent',
            onPressed: widget.state.agents.isEmpty ? null : _chooseAgent,
          ),
          Expanded(
            child: TextField(
              controller: _input,
              minLines: 1,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: '输入消息…',
                isDense: true,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(20))),
              ),
              onSubmitted: (_) => _send(),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            icon: const Icon(Icons.send),
            onPressed: _send,
          ),
        ]),
      ),
    );
  }
}
