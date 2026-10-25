import 'dart:convert';
import 'dart:typed_data';

enum PartState { pending, running, completed, error, unknown }

String partStateName(PartState s) => switch (s) {
      PartState.pending => 'pending',
      PartState.running => 'running',
      PartState.completed => 'completed',
      PartState.error => 'error',
      PartState.unknown => 'unknown',
    };

enum PermissionResponse { once, always, reject }

String permissionResponseName(PermissionResponse r) => switch (r) {
      PermissionResponse.once => 'once',
      PermissionResponse.always => 'always',
      PermissionResponse.reject => 'reject',
    };

class Session {
  final String id;
  final String title;
  final String agent;
  final String? modelID;
  final String? parentID;
  final int timeCreate;
  final int? timeUpdate;
  final int? timeArchived;

  Session({
    required this.id,
    required this.title,
    required this.agent,
    this.modelID,
    this.parentID,
    required this.timeCreate,
    this.timeUpdate,
    this.timeArchived,
  });

  /// Top-level, non-archived sessions shown in the session list (TUI/Web UI parity).
  bool get isRootVisible => parentID == null && timeArchived == null;

  factory Session.fromJson(Map<String, dynamic> json) {
    final time = json['time'];
    final created = time is Map ? time['created'] : json['timeCreate'];
    final updated = time is Map ? time['updated'] : json['timeUpdate'];
    final archived = time is Map ? time['archived'] : json['timeArchived'];
    final model = json['model'];
    return Session(
      id: json['id'] as String? ?? '',
      title: (json['title'] as String?) ?? '',
      agent: (json['agent'] as String?) ?? 'build',
      modelID: model is Map ? (model['id'] as String?) : json['modelID'] as String?,
      parentID: json['parentID'] as String?,
      timeCreate: (created as num?)?.toInt() ?? 0,
      timeUpdate: (updated as num?)?.toInt(),
      timeArchived: (archived as num?)?.toInt(),
    );
  }
}

class Part {
  final String id;
  final String type;
  final String messageID;
  final String? text;
  final String? toolName;
  final PartState state;
  final String? inputPreview;
  final String? output;
  final String? mime;
  final String? filename;
  final String? url;

  Part({
    required this.id,
    required this.type,
    required this.messageID,
    this.text,
    this.toolName,
    this.state = PartState.unknown,
    this.inputPreview,
    this.output,
    this.mime,
    this.filename,
    this.url,
  });

  Part copyWith({String? text, PartState? state}) => Part(
        id: id,
        type: type,
        messageID: messageID,
        text: text ?? this.text,
        toolName: toolName,
        state: state ?? this.state,
        inputPreview: inputPreview,
        output: output,
        mime: mime,
        filename: filename,
        url: url,
      );

  factory Part.fromJson(Map<String, dynamic> json) {
    final state = json['state'];
    final status = state is Map ? state['status'] as String? : null;
    final input = state is Map ? state['input'] : null;
    final output = state is Map ? state['output'] : null;
    return Part(
      id: json['id'] as String? ?? '',
      type: json['type'] as String? ?? 'unknown',
      messageID: json['messageID'] as String? ?? '',
      text: json['text'] as String?,
      toolName: json['tool'] as String?,
      state: switch (status) {
        'pending' => PartState.pending,
        'running' => PartState.running,
        'completed' => PartState.completed,
        'error' => PartState.error,
        _ => PartState.unknown,
      },
      inputPreview: input is String
          ? input
          : input is Map ? jsonEncode(input) : null,
      output: output is String
          ? output
          : output is Map ? jsonEncode(output) : null,
      mime: json['mime'] as String?,
      filename: json['filename'] as String?,
      url: json['url'] as String?,
    );
  }
}

class Message {
  final String id;
  final String role;
  final List<Part> parts;

  /// 消息创建时间（毫秒），用于本地合并时排序；实时占位消息可为 null。
  final int? timeCreated;

  /// v2 assistant 消息完成时间；为 null 表示仍在流式生成中。
  final int? timeCompleted;

  Message(
      {required this.id,
      required this.role,
      required this.parts,
      this.timeCreated,
      this.timeCompleted});

  /// v2 消息结构：{id, type: assistant|user|idle, time:{created,completed}, content:[{type,text,time}]}。
  factory Message.fromJson(Map<String, dynamic> json) {
    final type = json['type'] as String? ?? 'assistant';
    final role = type == 'idle' ? 'assistant' : type;
    final id = json['id'] as String? ?? '';
    final time = json['time'];
    final content = (json['content'] as List?) ?? const [];
    final parts = <Part>[];
    var idx = 0;
    for (final c in content) {
      final cm = c as Map<String, dynamic>;
      final ctype = cm['type'] as String? ?? 'text';
      // 推理块暂不进渲染列表
      if (ctype == 'reasoning') continue;
      if (ctype == 'tool') {
        final state = cm['state'] is Map ? cm['state'] as Map : const {};
        final status = state['status'] as String?;
        final input = state['input'];
        final contentList =
            state['content'] is List ? state['content'] as List : const [];
        final outputText = contentList
            .whereType<Map>()
            .map((x) => x['text'])
            .whereType<String>()
            .join('\n');
        parts.add(Part(
          id: cm['id'] as String? ?? '$id-$idx',
          type: 'tool',
          messageID: id,
          toolName: cm['name'] as String?,
          state: switch (status) {
            'pending' => PartState.pending,
            'running' => PartState.running,
            'completed' => PartState.completed,
            'error' => PartState.error,
            _ => PartState.unknown,
          },
          inputPreview: input is String
              ? input
              : input is Map ? jsonEncode(input) : null,
          output: outputText.isNotEmpty
              ? outputText
              : state['output'] is String ? state['output'] as String : null,
        ));
        idx++;
        continue;
      }
      final ct = cm['time'] is Map ? (cm['time'] as Map)['completed'] : null;
      final explicitStatus = cm['state'] is Map
          ? (cm['state'] as Map)['status'] as String?
          : null;
      parts.add(Part(
        id: cm['id'] as String? ?? '$id-$idx',
        type: ctype,
        messageID: id,
        text: cm['text'] as String?,
        state: switch (explicitStatus ?? (ct != null ? 'completed' : 'running')) {
          'pending' => PartState.pending,
          'running' => PartState.running,
          'completed' => PartState.completed,
          'error' => PartState.error,
          _ => PartState.unknown,
        },
        mime: cm['mime'] as String?,
        filename: (cm['name'] ?? cm['filename']) as String?,
        url: (cm['data'] ?? cm['url']) as String?,
      ));
      idx++;
    }
    return Message(
      id: id,
      role: role,
      parts: parts,
      timeCreated: time is Map ? (time['created'] as num?)?.toInt() : null,
      timeCompleted: time is Map ? (time['completed'] as num?)?.toInt() : null,
    );
  }
}

class ServerEvent {
  final String id;
  final String type;
  final Map<String, dynamic> properties;

  ServerEvent({required this.id, required this.type, required this.properties});

  /// v2 事件结构为 {id, type, data, location, durable}，业务字段在 data。
  factory ServerEvent.fromJson(Map<String, dynamic> json) => ServerEvent(
        id: json['id'] as String? ?? '',
        type: json['type'] as String? ?? '',
        properties: ((json['data'] as Map?) ?? const {})
            .cast<String, dynamic>(),
      );
}

class PermissionRequest {
  final String id;
  final String sessionID;
  final String permission;
  final List<String> patterns;
  final Map<String, dynamic> metadata;
  final List<String> always;

  PermissionRequest({
    required this.id,
    required this.sessionID,
    required this.permission,
    required this.patterns,
    required this.metadata,
    required this.always,
  });

  /// v2 键名兼容：permission→action、patterns→resources、always→save、metadata→source。
  factory PermissionRequest.fromJson(Map<String, dynamic> json) =>
      PermissionRequest(
        id: json['id'] as String? ?? '',
        sessionID: json['sessionID'] as String? ?? '',
        permission: (json['permission'] ?? json['action']) as String? ?? '',
        patterns: ((json['patterns'] ?? json['resources']) as List?)
                ?.cast<String>() ??
            const [],
        metadata: ((json['metadata'] ?? json['source']) as Map?)
                ?.cast<String, dynamic>() ??
            const {},
        always: ((json['always'] ?? json['save']) as List?)?.cast<String>() ??
            const [],
      );
}

class AgentInfo {
  final String name;
  final String description;

  AgentInfo({required this.name, required this.description});

  factory AgentInfo.fromJson(Map<String, dynamic> json) => AgentInfo(
        name: json['name'] as String? ?? '',
        description: json['description'] as String? ?? '',
      );
}

class ProviderInfo {
  final String id;
  final List<String> models;

  ProviderInfo({required this.id, this.models = const []});

  factory ProviderInfo.fromJson(Map<String, dynamic> json) {
    final models = json['models'];
    return ProviderInfo(
      id: json['id'] as String? ?? '',
      models: models is Map
          ? models.keys.cast<String>().toList()
          : const [],
    );
  }
}

class QuestionOption {
  final String label;
  final String description;

  QuestionOption({required this.label, required this.description});

  factory QuestionOption.fromJson(Map<String, dynamic> json) => QuestionOption(
        label: json['label'] as String? ?? '',
        description: json['description'] as String? ?? '',
      );
}

class Question {
  final String question;
  final String header;
  final List<QuestionOption> options;
  final bool multiple;
  final bool custom;

  /// v2 form field key（如 q0），提交回答时作为 answer 的键。
  final String key;

  Question({
    required this.question,
    required this.header,
    required this.options,
    this.multiple = false,
    this.custom = false,
    this.key = '',
  });

  factory Question.fromJson(Map<String, dynamic> json) => Question(
        question: json['question'] as String? ?? '',
        header: json['header'] as String? ?? '',
        options: ((json['options'] as List?) ?? const [])
            .map((e) => QuestionOption.fromJson(e as Map<String, dynamic>))
            .toList(),
        multiple: json['multiple'] == true,
        custom: json['custom'] == true,
        key: json['key'] as String? ?? '',
      );
}

class PendingAttachment {
  static const int maxBytes = 10 * 1024 * 1024;

  final Uint8List bytes;
  final String mime;
  final String filename;

  PendingAttachment(
      {required this.bytes, required this.mime, required this.filename});

  int get size => bytes.length;

  String get dataUrl => 'data:$mime;base64,${base64Encode(bytes)}';

  /// 超过 maxBytes 返回 null，调用方据此拒绝该附件。
  static PendingAttachment? create(
      Uint8List bytes, String filename, String mime) {
    if (bytes.length > maxBytes) return null;
    return PendingAttachment(bytes: bytes, mime: mime, filename: filename);
  }
}

String mimeFromFilename(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  const map = {
    'png': 'image/png',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'gif': 'image/gif',
    'webp': 'image/webp',
    'bmp': 'image/bmp',
    'heic': 'image/heic',
    'pdf': 'application/pdf',
    'txt': 'text/plain',
    'md': 'text/markdown',
    'csv': 'text/csv',
    'html': 'text/html',
    'json': 'application/json',
    'xml': 'application/xml',
    'yaml': 'text/yaml',
    'yml': 'text/yaml',
    'zip': 'application/zip',
  };
  return map[ext] ?? 'application/octet-stream';
}

class QuestionRequest {
  final String id;
  final String sessionID;
  final List<Question> questions;

  QuestionRequest({
    required this.id,
    required this.sessionID,
    required this.questions,
  });

  factory QuestionRequest.fromJson(Map<String, dynamic> json) =>
      QuestionRequest(
        id: json['id'] as String? ?? '',
        sessionID: json['sessionID'] as String? ?? '',
        questions: ((json['questions'] as List?) ?? const [])
            .map((e) => Question.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// v2.1.4 question 工具经 form 机制交互：
/// 事件 form.created / form.replied / form.cancelled，
/// 接口 GET /session/:id/form、POST .../form/:id/reply、DELETE .../form/:id。
class FormField {
  final String key;
  final String title;
  final String description;
  final String type; // "string" | "multiselect"
  final List<QuestionOption> options;
  final bool custom;

  FormField({
    required this.key,
    required this.title,
    required this.description,
    required this.type,
    required this.options,
    required this.custom,
  });

  factory FormField.fromJson(Map<String, dynamic> json) => FormField(
        key: json['key'] as String? ?? '',
        title: json['title'] as String? ?? '',
        description: json['description'] as String? ?? '',
        type: json['type'] as String? ?? 'string',
        options: ((json['options'] as List?) ?? const [])
            .map((e) => QuestionOption.fromJson(e as Map<String, dynamic>))
            .toList(),
        custom: json['custom'] == true,
      );

  Question toQuestion() => Question(
        question: description,
        header: title,
        options: options,
        multiple: type == 'multiselect',
        custom: custom,
        key: key,
      );
}

class FormDetail {
  final String id;
  final String sessionID;
  final String title;
  final List<FormField> fields;

  FormDetail({
    required this.id,
    required this.sessionID,
    required this.title,
    required this.fields,
  });

  factory FormDetail.fromJson(Map<String, dynamic> json) => FormDetail(
        id: json['id'] as String? ?? '',
        sessionID: json['sessionID'] as String? ?? '',
        title: json['title'] as String? ?? '',
        fields: ((json['fields'] as List?) ?? const [])
            .map((e) => FormField.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  /// form → 既有 QuestionRequest / QuestionSheet UI。
  QuestionRequest toQuestionRequest() => QuestionRequest(
        id: id,
        sessionID: sessionID,
        questions: [for (var i = 0; i < fields.length; i++) fields[i].toQuestion()],
      );
}

extension QuestionRequestAnswer on QuestionRequest {
  /// 构造 v2 form reply 的 answer 负载。
  ///
  /// 服务端契约（v2.1.4 实测）：multiselect 字段→字符串数组（可含自由文本）；
  /// string 字段→标量字符串；空值键必须整个省略，发空数组会 400
  /// （FormInvalidAnswerError: Expected string for form field）。
  Map<String, dynamic> answerPayload(List<List<String>> answers) {
    final payload = <String, dynamic>{};
    for (var i = 0; i < questions.length && i < answers.length; i++) {
      final values = answers[i];
      if (values.isEmpty) continue;
      final key = questions[i].key.isNotEmpty ? questions[i].key : 'q$i';
      payload[key] = questions[i].multiple ? values : values.first;
    }
    return payload;
  }
}
