import 'package:flutter/material.dart';
import 'api/client.dart';
import 'api/sse.dart';
import 'config.dart';
import 'screens/root_screen.dart';
import 'state/app_state.dart';
import 'theme.dart';

void main() {
  runApp(const OpencoderApp());
}

class OpencoderApp extends StatelessWidget {
  const OpencoderApp({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppState(
      store: ConfigStore(),
      clientFactory: (c) => ApiClient(c.baseUrl),
      sseFactory: (base, onEvent, {onReconnect}) =>
          SseClient(base, onEvent: onEvent, onReconnect: onReconnect),
    );
    return MaterialApp(
      title: 'OpenCoder',
      theme: buildDarkTheme(),
      home: RootScreen(state: state),
    );
  }
}
