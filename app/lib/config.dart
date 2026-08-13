import 'package:shared_preferences/shared_preferences.dart';

class ConnectionConfig {
  final String host;
  final int port;

  ConnectionConfig({required this.host, this.port = 4096});

  String get baseUrl => 'http://$host:$port';

  Map<String, Object> toStorage() => {'host': host, 'port': port};

  factory ConnectionConfig.fromStorage(Map<String, Object> v) => ConnectionConfig(
        host: (v['host'] as String?) ?? '',
        port: (v['port'] as num?)?.toInt() ?? 4096,
      );
}

class ConfigStore {
  static const _kHost = 'oc.host';
  static const _kPort = 'oc.port';

  Future<ConnectionConfig?> load() async {
    final p = await SharedPreferences.getInstance();
    final host = p.getString(_kHost);
    if (host == null || host.isEmpty) return null;
    return ConnectionConfig(host: host, port: p.getInt(_kPort) ?? 4096);
  }

  Future<void> save(ConnectionConfig c) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kHost, c.host);
    await p.setInt(_kPort, c.port);
  }
}
