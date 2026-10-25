import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class ConnectionConfig {
  final String host;
  final int port;

  /// opencode v2 server 强制 HTTP Basic Auth，用户名固定 opencode。
  final String username;
  final String password;

  ConnectionConfig({
    required this.host,
    this.port = 4096,
    this.username = 'opencode',
    this.password = '',
  });

  String get baseUrl => 'http://$host:$port';

  /// 密码为空时不带认证头（兼容未开启认证的 v1 服务）。
  String get authHeader => password.isEmpty
      ? ''
      : 'Basic ${base64Encode(utf8.encode('$username:$password'))}';

  Map<String, Object> toStorage() => {
        'host': host,
        'port': port,
        'username': username,
        'password': password,
      };

  factory ConnectionConfig.fromStorage(Map<String, Object> v) =>
      ConnectionConfig(
        host: (v['host'] as String?) ?? '',
        port: (v['port'] as num?)?.toInt() ?? 4096,
        username: (v['username'] as String?) ?? 'opencode',
        password: (v['password'] as String?) ?? '',
      );
}

class ModelConfig {
  final String providerId;
  final String modelId;

  ModelConfig({required this.providerId, required this.modelId});
}

class ConfigStore {
  static const _kHost = 'oc.host';
  static const _kPort = 'oc.port';
  static const _kUsername = 'oc.username';
  static const _kPassword = 'oc.password';
  static const _kModelProvider = 'oc.modelProvider';
  static const _kModelId = 'oc.modelId';

  Future<ConnectionConfig?> load() async {
    final p = await SharedPreferences.getInstance();
    final host = p.getString(_kHost);
    if (host == null || host.isEmpty) return null;
    return ConnectionConfig(
      host: host,
      port: p.getInt(_kPort) ?? 4096,
      username: p.getString(_kUsername) ?? 'opencode',
      password: p.getString(_kPassword) ?? '',
    );
  }

  Future<ModelConfig?> loadModel() async {
    final p = await SharedPreferences.getInstance();
    final provider = p.getString(_kModelProvider);
    final model = p.getString(_kModelId);
    if (provider == null || provider.isEmpty || model == null) return null;
    return ModelConfig(providerId: provider, modelId: model);
  }

  Future<void> saveModel(ModelConfig m) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kModelProvider, m.providerId);
    await p.setString(_kModelId, m.modelId);
  }

  Future<void> save(ConnectionConfig c) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kHost, c.host);
    await p.setInt(_kPort, c.port);
    await p.setString(_kUsername, c.username);
    await p.setString(_kPassword, c.password);
  }
}
