import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/errors/feedback_issue.dart';
import '../../../ui/components/mv2_page_header.dart';
import '../../../ui/components/mv2_page_scaffold.dart';
import '../../composer/application/image_picker_gateway.dart';
import '../../composer/application/image_picker_providers.dart';
import '../../../design_system/effects/mv2_glass.dart';
import '../../../design_system/theme/mv2_theme.dart';
import '../../../ui/components/mv2_settings_row.dart';
import '../../../ui/components/mv2_selection_sheet.dart';
import '../application/settings_providers.dart';

class FeedbackPage extends ConsumerStatefulWidget {
  const FeedbackPage({super.key});
  @override
  ConsumerState<FeedbackPage> createState() => _FeedbackPageState();
}

class _FeedbackPageState extends ConsumerState<FeedbackPage> {
  static const _email = 'rwecho@live.com';
  String _kind = '反馈问题';
  String _area = '首页';
  final _detail = TextEditingController();
  bool _sending = false;
  Mv2PickedImage? _image;
  @override
  void dispose() {
    _detail.dispose();
    super.dispose();
  }

  void _notice(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _pick() async {
    try {
      final photo = await ref.read(imagePickerProvider).pickImage();
      if (mounted && photo != null) setState(() => _image = photo);
    } catch (_) {
      _notice('无法打开相册，请检查相册权限。');
    }
  }

  Future<void> _export(String system) async {
    if (_sending) return;
    final body = _detail.text.trim();
    if (body.isEmpty) {
      _notice('请先填写问题或建议。');
      return;
    }
    final title = 'MV2 · $_kind · $_area';
    final content = [title, body, system].join('\n\n');
    final photo = _image;
    FocusScope.of(context).unfocus();
    setState(() => _sending = true);
    try {
      if (photo == null) {
        final uri = Uri(
          scheme: 'mailto',
          path: _email,
          query:
              'subject=${Uri.encodeComponent(title)}&body=${Uri.encodeComponent(content)}',
        );
        if (!await launchUrl(uri)) await _fallback(content);
      } else {
        final box = context.findRenderObject() as RenderBox;
        final result = await SharePlus.instance.share(
          ShareParams(
            subject: title,
            text: content,
            files: [XFile.fromData(photo.bytes, name: photo.filename)],
            fileNameOverrides: [photo.filename],
            sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
          ),
        );
        if (result.status == ShareResultStatus.unavailable) {
          await _fallback(content);
        }
      }
    } catch (_) {
      await _fallback(content);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _fallback(String content) async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 24, 20, 12),
              child: Text('未能打开邮件或分享应用，可稍后手动发送。'),
            ),
            ListTile(
              title: const Text(_email),
              trailing: const Icon(Icons.copy_outlined),
              onTap: () async {
                await Clipboard.setData(const ClipboardData(text: _email));
                if (sheet.mounted) Navigator.pop(sheet);
                _notice('邮箱已复制');
              },
            ),
            ListTile(
              title: const Text('复制反馈文字'),
              trailing: const Icon(Icons.copy_outlined),
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: content));
                if (sheet.mounted) Navigator.pop(sheet);
                _notice('反馈文字已复制');
              },
            ),
          ],
        ),
      ),
    );
  }

  void _choose(
    String title,
    List<String> options,
    String value,
    ValueChanged<String> update,
  ) {
    FocusScope.of(context).unfocus();
    showMv2SelectionSheet<String>(
      context: context,
      title: title,
      options: options,
      selected: value,
      labelOf: (v) => v,
      onSelected: (v) {
        if (mounted) setState(() => update(v));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final environment = ref.watch(feedbackEnvironmentProvider);
    final issue = FeedbackIssue.recent;
    final system = environment.value == null
        ? null
        : [
            environment.requireValue,
            if (issue != null) '最近的错误类别 · $issue',
          ].join('\n');
    final photo = _image;
    final note = context.text.metadata.copyWith(color: colors.textSecondary);
    return Mv2PageScaffold(
      header: Mv2SecondaryHeader(
        title: '意见反馈',
        onBack: () => context.pop(),
        actions: [
          ValueListenableBuilder(
            valueListenable: _detail,
            builder: (_, value, _) => TextButton(
              onPressed: system == null || _sending || value.text.trim().isEmpty
                  ? null
                  : () => _export(system),
              child: const Text('发送'),
            ),
          ),
        ],
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          Mv2Surface(
            shadowed: false,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _detail,
                  minLines: 5,
                  maxLines: 9,
                  maxLength: 1000,
                  style: context.text.body.copyWith(color: colors.textPrimary),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    contentPadding: EdgeInsets.zero,
                    isDense: true,
                    counterText: '',
                    hintText: _kind == '反馈问题' ? '请描述你遇到的问题…' : '希望增加什么功能？',
                    hintStyle: context.text.body.copyWith(
                      color: colors.textTertiary,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (photo == null)
                      Tooltip(
                        message: '添加截图',
                        child: Material(
                          color: colors.background,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            onTap: _pick,
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox.square(
                              dimension: 68,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.add_rounded,
                                    size: 24,
                                    color: colors.textSecondary,
                                  ),
                                  Text('截图', style: note),
                                ],
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.memory(
                              photo.bytes,
                              height: 76,
                              width: 76,
                              fit: BoxFit.cover,
                            ),
                          ),
                          Positioned(
                            right: 0,
                            top: 0,
                            child: IconButton.filled(
                              tooltip: '移除截图',
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.black54,
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(Icons.close, size: 17),
                              onPressed: () => setState(() => _image = null),
                            ),
                          ),
                        ],
                      ),
                    const Spacer(),
                    ValueListenableBuilder(
                      valueListenable: _detail,
                      builder: (_, value, _) => Text(
                        '${value.text.characters.length}/1000',
                        style: note,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Mv2SettingsGroup(
            topGap: 16,
            children: [
              Mv2SettingsRow(
                label: '反馈类型',
                value: _kind,
                onTap: () => _choose(
                  '反馈类型',
                  const ['反馈问题', '功能建议'],
                  _kind,
                  (v) => _kind = v,
                ),
              ),
              Mv2SettingsRow(
                label: '相关页面',
                showDivider: false,
                value: _area,
                onTap: () => _choose(
                  '相关页面',
                  const [
                    '首页',
                    '节点',
                    '主题与回复',
                    '用户主页',
                    '登录',
                    '消息',
                    '赞助与兑换',
                    '设置',
                    '其他',
                  ],
                  _area,
                  (v) => _area = v,
                ),
              ),
            ],
          ),
          if (environment.hasError)
            Row(
              children: [
                const SizedBox(width: 8),
                Expanded(child: Text('反馈暂时无法发送，请重试。', style: note)),
                TextButton(
                  onPressed: () {
                    ref.invalidate(appVersionProvider);
                    ref.invalidate(feedbackEnvironmentProvider);
                  },
                  child: const Text('重试'),
                ),
              ],
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
            child: Text('请勿填写密码、验证码或 Cookie，请遮挡截图中的隐私信息。', style: note),
          ),
          if (photo != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: SelectableText('发送时请选择邮件应用，收件人填 $_email', style: note),
            ),
        ],
      ),
    );
  }
}
