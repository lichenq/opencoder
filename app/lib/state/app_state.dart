import 'dart:async';

import 'package:flutter/foundation.dart';
import '../api/client.dart';
import '../api/models.dart';
import '../api/sse.dart';
import '../config.dart';

class AppState extends ChangeNotifier {
  final ConfigStore store;
  final ApiClient Function(ConnectionConfig) clientFactory;
  final SseClient Function(String baseUrl, void Function(ServerEvent) onEvent,
      {void Function()? onReconnect}) sseFactory;

  AppState({
    required this.store,
    required this.clientFactory,
    required this.sseFactory,
  });

  ConnectionConfig? config;
  bool connected = false;
  bool connecting = false;
  bool reconnecting = false;
  String? error;
  List<Session> sessions = [];
  String? activeSessionId;
  List<Message> activeMessages = [];
  bool activeRunning = false;
  String activeAgent = 'build';
  String? activeModel;
  String? activeModelProvider;
  List<AgentInfo> agents = [];
  List<ProviderInfo> providers = [];
  List<PermissionRequest> pendingPermissions = [];
  List<QuestionRequest> pendingQuestions = [];

  late ApiClient _client;
  SseClient? _sse;
  Timer? _notifyTimer;

  void _notifySoon() {
    _notifyTimer?.cancel();
    _notifyTimer = Timer(const Duration(milliseconds: 80), () {
      _notifyTimer = null;
      notifyListeners();
    });
  }

  Future<void> load() async {
    config = await store.load();
    notifyListeners();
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
      final savedModel = await store.loadModel();
      if (savedModel != null) {
        activeModelProvider = savedModel.providerId;
        activeModel = savedModel.modelId;
      }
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
    _sse = sseFactory(baseUrl, handleEvent,
        onReconnect: () {
          reconnecting = true;
          notifyListeners();
        });
    _sse?.start();
  }

  void handleEvent(ServerEvent e) {
    final sessionId = e.properties['sessionID'] as String?;
    switch (e.type) {
      case 'server.connected':
        reconnecting = false;
        refreshSessions();
        if (activeSessionId != null) {
          _reloadActiveMessages(activeSessionId!);
          _restorePendingQuestions();
        }
        notifyListeners();
        break;
      case 'session.updated':
        if (sessionId == activeSessionId) {
          final info = e.properties['info'];
          if (info is Map) {
            final completed = info['time'] is Map
                ? (info['time']['completed'] != null)
                : info['completed'] != null;
            activeRunning = info['error'] == null && !completed;
            _notifySoon();
          }
        }
        break;
      case 'message.part.delta':
        if (sessionId == activeSessionId) {
          final messageID = e.properties['messageID'] as String?;
          final partID = e.properties['partID'] as String?;
          final field = e.properties['field'] as String?;
          final delta = e.properties['delta'] as String?;
          if (messageID != null &&
              partID != null &&
              field == 'text' &&
              delta != null) {
            _appendPartDelta(messageID, partID, delta);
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
      case 'message.created':
      case 'message.updated':
        if (sessionId == activeSessionId) {
          final info = e.properties['info'];
          if (info is Map && info['id'] is String) {
            final id = info['id'] as String;
            final idx = activeMessages.indexWhere((m) => m.id == id);
            if (idx < 0) {
              activeMessages.add(Message(
                  id: id,
                  role: info['role'] as String? ?? 'assistant',
                  parts: const []));
            } else {
              final m = activeMessages[idx];
              activeMessages[idx] = Message(
                  id: m.id,
                  role: info['role'] as String? ?? m.role,
                  parts: m.parts);
            }
            _notifySoon();
          }
        }
        break;
      case 'permission.updated':
      case 'permission.asked':
        final props = e.properties;
        final p = (props['permission'] is Map)
            ? props['permission'] as Map<String, dynamic>
            : (props['request'] is Map)
                ? props['request'] as Map<String, dynamic>
                : (props['id'] is String &&
                        props['sessionID'] is String &&
                        props['permission'] is String)
                    ? props
                    : null;
        if (p != null) {
          final pr = PermissionRequest.fromJson(p);
          if (pr.sessionID == activeSessionId) {
            pendingPermissions.removeWhere((x) => x.id == pr.id);
            pendingPermissions.add(pr);
            notifyListeners();
          }
        }
        break;
      case 'permission.replied':
        final rid = e.properties['requestID'] as String?;
        if (rid != null && pendingPermissions.any((x) => x.id == rid)) {
          pendingPermissions.removeWhere((x) => x.id == rid);
          notifyListeners();
        }
        break;
      case 'question.asked':
      case 'question.v2.asked':
        if (sessionId == activeSessionId) {
          final q = QuestionRequest.fromJson(e.properties);
          pendingQuestions.removeWhere((x) => x.id == q.id);
          pendingQuestions.add(q);
          notifyListeners();
        }
        break;
      case 'question.rejected':
      case 'question.v2.rejected':
      case 'question.replied':
      case 'question.v2.replied':
        final rid = e.properties['requestID'] as String?;
        if (rid != null && pendingQuestions.any((x) => x.id == rid)) {
          pendingQuestions.removeWhere((x) => x.id == rid);
          notifyListeners();
        }
        break;
      case 'session.error':
        error = '会话出错';
        notifyListeners();
        break;
    }
  }

  void _appendPartDelta(String messageID, String partID, String delta) {
    var idx = activeMessages.indexWhere((m) => m.id == messageID);
    if (idx < 0) {
      activeMessages
          .add(Message(id: messageID, role: 'assistant', parts: const []));
      idx = activeMessages.length - 1;
    }
    final msg = activeMessages[idx];
    final parts = [...msg.parts];
    final pIdx = parts.indexWhere((p) => p.id == partID);
    if (pIdx >= 0) {
      final p = parts[pIdx];
      parts[pIdx] = Part(
        id: p.id,
        type: p.type,
        messageID: p.messageID,
        text: (p.text ?? '') + delta,
        toolName: p.toolName,
        state: p.state,
        inputPreview: p.inputPreview,
        output: p.output,
      );
    } else {
      parts.add(Part(
          id: partID, type: 'text', messageID: messageID, text: delta));
    }
    activeMessages[idx] = Message(id: msg.id, role: msg.role, parts: parts);
    _notifySoon();
  }

  void _upsertPart(String sessionId, Part part) {
    var idx = activeMessages.indexWhere((m) => m.id == part.messageID);
    if (idx < 0) {
      activeMessages.add(Message(
          id: part.messageID, role: 'assistant', parts: const []));
      idx = activeMessages.length - 1;
    }
    final msg = activeMessages[idx];
    final parts = [...msg.parts];
    final pIdx = parts.indexWhere((p) => p.id == part.id);
    if (pIdx >= 0) {
      final old = parts[pIdx];
      final keepLongerText = old.text != null &&
          part.text != null &&
          old.text!.length > part.text!.length;
      parts[pIdx] = Part(
        id: part.id,
        type: part.type,
        messageID: part.messageID,
        text: keepLongerText ? old.text : part.text,
        toolName: part.toolName,
        state: part.state,
        inputPreview: part.inputPreview,
        output: part.output,
      );
    } else {
      parts.add(part);
    }
    activeMessages[idx] = Message(id: msg.id, role: msg.role, parts: parts);
    _notifySoon();
  }

  Future<void> _reloadActiveMessages(String id) async {
    try {
      final remote = await _client.sessionMessages(id);
      final localById = {for (final m in activeMessages) m.id: m};
      final merged = <Message>[];
      for (final r in remote) {
        final l = localById.remove(r.id);
        if (l == null) {
          merged.add(r);
          continue;
        }
        final partsById = <String, Part>{};
        for (final p in l.parts) {
          partsById[p.id] = p;
        }
        for (final p in r.parts) {
          final existing = partsById[p.id];
          partsById[p.id] =
              existing == null ? p : _betterPart(existing, p);
        }
        merged.add(Message(
            id: r.id,
            role: r.role,
            parts: partsById.values.toList()));
      }
      merged.addAll(localById.values);
      activeMessages = merged;
      activeRunning = _isLastAssistantIncomplete();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _restorePendingQuestions() async {
    try {
      final all = await _client.listPendingQuestions();
      pendingQuestions =
          all.where((q) => q.sessionID == activeSessionId).toList();
      notifyListeners();
    } catch (_) {}
  }

  static Part _betterPart(Part a, Part b) {
    final advA = _partAdvance(a);
    final advB = _partAdvance(b);
    if (advA != advB) return advA > advB ? a : b;
    final lenA = (a.text?.length ?? 0) + (a.output?.length ?? 0);
    final lenB = (b.text?.length ?? 0) + (b.output?.length ?? 0);
    return lenA >= lenB ? a : b;
  }

  static int _partAdvance(Part p) => switch (p.state) {
        PartState.completed || PartState.error => 2,
        PartState.running => 1,
        _ => 0,
      };

  Future<void> refreshSessions() async {
    if (!connected) return;
    try {
      final all = await _client.listSessions();
      // Subagent sessions carry parentID; archived ones have time.archived.
      // Match TUI/Web UI: only list root, non-archived sessions.
      sessions = all.where((s) => s.isRootVisible).toList()
        ..sort((a, b) => b.timeCreate.compareTo(a.timeCreate));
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
    pendingQuestions = [];
    notifyListeners();
    try {
      activeMessages = await _client.sessionMessages(id);
      activeRunning = _isLastAssistantIncomplete();
      notifyListeners();
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      notifyListeners();
    }
    _restorePendingQuestions();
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
    pendingQuestions = [];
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

  Future<bool> send(String text) async {
    if (!connected || activeSessionId == null) return false;
    final sid = activeSessionId!;
    try {
      await _client.sendPrompt(sid, text,
          agent: activeAgent,
          modelID: activeModel,
          modelProvider: activeModelProvider);
      activeRunning = true;
      notifyListeners();
      return true;
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      notifyListeners();
      return false;
    }
  }

  void setAgent(String name) {
    activeAgent = name;
    notifyListeners();
  }

  void setModel(String providerId, String modelId) {
    activeModel = modelId;
    activeModelProvider = providerId;
    store.saveModel(ModelConfig(providerId: providerId, modelId: modelId));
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

  Future<void> answer(QuestionRequest q, List<List<String>> answers) async {
    try {
      await _client.replyQuestion(q.sessionID, q.id, answers);
      pendingQuestions.removeWhere((x) => x.id == q.id);
      notifyListeners();
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      notifyListeners();
    }
  }

  Future<void> reject(QuestionRequest q) async {
    try {
      await _client.rejectQuestion(q.sessionID, q.id);
      pendingQuestions.removeWhere((x) => x.id == q.id);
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
    reconnecting = false;
    sessions = [];
    closeSession();
    notifyListeners();
  }
}
