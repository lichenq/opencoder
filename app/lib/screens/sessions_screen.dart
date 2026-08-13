import 'package:flutter/material.dart';
import '../api/models.dart';
import '../state/app_state.dart';

class SessionsScreen extends StatelessWidget {
  final AppState state;
  final ValueChanged<String> onOpen;
  const SessionsScreen({super.key, required this.state, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final st = state;
    final sessions = List<Session>.from(st.sessions)
      ..sort((a, b) => b.timeCreate.compareTo(a.timeCreate));
    return Scaffold(
      appBar: AppBar(
        title: Text(st.config?.baseUrl ?? 'OpenCoder',
            maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Icon(Icons.circle,
                  size: 10, color: st.connected ? Colors.greenAccent : Colors.grey),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => st.createSession(),
        child: const Icon(Icons.add),
      ),
      body: sessions.isEmpty
          ? const Center(child: Text('还没有会话，点击右下角新建'))
          : RefreshIndicator(
              onRefresh: st.refreshSessions,
              child: ListView.builder(
                itemCount: sessions.length,
                itemBuilder: (context, i) {
                  final s = sessions[i];
                  return ListTile(
                    title: Text(s.title.isEmpty ? '(未命名会话)' : s.title,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(s.timeCreate == 0
                        ? s.agent
                        : '${s.agent} · ${_fmt(s.timeCreate)}'),
                    onTap: () => onOpen(s.id),
                    onLongPress: () => _confirmDelete(context, s),
                  );
                },
              ),
            ),
    );
  }

  String _fmt(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    return '${d.month}/${d.day} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _confirmDelete(BuildContext context, Session s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除会话'),
        content: Text('确定删除「${s.title.isEmpty ? '(未命名会话)' : s.title}」？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('删除')),
        ],
      ),
    );
    if (ok == true) state.deleteSession(s.id);
  }
}
