import 'dart:async';

import 'package:flutter/foundation.dart';
import '../api/client.dart';
import '../api/models.dart';
import '../api/sse.dart';
import '../config.dart';
import 'session_cache.dart';

class AppState extends ChangeNotifier {
  final ConfigStore store;
  final ApiClient Function(ConnectionConfig) clientFactory;
  final SseClient Function(ConnectionConfig cfg, void Function(ServerEvent) onEvent,
      {void Function()? onReconnect}) sseFactory;
  final SessionCache cache;

  AppState({
    required this.store,
    required this.clientFactory,
    required this.sseFactory,
    SessionCache? cache,
  }) : cache = cache ?? SessionCache();

  ConnectionConfig? config;
  bool connected = false;
  bool connecting = false;
  bool reconnecting = false;
  String? error;
  List<Session> sessions = [];
  String? activeSessionId;
  List<Message> activeMessages = [];
  bool activeLoading = false;
  bool activeRunning = false;
  String activeAgent = 'build';
  String? activeModel;
  String? activeModelProvider;
  List<AgentInfo> agents = [];
  List<ProviderInfo> providers = [];
  List<PermissionRequest> pendingPermissions = [];
  List<QuestionRequest> pendingQuestions = [];
  PendingAttachment? pendingAttachment;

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

  Future<bool> connect(String host, int port, String password) async {
    connecting = true;
    error = null;
    notifyListeners();
    final cfg = ConnectionConfig(host: host, port: port, password: password);
    final c = clientFactory(cfg);
    try {
      await c.health();
      config = cfg;
      await store.save(cfg);
      _client = c;
      connected = true;
      _startSse(cfg);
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

  void _startSse(ConnectionConfig cfg) {
    _sse?.stop();
    _sse = sseFactory(cfg, handleEvent,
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
        }
        notifyListeners();
        break;
      case 'session.created':
        refreshSessions();
        break;
      case 'session.text.started':
        if (sessionId == activeSessionId) {
          final mid = e.properties['assistantMessageID'] as String?;
          if (mid != null) {
            _ensureAssistantMessage(mid);
            _notifySoon();
          }
        }
        break;
      case 'session.text.delta':
        if (sessionId == activeSessionId) {
          final mid = e.properties['assistantMessageID'] as String?;
          final ordinal = (e.properties['ordinal'] as num?)?.toInt() ?? 0;
          final delta = e.properties['delta'] as String?;
          if (mid != null && delta != null) {
            _ensureAssistantMessage(mid);
            _appendPartDelta(mid, 'text-$ordinal', delta);
          }
        }
        break;
      case 'session.text.ended':
        if (sessionId == activeSessionId) {
          final mid = e.properties['assistantMessageID'] as String?;
          final ordinal = (e.properties['ordinal'] as num?)?.toInt() ?? 0;
          final text = e.properties['text'] as String?;
          if (mid != null) {
            _upsertPart(
                sessionId!,
                Part(
                    id: 'text-$ordinal',
                    type: 'text',
                    messageID: mid,
                    text: text,
                    state: PartState.completed));
          }
        }
        break;
      case 'session.step.started':
      case 'session.execution.started':
        if (sessionId == activeSessionId) {
          activeRunning = true;
          _notifySoon();
        }
        break;
      case 'session.execution.succeeded':
      case 'session.execution.failed':
      case 'session.execution.interrupted':
        if (sessionId == activeSessionId) {
          activeRunning = false;
          _notifySoon();
          _reloadActiveMessages(sessionId!);
        }
        break;
      case 'permission.asked':
      case 'permission.updated':
        final props = e.properties;
        final p = (props['permission'] is Map)
            ? props['permission'] as Map<String, dynamic>
            : (props['request'] is Map)
                ? props['request'] as Map<String, dynamic>
                : (props['id'] is String &&
                        props['sessionID'] is String &&
                        (props['permission'] is String ||
                            props['action'] is String))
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
      case 'permission.rejected':
        final rid = e.properties['requestID'] as String?;
        if (rid != null && pendingPermissions.any((x) => x.id == rid)) {
          pendingPermissions.removeWhere((x) => x.id == rid);
          notifyListeners();
        }
        break;
      case 'form.created':
        final f = e.properties['form'];
        if (f is Map) {
          final fd =
              FormDetail.fromJson(Map<String, dynamic>.from(f));
          if (fd.sessionID == activeSessionId) {
            pendingQuestions.removeWhere((x) => x.id == fd.id);
            pendingQuestions.add(fd.toQuestionRequest());
            notifyListeners();
          }
        }
        break;
      case 'form.replied':
      case 'form.cancelled':
        final fid = e.properties['id'] as String?;
        if (fid != null && pendingQuestions.any((x) => x.id == fid)) {
          pendingQuestions.removeWhere((x) => x.id == fid);
          notifyListeners();
        }
        break;
      case 'session.error':
        error = '会话出错';
        notifyListeners();
        break;
    }
  }

  void _ensureAssistantMessage(String mid) {
    final idx = activeMessages.indexWhere((m) => m.id == mid);
    if (idx < 0) {
      activeMessages.add(Message(
          id: mid, role: 'assistant', timeCreated: null, parts: const []));
    }
  }

  void _appendPartDelta(String messageID, String partID, String delta) {
    var idx = activeMessages.indexWhere((m) => m.id == messageID);
    if (idx < 0) {
      activeMessages.add(Message(
          id: messageID, role: 'assistant', timeCreated: null, parts: const []));
      idx = activeMessages.length - 1;
    }
    final msg = activeMessages[idx];
    final parts = [...msg.parts];
    final pIdx = parts.indexWhere((p) => p.id == partID);
    if (pIdx >= 0) {
      final p = parts[pIdx];
      parts[pIdx] = p.copyWith(text: (p.text ?? '') + delta);
    } else {
      parts.add(Part(
          id: partID, type: 'text', messageID: messageID, text: delta));
    }
    activeMessages[idx] = Message(
        id: msg.id,
        role: msg.role,
        timeCreated: msg.timeCreated,
        parts: parts);
    _notifySoon();
  }

  void _upsertPart(String sessionId, Part part) {
    var idx = activeMessages.indexWhere((m) => m.id == part.messageID);
    if (idx < 0) {
      activeMessages.add(Message(
          id: part.messageID,
          role: 'assistant',
          timeCreated: null,
          parts: const []));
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
      parts[pIdx] = part.copyWith(text: keepLongerText ? old.text : part.text);
    } else {
      parts.add(part);
    }
    activeMessages[idx] = Message(
        id: msg.id,
        role: msg.role,
        timeCreated: msg.timeCreated,
        parts: parts);
    _notifySoon();
  }

  Future<void> _reloadActiveMessages(String id) async {
    try {
      final remote = await _client.sessionMessages(id);
      activeMessages = _mergeMessages(activeMessages, remote);
      activeRunning = _isLastAssistantIncomplete();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _restorePendingQuestions() async {
    try {
      final forms = await _client.listForms(activeSessionId!);
      pendingQuestions = forms
          .map((f) => f.toQuestionRequest())
          .where((q) => q.sessionID == activeSessionId)
          .toList();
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

  /// 本地(缓存/实时累积)与远端按 id 合并、按时间排序。
  /// limit 窗口滑动后本地残留的旧消息必须归位，不能简单追加尾部。
  static List<Message> _mergeMessages(
      List<Message> local, List<Message> remote) {
    final localById = {for (final m in local) m.id: m};
    final merged = <Message>[];
    for (final r in remote) {
      final l = localById.remove(r.id);
      final partsById = <String, Part>{};
      for (final p in l?.parts ?? const <Part>[]) {
        partsById[p.id] = p;
      }
      for (final p in r.parts) {
        final existing = partsById[p.id];
        partsById[p.id] = existing == null ? p : _betterPart(existing, p);
      }
      merged.add(Message(
          id: r.id,
          role: r.role,
          timeCreated: r.timeCreated ?? l?.timeCreated,
          parts: partsById.values.toList()));
    }
    merged.addAll(localById.values);
    merged.sort(_byTime);
    return merged;
  }

  static int _byTime(Message a, Message b) {
    final at = a.timeCreated;
    final bt = b.timeCreated;
    if (at == null || bt == null) {
      return at == null && bt == null ? 0 : (at == null ? 1 : -1);
    }
    return at.compareTo(bt);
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
    activeLoading = true;
    pendingPermissions = [];
    pendingQuestions = [];
    pendingAttachment = null;
    notifyListeners();
    final cached = await cache.load(id);
    if (activeSessionId == id && cached != null && cached.isNotEmpty) {
      activeMessages = cached;
      activeRunning = _isLastAssistantIncomplete();
      notifyListeners();
    }
    try {
      // 只拉最近消息：大会话全量可达十几 MB，弱网下会超时导致空白页
      final remote = await _client.sessionMessages(id, limit: 50);
      if (activeSessionId == id) {
        activeMessages = _mergeMessages(cached ?? const [], remote);
        activeRunning = _isLastAssistantIncomplete();
        notifyListeners();
        await cache.save(id, activeMessages);
      }
    } catch (e) {
      // 缓存已渲染时拉取失败不打断浏览，下次打开自愈
      if (activeSessionId == id && (cached == null || cached.isEmpty)) {
        error = e is ApiException ? e.message : '$e';
        notifyListeners();
      }
    } finally {
      if (activeSessionId == id) {
        activeLoading = false;
        notifyListeners();
      }
    }
    _restorePendingQuestions();
  }

  bool _isLastAssistantIncomplete() {
    if (activeMessages.isEmpty) return false;
    for (final m in activeMessages.reversed) {
      if (m.role != 'assistant') continue;
      return m.timeCompleted == null;
    }
    return false;
  }

  void closeSession() {
    activeSessionId = null;
    activeMessages = [];
    activeRunning = false;
    activeLoading = false;
    pendingPermissions = [];
    pendingQuestions = [];
    pendingAttachment = null;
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
      await cache.delete(id);
      if (activeSessionId == id) closeSession();
      notifyListeners();
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      notifyListeners();
    }
  }

  Future<bool> send(String text, {PendingAttachment? attachment}) async {
    if (!connected || activeSessionId == null) return false;
    final sid = activeSessionId!;
    try {
      // v2 的 agent/model 不在 prompt body 里，发送前单独设置（静默失败）。
      if (activeModel != null && activeModel!.isNotEmpty) {
        try {
          await _client.setSessionModel(
              sid, activeModelProvider ?? '', activeModel!);
        } catch (_) {}
      }
      if (activeAgent.isNotEmpty) {
        try {
          await _client.setSessionAgent(sid, activeAgent);
        } catch (_) {}
      }
      final userMsg = await _client.sendPrompt(sid, text, attachment: attachment);
      if (userMsg != null) {
        final idx = activeMessages.indexWhere((m) => m.id == userMsg.id);
        if (idx < 0) activeMessages.add(userMsg);
      }
      activeRunning = true;
      pendingAttachment = null;
      notifyListeners();
      return true;
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      notifyListeners();
      return false;
    }
  }

  void setAttachment(PendingAttachment? a) {
    pendingAttachment = a;
    notifyListeners();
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
      final payload = {
        for (var i = 0; i < q.questions.length; i++)
          (q.questions[i].key.isNotEmpty ? q.questions[i].key : 'q$i'):
              answers[i],
      };
      await _client.replyForm(q.sessionID, q.id, payload);
      pendingQuestions.removeWhere((x) => x.id == q.id);
      notifyListeners();
    } catch (e) {
      error = e is ApiException ? e.message : '$e';
      notifyListeners();
    }
  }

  Future<void> reject(QuestionRequest q) async {
    try {
      await _client.cancelForm(q.sessionID, q.id, message: '用户拒绝回答');
    } catch (_) {}
    pendingQuestions.removeWhere((x) => x.id == q.id);
    notifyListeners();
  }

  void disconnect() {
    _sse?.stop();
    _sse = null;
    connected = false;
    reconnecting = false;
    sessions = [];
    pendingAttachment = null;
    closeSession();
    notifyListeners();
  }
}
