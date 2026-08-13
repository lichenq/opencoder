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
  @override
  void initState() {
    super.initState();
    widget.state.load();
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    return AnimatedBuilder(
      animation: st,
      builder: (context, _) {
        if (!st.connected) {
          return ConnectionScreen(state: st);
        }
        if (st.activeSessionId == null) {
          return SessionsScreen(state: st, onOpen: (id) => st.openSession(id));
        }
        return ChatScreen(state: st);
      },
    );
  }
}
