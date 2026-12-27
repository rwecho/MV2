import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../design_system/theme/mv2_theme.dart';
import '../../../design_system/tokens/mv2_radius.dart';
import '../../../design_system/tokens/mv2_spacing.dart';
import '../../../ui/components/mv2_page_header.dart';
import '../../../ui/components/mv2_page_scaffold.dart';
import '../../../ui/components/mv2_settings_row.dart';
import '../../profile/application/app_promotion.dart';
import '../application/settings_providers.dart';

/// 关于 MV2 — app identity plus the project's policy links.
class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final appVersion = ref.watch(appVersionProvider).value ?? '…';

    return Mv2PageScaffold(
      header: Mv2SecondaryHeader(title: '关于 MV2', onBack: () => context.pop()),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          Mv2Spacing.pageNarrow,
          0,
          Mv2Spacing.pageNarrow,
          Mv2Spacing.x8,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // ------------------------------------------------- 应用标识
            Padding(
              padding: const EdgeInsets.only(top: Mv2Spacing.x6),
              child: Column(
                children: <Widget>[
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: colors.accent,
                      borderRadius: Mv2Radius.allLg,
                    ),
                    child: Icon(
                      Icons.code_rounded,
                      size: 32,
                      color: colors.accentContrast,
                    ),
                  ),
                  const SizedBox(height: Mv2Spacing.x4),
                  Text(
                    'MV2',
                    style: context.text.pageTitle.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '版本 $appVersion',
                    style: context.text.metadata.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: Mv2Spacing.x4),
                  Text(
                    'V2EX 第三方客户端',
                    textAlign: TextAlign.center,
                    style: context.text.body.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: Mv2Spacing.x2),
                  Text(
                    '内容来自 V2EX，搜索由 sov2ex 提供',
                    textAlign: TextAlign.center,
                    style: context.text.metadata.copyWith(
                      color: colors.textTertiary,
                    ),
                  ),
                ],
              ),
            ),

            Mv2SettingsGroup(
              children: [
                Material(
                  type: MaterialType.transparency,
                  child: ExpansionTile(
                    title: Text('本版更新', style: context.text.itemTitle),
                    children: const [
                      Padding(
                        padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: Text(
                          '首页可添加常用节点，双击当前分类回顶。点「继续读」回到上次阅读的位置，点用户名查看公开主题和回复。',
                        ),
                      ),
                    ],
                  ),
                ),
                if (AppPromotion.onStorePlatform)
                  Mv2SettingsRow(
                    label: '给 MV2 评分',
                    icon: Icons.star_outline,
                    onTap: () => AppPromotion.requestReview(context),
                  ),
                Mv2SettingsRow(
                  label: '赞助 MV2 或恢复购买',
                  icon: Icons.favorite_outline,
                  onTap: () => context.push('/pro'),
                  showDivider: false,
                ),
              ],
            ),

            // ----------------------------------------------------- 相关链接
            Mv2SettingsGroup(
              badge: '相关链接',
              children: <Widget>[
                Mv2SettingsRow(
                  label: 'GitHub',
                  icon: Icons.code_rounded,
                  onTap: () => _openExternal(_githubUrl),
                  showDivider: false,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- helpers

/// Project repository.
const String _githubUrl = 'https://github.com/rwecho/V2ex.Maui2';

/// Opens an external page in the OS browser (never an in-app webview).
Future<void> _openExternal(String url) async {
  await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}
