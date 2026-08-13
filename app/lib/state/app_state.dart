import 'package:flutter/foundation.dart';
import '../api/client.dart';
import '../api/models.dart';
import '../api/sse.dart';
import '../config.dart';

class AppState extends ChangeNotifier {
  final ConfigStore store;
  final ApiClient Function(ConnectionConfig) clientFactory;
  final SseClient Function(String baseUrl, void Function(ServerEvent) onEvent)
      sseFactory;

  AppState({
    required this.store,
    required this.clientFactory,
    required this.sseFactory,
  });

  ConnectionConfig? config;
  bool connected = false;
  bool connecting = false;
  String? error;
  List<Session> sessions = [];
  String? activeSessionId;
  List<Message> activeMessages = [];
  bool activeRunning = false;
  String activeAgent = 'build';
  String? activeModel;
  List<AgentInfo> agents = [];
  List<ProviderInfo> providers = [];
  List<PermissionRequest> pendingPermissions = [];

  late ApiClient _client;
  SseClient? _sse;

  Future<void> load() async {
    config = await store.load();
  }

  Future<bool> connect(String host, int port) async {
    connecting = true;
    error = null;
    notifyListeners();
    final cfg = ConnectionConfig(host: host, port: port);
    final c = clientFactory(cfg);
    try {
      await c.health();
      config = cfg;
      await store.save(cfg);
      _client = c;
      connected = true;
      _startSse(cfg.baseUrl);
      await refreshSessions();
      await refreshAgentsAndProviders();
      connecting = false;
      notifyListeners();
      return true;
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      connecting = false;
      notifyListeners();
      return false;
    }
  }

  void _startSse(String baseUrl) {
    _sse?.stop();
    _sse = sseFactory(baseUrl, handleEvent);
    _sse?.start();
  }

  void handleEvent(ServerEvent e) {
    final sessionId = e.properties['sessionID'] as String?;
    switch (e.type) {
      case 'session.updated':
        if (sessionId == activeSessionId) {
          final info = e.properties['info'];
          if (info is Map) {
            final completed = info['time'] is Map
                ? (info['time']['completed'] != null)
                : info['completed'] != null;
            activeRunning = info['error'] == null && !completed;
            notifyListeners();
          }
        }
        break;
      case 'message.part.updated':
        if (sessionId == activeSessionId) {
          final part = e.properties['part'];
          if (part is Map && part['messageID'] != null) {
            _upsertPart(sessionId!,
                Part.fromJson(part as Map<String, dynamic>));
          }
        }
        break;
      case 'message.updated':
        if (sessionId == activeSessionId) {
          final info = e.properties['info'];
          if (info is Map && info['id'] is String) {
            final id = info['id'] as String;
            if (activeMessages.every((m) => m.id != id)) {
              activeMessages.add(Message(
                  id: id,
                  role: info['role'] as String? ?? 'assistant',
                  parts: const []));
              notifyListeners();
            }
          }
        }
        break;
      case 'permission.updated':
        final p = e.properties['permission'] ?? e.properties['request'];
        if (p is Map && p['id'] is String) {
          final pr = PermissionRequest.fromJson(p as Map<String, dynamic>);
          pendingPermissions.removeWhere((x) => x.id == pr.id);
          pendingPermissions.add(pr);
          notifyListeners();
        }
        break;
      case 'session.error':
        error = '会话出错';
        notifyListeners();
        break;
    }
  }

  void _upsertPart(String sessionId, Part part) {
    final idx = activeMessages.indexWhere((m) => m.id == part.messageID);
    if (idx < 0) return;
    final msg = activeMessages[idx];
    final parts = [...msg.parts];
    final pIdx = parts.indexWhere((p) => p.id == part.id);
    if (pIdx >= 0) {
      parts[pIdx] = part;
    } else {
      parts.add(part);
    }
    activeMessages[idx] = Message(id: msg.id, role: msg.role, parts: parts);
    notifyListeners();
  }

  Future<void> refreshSessions() async {
    if (!connected) return;
    try {
      sessions = await _client.listSessions();
      sessions.sort((a, b) => b.timeCreate.compareTo(a.timeCreate));
      notifyListeners();
    } catch (_) {}
  }

  Future<void> refreshAgentsAndProviders() async {
    if (!connected) return;
    try {
      agents = await _client.listAgents();
      providers = await _client.listProviders();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> openSession(String id) async {
    activeSessionId = id;
    activeMessages = [];
    activeRunning = false;
    pendingPermissions = [];
    notifyListeners();
    try {
      activeMessages = await _client.sessionMessages(id);
      activeRunning = _isLastAssistantIncomplete();
      notifyListeners();
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      notifyListeners();
    }
  }

  bool _isLastAssistantIncomplete() {
    if (activeMessages.isEmpty) return false;
    for (final m in activeMessages.reversed) {
      if (m.role != 'assistant') continue;
      return !m.parts.any((p) => p.type == 'step-finish');
    }
    return false;
  }

  void closeSession() {
    activeSessionId = null;
    activeMessages = [];
    activeRunning = false;
    pendingPermissions = [];
    notifyListeners();
  }

  Future<void> createSession() async {
    if (!connected) return;
    try {
      final s = await _client.createSession();
      sessions.insert(0, s);
      notifyListeners();
      await openSession(s.id);
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      notifyListeners();
    }
  }

  Future<void> deleteSession(String id) async {
    if (!connected) return;
    try {
      await _client.deleteSession(id);
      sessions.removeWhere((s) => s.id == id);
      if (activeSessionId == id) closeSession();
      notifyListeners();
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      notifyListeners();
    }
  }

  Future<void> send(String text) async {
    if (!connected || activeSessionId == null) return;
    final sid = activeSessionId!;
    try {
      await _client.sendPrompt(sid, text,
          agent: activeAgent, modelID: activeModel);
      activeRunning = true;
      notifyListeners();
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      notifyListeners();
    }
  }

  void setAgent(String name) {
    activeAgent = name;
    notifyListeners();
  }

  Future<void> abort() async {
    if (activeSessionId == null) return;
    try {
      await _client.abort(activeSessionId!);
    } catch (_) {}
    activeRunning = false;
    notifyListeners();
  }

  Future<void> reply(PermissionRequest p, PermissionResponse r) async {
    try {
      await _client.replyPermission(p.sessionID, p.id, r);
      pendingPermissions.removeWhere((x) => x.id == p.id);
      notifyListeners();
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      notifyListeners();
    }
  }

  void disconnect() {
    _sse?.stop();
    _sse = null;
    connected = false;
    sessions = [];
    closeSession();
    notifyListeners();
  }
}
