import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../api/models.dart';
import '../state/app_state.dart';
import '../widgets/attachment_chip.dart';
import '../widgets/message_bubble.dart';
import '../widgets/permission_sheet.dart';
import '../widgets/question_sheet.dart';

class ChatScreen extends StatefulWidget {
  final AppState state;
  const ChatScreen({super.key, required this.state});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    final att = widget.state.pendingAttachment;
    if (text.isEmpty && att == null) return;
    _input.clear();
    final ok = await widget.state.send(text, attachment: att);
    if (!mounted) return;
    if (!ok) {
      _input.text = text;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(widget.state.error ?? '发送失败')));
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  static const int _maxBytes = 10 * 1024 * 1024;

  void _attach() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(
            leading: const Icon(Icons.photo_library),
            title: const Text('相册'),
            onTap: () {
              Navigator.pop(ctx);
              _pickImage(ImageSource.gallery);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera),
            title: const Text('相机'),
            onTap: () {
              Navigator.pop(ctx);
              _pickImage(ImageSource.camera);
            },
          ),
          ListTile(
            leading: const Icon(Icons.folder),
            title: const Text('文件'),
            onTap: () {
              Navigator.pop(ctx);
              _pickFile();
            },
          ),
        ]),
      ),
    );
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final x = await ImagePicker().pickImage(source: source);
      if (x == null) return;
      if (await x.length() > _maxBytes) {
        _toastOverflow();
        return;
      }
      final bytes = await x.readAsBytes();
      _applyAttachment(bytes, x.name, x.mimeType);
    } catch (_) {
      _toastReadFail();
    }
  }

  Future<void> _pickFile() async {
    try {
      final f = await FilePicker.pickFile();
      if (f == null) return;
      final size = f.lengthSync() ?? await f.length() ?? 0;
      if (size > _maxBytes) {
        _toastOverflow();
        return;
      }
      final bytes = await f.readAsBytes();
      _applyAttachment(bytes, f.name, null);
    } catch (_) {
      _toastReadFail();
    }
  }

  void _applyAttachment(Uint8List bytes, String name, String? mime) {
    final a = PendingAttachment.create(
        bytes, name, mime ?? mimeFromFilename(name));
    if (!mounted) return;
    if (a == null) {
      _toastOverflow();
      return;
    }
    widget.state.setAttachment(a);
  }

  void _toastOverflow() {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('附件超过 10MB 上限')));
  }

  void _toastReadFail() {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('附件读取失败')));
  }

  void _chooseOptions() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text('Agent',
                  style: Theme.of(ctx).textTheme.titleSmall),
            ),
            for (final a in widget.state.agents)
              ListTile(
                dense: true,
                title: Text(a.name),
                trailing: widget.state.activeAgent == a.name
                    ? const Icon(Icons.check)
                    : null,
                onTap: () {
                  widget.state.setAgent(a.name);
                  Navigator.pop(ctx);
                },
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text('Model',
                  style: Theme.of(ctx).textTheme.titleSmall),
            ),
            for (final m in _allModels())
              ListTile(
                dense: true,
                title: Text(m.$2),
                subtitle: Text(m.$1),
                trailing: widget.state.activeModel == m.$2 &&
                        widget.state.activeModelProvider == m.$1
                    ? const Icon(Icons.check)
                    : null,
                onTap: () {
                  widget.state.setModel(m.$1, m.$2);
                  Navigator.pop(ctx);
                },
              ),
          ],
        ),
      ),
    );
  }

  List<(String, String)> _allModels() {
    final set = <(String, String)>{};
    for (final p in widget.state.providers) {
      for (final m in p.models) {
        set.add((p.id, m));
      }
    }
    final list = set.toList()
      ..sort((a, b) {
        final c = a.$1.compareTo(b.$1);
        return c != 0 ? c : a.$2.compareTo(b.$2);
      });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    final pending = st.pendingPermissions.isNotEmpty
        ? st.pendingPermissions.last
        : null;
    final question = st.pendingQuestions.isNotEmpty
        ? st.pendingQuestions.last
        : null;
    _scrollToBottom();
    return Scaffold(
      appBar: AppBar(
        title: Text(st.activeSessionId ?? '会话',
            maxLines: 1, overflow: TextOverflow.ellipsis),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: st.closeSession,
        ),
        actions: [
          if (st.activeRunning)
            TextButton.icon(
              onPressed: st.abort,
              icon: const Icon(Icons.stop),
              label: const Text('停止'),
            ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: st.activeLoading && st.activeMessages.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: st.activeMessages.length,
                  itemBuilder: (context, i) =>
                      MessageBubble(message: st.activeMessages[i]),
                ),
        ),
        if (question != null)
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: QuestionSheet(
              request: question,
              onAnswer: (answers) async {
                final ok = await st.answer(question, answers);
                if (!ok && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content:
                          Text(st.error ?? '提交失败')));
                }
              },
              onReject: () => st.reject(question),
            ),
          ),
        if (pending != null)
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: PermissionSheet(
              request: pending,
              onReply: (r) => st.reply(pending, r),
            ),
          ),
        ListenableBuilder(
          listenable: st,
          builder: (context, _) => _inputBar(context),
        ),
      ]),
    );
  }

  Widget _inputBar(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Column(children: [
          if (widget.state.pendingAttachment != null)
            AttachmentChip(
              attachment: widget.state.pendingAttachment!,
              onRemove: () => widget.state.setAttachment(null),
            ),
          Row(children: [
            IconButton(
              icon: const Icon(Icons.tune),
              tooltip: 'Agent / Model',
              onPressed: (widget.state.agents.isEmpty &&
                      _allModels().isEmpty)
                  ? null
                  : _chooseOptions,
            ),
            IconButton(
              icon: const Icon(Icons.attach_file),
              tooltip: '添加附件',
              onPressed: _attach,
            ),
            Expanded(
              child: TextField(
                controller: _input,
                minLines: 1,
                maxLines: 4,
                decoration: const InputDecoration(
                  hintText: '输入消息…',
                  isDense: true,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(20))),
                ),
                onSubmitted: (_) => _send(),
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              icon: const Icon(Icons.send),
              onPressed: _send,
            ),
          ]),
        ]),
      ),
    );
  }
}
