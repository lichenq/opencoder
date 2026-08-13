import 'package:flutter/material.dart';
import '../state/app_state.dart';
import 'chat_screen.dart';
import 'connection_screen.dart';
import 'sessions_screen.dart';

class RootScreen extends StatefulWidget {
  final AppState state;
  const RootScreen({super.key, required this.state});

  @override
  State<RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<RootScreen> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await widget.state.load();
    if (mounted) setState(() => _ready = true);
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    if (!_ready) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    return AnimatedBuilder(
      animation: st,
      builder: (context, _) {
        final Widget content;
        if (!st.connected) {
          content = ConnectionScreen(state: st);
        } else if (st.activeSessionId == null) {
          content = SessionsScreen(state: st, onOpen: (id) => st.openSession(id));
        } else {
          content = ChatScreen(state: st);
        }
        return Column(children: [
          if (st.reconnecting)
            Material(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: const [
                    SizedBox(
                        height: 12,
                        width: 12,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                    SizedBox(width: 8),
                    Text('重新连接中…', style: TextStyle(fontSize: 12)),
                  ],
                ),
              ),
            ),
          Expanded(child: content),
        ]);
      },
    );
  }
}
