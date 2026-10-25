import 'package:flutter/material.dart';
import '../state/app_state.dart';

class ConnectionScreen extends StatefulWidget {
  final AppState state;
  const ConnectionScreen({super.key, required this.state});

  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen> {
  late final TextEditingController _host;
  late final TextEditingController _port;
  late final TextEditingController _password;

  @override
  void initState() {
    super.initState();
    final cfg = widget.state.config;
    _host = TextEditingController(text: cfg?.host ?? '');
    _port = TextEditingController(text: '${cfg?.port ?? 4096}');
    _password = TextEditingController(text: cfg?.password ?? '');
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final host = _host.text.trim();
    final port = int.tryParse(_port.text.trim()) ?? 4096;
    final password = _password.text.trim();
    if (host.isEmpty) return;
    final ok = await widget.state.connect(host, port, password);
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(widget.state.error ?? '连接失败')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    return Scaffold(
      appBar: AppBar(title: const Text('OpenCoder')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('连接电脑上的 opencode',
                    style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 8),
                Text('手机与电脑需在同一 Tailscale 网络',
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 24),
                TextField(
                  controller: _host,
                  decoration: const InputDecoration(
                    labelText: '服务器地址',
                    hintText: '如 100.96.20.17',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _port,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '端口',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: '连接密码',
                    hintText: '电脑端 opencode v2 的服务密码',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: st.connecting ? null : _connect,
                  child: st.connecting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('连接'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
