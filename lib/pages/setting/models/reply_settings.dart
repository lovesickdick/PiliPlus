import 'dart:io' show File, Platform;

import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/grpc/reply.dart';
import 'package:PiliPlus/models/common/reply/reply_sort_type.dart';
import 'package:PiliPlus/pages/common/reply/auto_reply_controller.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/pages/setting/widgets/slider_dialog.dart';
import 'package:PiliPlus/pages/video/reply/widgets/reply_item_grpc.dart';
import 'package:PiliPlus/utils/avatar_frame_utils.dart';
import 'package:PiliPlus/utils/comment_text_processor.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide RefreshIndicator;

List<SettingsModel> get replySettings => [
  const SwitchModel(
    title: '显示视频评论',
    leading: Icon(MdiIcons.commentTextOutline),
    setKey: SettingBoxKey.showVideoReply,
    defaultVal: true,
  ),
  const SwitchModel(
    title: '显示番剧评论',
    leading: Icon(MdiIcons.commentTextOutline),
    setKey: SettingBoxKey.showBangumiReply,
    defaultVal: true,
  ),
  NormalModel(
    title: '评论折叠行数',
    subtitle: '0行为不折叠',
    leading: const Icon(Icons.compress),
    getTrailing: (theme) => Text(
      '${ReplyItemGrpc.replyLengthLimit}行',
      style: theme.textTheme.titleSmall,
    ),
    onTap: _showReplyLengthDialog,
  ),
  const SwitchModel(
    title: '记录评论',
    leading: Icon(Icons.message_outlined),
    setKey: SettingBoxKey.saveReply,
    defaultVal: true,
    needReboot: true,
  ),
  const SwitchModel(
    title: '发评反诈',
    subtitle: '发送评论后检查评论是否可见',
    leading: Icon(CustomIcons.shield_reply),
    setKey: SettingBoxKey.enableCommAntifraud,
    defaultVal: true,
  ),
  if (Platform.isAndroid)
    const SwitchModel(
      title: '使用xposed发评反诈',
      leading: Icon(
        FontAwesomeIcons.b,
        size: 22,
      ),
      setKey: SettingBoxKey.biliSendCommAntifraud,
      defaultVal: false,
    ),
  SwitchModel(
    title: '屏蔽带货评论',
    leading: const Icon(CustomIcons.shopping_bag_not_interested),
    setKey: SettingBoxKey.antiGoodsReply,
    defaultVal: false,
    onChanged: (value) => ReplyGrpc.antiGoodsReply = value,
  ),
  const NormalModel(
    title: '屏蔽评论@数量',
    getSubtitle: _replyAtBlockSubtitle,
    leading: Icon(Icons.pin_outlined),
    onTap: _showReplyAtBlockDialog,
  ),
  const SwitchModel(
    title: '屏蔽只包含@的评论',
    leading: Icon(Icons.alternate_email),
    setKey: SettingBoxKey.blockAtOnlyReply,
    onChanged: _onBlockAtOnlyReplyChanged,
  ),
  const SwitchModel(
    title: '屏蔽复制简介评论',
    leading: Icon(Icons.summarize),
    setKey: SettingBoxKey.filterIntro,
    defaultVal: false,
  ),
  getBanWordModel(
    title: '评论关键词过滤',
    key: SettingBoxKey.banWordForReply,
    onChanged: (value) {
      ReplyGrpc.replyRegExp = value;
      ReplyGrpc.enableFilter = value.pattern.isNotEmpty;
    },
  ),
  NormalModel(
    title: 'IP属地显示格式',
    getSubtitle: _ipLocationFormatSubtitle,
    leading: const Icon(Icons.location_on_outlined),
    onTap: _showIpLocationFormatDialog,
  ),
  SwitchModel(
    title: '指定用户头像框',
    subtitle: '仅评论区，按用户名匹配替换头像框',
    leading: const Icon(Icons.account_circle_outlined),
    setKey: SettingBoxKey.enableAvatarFrame,
    defaultVal: false,
    onChanged: (value) => AvatarFrameUtils.init(),
  ),
  SwitchModel(
    title: '头像灰度',
    subtitle: '头像框用户的头像转为黑白',
    leading: const Icon(Icons.invert_colors),
    setKey: SettingBoxKey.enableAvatarGrayscale,
    defaultVal: true,
    onChanged: (value) => AvatarFrameUtils.init(),
  ),
  NormalModel(
    title: '头像框设置',
    subtitle: '指定用户名 / 缩放 / 自定义图片',
    getSubtitle: _avatarFrameSubtitle,
    leading: const Icon(Icons.image_outlined),
    onTap: _showAvatarFrameDialog,
  ),
  NormalModel(
    title: '线程式评论折叠阈值',
    getSubtitle: () => '当前：「${Pref.foldDepth}」，0为不折叠',
    leading: const Icon(Icons.compress),
    onTap: _showReplyDepthDialog,
  ),
  SwitchModel(
    title: '评论区搜索关键词',
    subtitle: '展示评论区搜索关键词',
    leading: const Icon(Icons.search_outlined),
    setKey: SettingBoxKey.enableWordRe,
    defaultVal: false,
    onChanged: (value) => ReplyItemGrpc.enableWordRe = value,
  ),
  const SwitchModel(
    title: '默认展示评论区',
    subtitle: '在视频详情页默认切换至评论区页（仅Tab型布局）',
    leading: Icon(Icons.mode_comment_outlined),
    setKey: SettingBoxKey.defaultShowComment,
    defaultVal: false,
  ),
  PopupModel(
    title: '评论展示',
    leading: const Icon(Icons.whatshot_outlined),
    value: () => Pref.replySortType,
    items: ReplySortType.values.take(2),
    onSelected: (value, setState) => GStorage.setting
        .put(SettingBoxKey.replySortType, value.index)
        .whenComplete(setState),
  ),
  PopupModel(
    title: '楼中楼评论展示',
    leading: const Icon(Icons.subdirectory_arrow_right_outlined),
    value: () => Pref.reply2SortType,
    items: ReplySortType.values.take(2),
    onSelected: (value, setState) => GStorage.setting
        .put(SettingBoxKey.reply2SortType, value.index)
        .whenComplete(setState),
  ),
];

/// 自动发评论相关设置，归属外层独立的「自动评论」菜单
List<SettingsModel> get autoReplySettings => [
  const SwitchModel(
    title: '刷置顶自动',
    subtitle: '评论区定时抢前排，需在评论区点按钮启动',
    leading: Icon(Icons.push_pin_outlined),
    setKey: SettingBoxKey.autoTopEnabled,
    defaultVal: false,
  ),
  SwitchModel(
    title: '竞评显示',
    subtitle: '评论区下方左侧显示运行状态栏与开启/暂停按钮',
    leading: const Icon(Icons.monitor_outlined),
    setKey: SettingBoxKey.autoTopShowBar,
    defaultVal: false,
    onChanged: (value) => AutoReplyController.showStatusBar.value = value,
  ),
  NormalModel(
    title: '刷置顶设置',
    subtitle: '对手昵称 / 探针数 / 删旧 / 图片 / 文本',
    getSubtitle: _autoTopSubtitle,
    leading: const Icon(Icons.settings_outlined),
    onTap: _showAutoTopDialog,
  ),
  NormalModel(
    title: '定时/循环发送',
    subtitle: '每天定时 / 按间隔循环 / 补评（前3无我则发），复用刷置顶配置',
    getSubtitle: _autoSendSubtitle,
    leading: const Icon(Icons.schedule_outlined),
    onTap: _showAutoSendDialog,
  ),
  const SwitchModel(
    title: '发评默认新增表情',
    subtitle: '输入框的「新增表情」开关默认位置',
    leading: Icon(Icons.emoji_emotions_outlined),
    setKey: SettingBoxKey.replyAddEmoji,
    defaultVal: false,
  ),
  NormalModel(
    title: '随机表情方案',
    subtitle: '多套方案，每行一套：名称=[表情] [表情]',
    getSubtitle: _emojiSchemesSubtitle,
    leading: const Icon(Icons.emoji_emotions_outlined),
    onTap: _showEmojiSchemesDialog,
  ),
  NormalModel(
    title: '激活表情方案',
    subtitle: '选择当前使用哪一套',
    getSubtitle: _activeEmojiSchemeSubtitle,
    leading: const Icon(Icons.check_circle_outline_rounded),
    onTap: _showActiveEmojiSchemeDialog,
  ),
  NormalModel(
    title: '和谐字同义替换',
    subtitle: '每行一组：原词 同义词（空格分隔）',
    getSubtitle: _harmonyWordsSubtitle,
    leading: const Icon(Icons.enhance_photo_translate_outlined),
    onTap: _showHarmonyWordsDialog,
  ),
];

String _ipLocationFormatSubtitle() {
  final format = Pref.ipLocationFormat;
  return format.isEmpty ? '默认：• <ip>（<ip> 代表归属地）' : '当前：$format';
}

void _showIpLocationFormatDialog(BuildContext context, VoidCallback setState) {
  String format = Pref.ipLocationFormat;
  final controller = TextEditingController(text: format);
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      constraints: Style.dialogFixedConstraints,
      title: const Text('IP属地显示格式'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '用 <ip> 代表真实归属地。例：填「ip归属地:<ip>」显示「ip归属地:广东」；留空恢复默认。',
          ),
          const SizedBox(height: 12),
          TextField(
            autofocus: true,
            controller: controller,
            decoration: const InputDecoration(
              hintText: 'ip归属地:<ip>',
              border: OutlineInputBorder(),
            ),
            onChanged: (value) => format = value,
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: Get.back, child: const Text('取消')),
        TextButton(
          onPressed: () {
            Get.back();
            GStorage.setting.put(
              SettingBoxKey.ipLocationFormat,
              format.trim(),
            );
            setState();
            SmartDialog.showToast('已保存');
          },
          child: const Text('保存'),
        ),
      ],
    ),
  );
}

/// 定时/循环发送入口副标题
String _autoSendSubtitle() {
  const labels = ['仅竞评触发', '每天定时', '循环间隔', '补评'];
  final mode = Pref.autoSendMode;
  final modeLabel = mode >= 0 && mode < labels.length ? labels[mode] : '仅竞评触发';
  return switch (mode) {
    1 => '$modeLabel ${Pref.autoSendTime}',
    2 => '$modeLabel 每${Pref.autoTopIntervalSec}s',
    3 => '$modeLabel 每${Pref.autoReportCheckSec}s检查',
    _ => modeLabel,
  };
}

void _showAutoSendDialog(BuildContext context, VoidCallback setState) {
  int mode = Pref.autoSendMode;
  String time = Pref.autoSendTime;
  String checkSecStr = Pref.autoReportCheckSec.toString();
  final timeController = TextEditingController(text: time);
  final checkSecController = TextEditingController(text: checkSecStr);

  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      constraints: Style.dialogFixedConstraints,
      title: const Text('定时/循环发送'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('发送内容/图片/表情/删旧/间隔均复用「刷置顶设置」。四种模式互斥，互不叠加。'),
            const SizedBox(height: 12),
            ListTile(
              title: const Text('发送模式'),
              subtitle: Text(const [
                '仅竞评触发（原逻辑：对手优先/新子回复/掉出前列才发）',
                '每天定时（到设定时刻发一条，依赖 App 前台存活）',
                '循环间隔（每轮间隔 + 轮数上限，复用刷置顶配置）',
                '补评（当前视频评论区前3无我的评论时补发一条）',
              ][mode]),
              onTap: () async {
                final result = await showDialog<int>(
                  context: context,
                  builder: (context) => SelectDialog<int>(
                    title: '发送模式',
                    value: mode,
                    values: const [
                      (0, '仅竞评触发'),
                      (1, '每天定时'),
                      (2, '循环间隔'),
                      (3, '补评（前3无我则发）'),
                    ],
                  ),
                );
                if (result != null) {
                  mode = result;
                  setState();
                }
              },
            ),
            Padding(
              padding: const .only(top: 12),
              child: TextField(
                controller: timeController,
                decoration: const InputDecoration(
                  labelText: '每天定时时刻（HH:mm）',
                  hintText: '如：20:00',
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) => time = value,
              ),
            ),
            const SizedBox(height: 16),
            const Text('补评设置', style: TextStyle(fontWeight: FontWeight.w500)),
            Padding(
              padding: const .only(top: 8),
              child: TextField(
                controller: checkSecController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: '补评检查间隔（秒，最小 30，默认 180）',
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) => checkSecStr = value,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: Get.back, child: const Text('取消')),
        TextButton(
          child: const Text('保存'),
          onPressed: () {
            final parts = time.split(':');
            final h = int.tryParse(parts.first);
            final m = parts.length > 1 ? int.tryParse(parts[1]) : 0;
            if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
              SmartDialog.showToast('时刻格式无效，应为 HH:mm（如 20:00）');
              return;
            }
            final normalized = '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
            final checkSec = int.tryParse(checkSecStr) ?? 180;
            final modeChanged = Pref.autoSendMode != mode;
            GStorage.setting
              ..put(SettingBoxKey.autoSendMode, mode)
              ..put(SettingBoxKey.autoSendTime, normalized)
              ..put(SettingBoxKey.autoReportCheckSec, checkSec < 30 ? 30 : checkSec);
            // 改模式立即停止一切运行，杜绝跨模式残留
            if (modeChanged) AutoReplyController.stopAll();
            Get.back();
            setState();
            SmartDialog.showToast('已保存：${const ['仅竞评触发', '每天定时', '循环间隔', '补评'][mode]}${mode == 1 ? ' $normalized' : ''}');
          },
        ),
      ],
    ),
  );
}

String _autoTopSubtitle() {
  final rival = Pref.autoTopRivalName;
  final rivalPart = rival.isEmpty ? '未设对手' : '对手:$rival';
  final pool = Pref.autoTopTexts.split(RegExp(r'[\r\n]+')).where((e) => e.trim().isNotEmpty).length;
  final textCount = pool > 0 ? pool : (Pref.autoTopCommentText.trim().isEmpty ? 0 : 1);
  final emojiPart = Pref.autoTopAddEmoji
      ? '表情${Pref.autoTopEmojiMin}~${Pref.autoTopEmojiMax}'
      : '无表情';
  final loopPart = Pref.autoTopLoopCount == 0 ? '无限轮' : '${Pref.autoTopLoopCount}轮';
  return '$rivalPart · $textCount文本 · $emojiPart · $loopPart · 间隔${Pref.autoTopIntervalSec}s';
}

void _showAutoTopDialog(BuildContext context, VoidCallback setState) {
  // ---- 文本与触发 ----
  String rival = Pref.autoTopRivalName;
  String texts = Pref.autoTopTexts.isEmpty
      ? Pref.autoTopCommentText
      : Pref.autoTopTexts;
  String probeStr = Pref.autoTopProbeCount.toString();
  String intervalStr = Pref.autoTopIntervalSec.toString();
  String loopStr = Pref.autoTopLoopCount.toString();
  String rivalTopNStr = Pref.autoTopRivalTopN.toString();
  String subMinLenStr = Pref.autoTopSubMinLen.toString();

  // ---- 表情 ----
  bool addEmoji = Pref.autoTopAddEmoji;
  String emojis = Pref.autoTopEmojis;
  String emojiMinStr = Pref.autoTopEmojiMin.toString();
  String emojiMaxStr = Pref.autoTopEmojiMax.toString();

  // ---- 发评与删旧 ----
  bool deleteOld = Pref.autoTopDeleteOld;
  String delIntervalStr = Pref.autoTopDeleteIntervalMs.toString();
  bool byLatest = Pref.autoTopByLatest;
  bool bySubReply = Pref.autoTopBySubReply;
  bool attachImage = Pref.autoTopAttachImage;
  String imagePath = Pref.autoTopImagePath;

  final rivalController = TextEditingController(text: rival);
  final textsController = TextEditingController(text: texts);
  final probeController = TextEditingController(text: probeStr);
  final intervalController = TextEditingController(text: intervalStr);
  final loopController = TextEditingController(text: loopStr);
  final rivalTopNController = TextEditingController(text: rivalTopNStr);
  final subMinLenController = TextEditingController(text: subMinLenStr);
  final emojisController = TextEditingController(text: emojis);
  final emojiMinController = TextEditingController(text: emojiMinStr);
  final emojiMaxController = TextEditingController(text: emojiMaxStr);
  final delIntervalController = TextEditingController(text: delIntervalStr);

  Widget numField(
    String label,
    String suffix,
    TextEditingController c,
    ValueChanged<String> onChanged,
  ) => Padding(
    padding: const .only(top: 12),
    child: TextField(
      controller: c,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(labelText: label, suffixText: suffix, border: const OutlineInputBorder()),
      onChanged: onChanged,
    ),
  );

  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      constraints: Style.dialogFixedConstraints,
      title: const Text('刷置顶设置'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: rivalController,
              decoration: const InputDecoration(
                labelText: '竞争对手昵称包含（子串匹配，留空不生效）',
                hintText: '如：想养一只小黑猫',
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => rival = value,
            ),
            Padding(
              padding: const .only(top: 12),
              child: TextField(
                controller: textsController,
                maxLines: 6,
                minLines: 3,
                decoration: const InputDecoration(
                  labelText: '发评文本池（每行一条，每次随机抽一条）',
                  hintText: '第一行文本\n第二行文本\n第三行文本',
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) => texts = value,
              ),
            ),
            numField('探针：读前 N 个昵称看是否有自己（默认 3）', '条', probeController, (v) => probeStr = v),
            numField('循环间隔（秒，最小 5，默认 300）', '秒', intervalController, (v) => intervalStr = v),
            numField('总轮数上限（0=无限，默认 600）', '轮', loopController, (v) => loopStr = v),
            const SizedBox(height: 16),
            const Text('触发条件', style: TextStyle(fontWeight: FontWeight.w500)),
            StatefulBuilder(
              builder: (context, dialogSetState) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(child: Text('req2 对手优先触发')),
                      Switch(value: byLatest, onChanged: (v) => dialogSetState(() => byLatest = v)),
                    ],
                  ),
                  if (byLatest)
                    numField('req2 扫描"最新"前 N 个昵称（默认 10）', '条', rivalTopNController, (v) => rivalTopNStr = v),
                  Row(
                    children: [
                      const Expanded(child: Text('req1 新子回复触发')),
                      Switch(value: bySubReply, onChanged: (v) => dialogSetState(() => bySubReply = v)),
                    ],
                  ),
                  if (bySubReply)
                    numField('子回复去@前缀后长度阈值（默认 3）', '字', subMinLenController, (v) => subMinLenStr = v),
                  const SizedBox(height: 16),
                  const Text('随机表情', style: TextStyle(fontWeight: FontWeight.w500)),
                  Row(
                    children: [
                      const Expanded(child: Text('文本尾部追加随机表情防重复')),
                      Switch(value: addEmoji, onChanged: (v) => dialogSetState(() => addEmoji = v)),
                    ],
                  ),
                  if (addEmoji) ...[
                    Padding(
                      padding: const .only(top: 12),
                      child: TextField(
                        controller: emojisController,
                        decoration: const InputDecoration(
                          labelText: '表情候选（空格分隔）',
                          hintText: '[吃瓜] [嗑瓜子] [点赞]',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (value) => emojis = value,
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(child: numField('最少', '个', emojiMinController, (v) => emojiMinStr = v)),
                        const SizedBox(width: 12),
                        Expanded(child: numField('最多', '个', emojiMaxController, (v) => emojiMaxStr = v)),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  const Text('发布与清理', style: TextStyle(fontWeight: FontWeight.w500)),
                  Row(
                    children: [
                      const Expanded(child: Text('触发后删除自己的旧评论')),
                      Switch(value: deleteOld, onChanged: (v) => dialogSetState(() => deleteOld = v)),
                    ],
                  ),
                  if (deleteOld)
                    numField('删旧间隔（毫秒，默认 1500，防-509）', 'ms', delIntervalController, (v) => delIntervalStr = v),
                  Row(
                    children: [
                      const Expanded(child: Text('发评附加图片')),
                      Switch(value: attachImage, onChanged: (v) => dialogSetState(() => attachImage = v)),
                    ],
                  ),
                  if (attachImage) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            imagePath.isEmpty ? '未选择图片（将纯文本发布）' : path.basename(imagePath),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            final result = await FilePicker.pickFile(
                              type: .custom,
                              allowedExtensions: const ['png', 'jpg', 'jpeg'],
                            );
                            if (result == null) return;
                            try {
                              final dir = await getApplicationDocumentsDirectory();
                              final target = '${dir.path}${Platform.pathSeparator}auto_top_image.png';
                              await File(result.xFile.path).copy(target);
                              dialogSetState(() => imagePath = target);
                            } catch (e) {
                              SmartDialog.showToast('选择失败：$e');
                            }
                          },
                          child: const Text('选择图片'),
                        ),
                        if (imagePath.isNotEmpty)
                          TextButton(
                            onPressed: () => dialogSetState(() => imagePath = ''),
                            child: const Text('清除'),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: Get.back,
          child: Text('取消', style: TextStyle(color: ColorScheme.of(context).outline)),
        ),
        TextButton(
          onPressed: () {
            int parse(String s, int fallback, int min) {
              final v = int.tryParse(s) ?? fallback;
              return v < min ? min : v;
            }

            final probe = parse(probeStr, 3, 1);
            final interval = parse(intervalStr, 300, 5);
            final loop = int.tryParse(loopStr) ?? 600;
            final rivalTopN = parse(rivalTopNStr, 10, 1);
            final subMinLen = int.tryParse(subMinLenStr) ?? 3;
            var emojiMin = int.tryParse(emojiMinStr) ?? 1;
            var emojiMax = int.tryParse(emojiMaxStr) ?? 3;
            if (emojiMin < 0) emojiMin = 0;
            if (emojiMin > 20) emojiMin = 20;
            if (emojiMax < emojiMin) emojiMax = emojiMin;
            if (emojiMax > 20) emojiMax = 20;
            final delInterval = parse(delIntervalStr, 1500, 300);

            // 文本池优先：多行写入 autoTopTexts；同时写兼容单文本（第一行）
            final textLines = texts
                .split(RegExp(r'[\r\n]+'))
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
            if (textLines.isEmpty) {
              GStorage.setting.delete(SettingBoxKey.autoTopTexts);
              GStorage.setting.delete(SettingBoxKey.autoTopCommentText);
            } else {
              GStorage.setting.put(SettingBoxKey.autoTopTexts, textLines.join('\n'));
              GStorage.setting.put(SettingBoxKey.autoTopCommentText, textLines.first);
            }

            GStorage.setting.put(SettingBoxKey.autoTopRivalName, rival.trim());
            GStorage.setting.put(SettingBoxKey.autoTopProbeCount, probe);
            GStorage.setting.put(SettingBoxKey.autoTopIntervalSec, interval);
            GStorage.setting.put(SettingBoxKey.autoTopLoopCount, loop < 0 ? 0 : loop);
            GStorage.setting.put(SettingBoxKey.autoTopRivalTopN, rivalTopN);
            GStorage.setting.put(SettingBoxKey.autoTopSubMinLen, subMinLen < 0 ? 0 : subMinLen);
            GStorage.setting.put(SettingBoxKey.autoTopByLatest, byLatest);
            GStorage.setting.put(SettingBoxKey.autoTopBySubReply, bySubReply);
            GStorage.setting.put(SettingBoxKey.autoTopAddEmoji, addEmoji);
            GStorage.setting.put(SettingBoxKey.autoTopEmojis, emojis.trim().isEmpty ? '[吃瓜] [点赞]' : emojis.trim());
            GStorage.setting.put(SettingBoxKey.autoTopEmojiMin, emojiMin);
            GStorage.setting.put(SettingBoxKey.autoTopEmojiMax, emojiMax);
            GStorage.setting.put(SettingBoxKey.autoTopDeleteOld, deleteOld);
            GStorage.setting.put(SettingBoxKey.autoTopDeleteIntervalMs, delInterval);
            GStorage.setting.put(SettingBoxKey.autoTopAttachImage, attachImage);
            if (imagePath.isEmpty) {
              GStorage.setting.delete(SettingBoxKey.autoTopImagePath);
            } else {
              GStorage.setting.put(SettingBoxKey.autoTopImagePath, imagePath);
            }
            Get.back();
            setState();
            SmartDialog.showToast('已保存');
          },
          child: const Text('保存'),
        ),
      ],
    ),
  );
}

String _avatarFrameSubtitle() {
  final names = Pref.avatarFrameNames;
  final namePart = names.isEmpty ? '未指定用户' : names;
  final scalePart = Pref.avatarFrameScale == 0.9
      ? '默认缩放'
      : '缩放${Pref.avatarFrameScale.toStringAsFixed(2)}x';
  final imagePart = Pref.avatarFramePath.isEmpty
      ? '内置头像框'
      : '自定义:${path.basename(Pref.avatarFramePath)}';
  return '$namePart · $scalePart · $imagePart';
}

void _showAvatarFrameDialog(BuildContext context, VoidCallback setState) {
  String names = Pref.avatarFrameNames;
  String scaleStr = Pref.avatarFrameScale.toString();
  String imagePath = Pref.avatarFramePath;
  String borderStr = Pref.avatarFrameBorderWidth.toString();
  String medalText = Pref.avatarFrameMedalText;
  final nameController = TextEditingController(text: names);
  final scaleController = TextEditingController(text: scaleStr);
  final borderController = TextEditingController(text: borderStr);
  final medalController = TextEditingController(text: medalText);

  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      constraints: Style.dialogFixedConstraints,
      title: const Text('头像框设置'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('指定用户名（空格分隔，包含任一关键词即生效）'),
            const SizedBox(height: 8),
            TextField(
              controller: nameController,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(
                hintText: '如：火神 最拉胯',
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => names = value,
            ),
            const SizedBox(height: 16),
            const Text('缩放修正（0.9 为默认，越大头像框越大）'),
            const SizedBox(height: 8),
            TextField(
              controller: scaleController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*$')),
              ],
              decoration: const InputDecoration(
                suffixText: 'x',
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => scaleStr = value,
            ),
            const SizedBox(height: 16),
            const Text('昵称白框宽度（px，默认 3）'),
            const SizedBox(height: 8),
            TextField(
              controller: borderController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*$')),
              ],
              decoration: const InputDecoration(
                suffixText: 'px',
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => borderStr = value,
            ),
            const SizedBox(height: 16),
            const Text('粉丝团灯牌文字（默认：纪念账户）'),
            const SizedBox(height: 8),
            TextField(
              controller: medalController,
              decoration: const InputDecoration(
                hintText: '纪念账户',
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => medalText = value,
            ),
            const SizedBox(height: 16),
            const Text('头像框图片（PNG，留空使用内置）'),
            const SizedBox(height: 8),
            StatefulBuilder(
              builder: (context, dialogSetState) => Row(
                children: [
                  Expanded(
                    child: Text(
                      imagePath.isEmpty
                          ? '内置头像框'
                          : path.basename(imagePath),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      final result = await FilePicker.pickFile(
                        type: .custom,
                        allowedExtensions: const ['png'],
                      );
                      if (result == null) return;
                      try {
                        final dir = await getApplicationDocumentsDirectory();
                        final target =
                            '${dir.path}${Platform.pathSeparator}avatar_frame.png';
                        await File(result.xFile.path).copy(target);
                        imagePath = target;
                        dialogSetState(() {});
                      } catch (e) {
                        SmartDialog.showToast('选择失败：$e');
                      }
                    },
                    child: const Text('选择PNG'),
                  ),
                  if (imagePath.isNotEmpty)
                    TextButton(
                      onPressed: () {
                        imagePath = '';
                        dialogSetState(() {});
                      },
                      child: const Text('内置'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: Get.back,
          child: Text(
            '取消',
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () {
            final scale = double.tryParse(scaleStr) ?? 0.9;
            final border = double.tryParse(borderStr) ?? 3.0;
            GStorage.setting.put(SettingBoxKey.avatarFrameNames, names);
            GStorage.setting.put(
              SettingBoxKey.avatarFrameScale,
              scale <= 0 ? 0.9 : scale,
            );
            GStorage.setting.put(
              SettingBoxKey.avatarFrameBorderWidth,
              border < 0 ? 0.0 : border,
            );
            GStorage.setting.put(
              SettingBoxKey.avatarFrameMedalText,
              medalText.trim().isEmpty ? '纪念账户' : medalText.trim(),
            );
            if (imagePath.isEmpty) {
              GStorage.setting.delete(SettingBoxKey.avatarFramePath);
            } else {
              GStorage.setting.put(SettingBoxKey.avatarFramePath, imagePath);
            }
            AvatarFrameUtils.init();
            Get.back();
            setState();
            SmartDialog.showToast('已保存');
          },
          child: const Text('保存'),
        ),
      ],
    ),
  );
}

void _showReplyLengthDialog(BuildContext context, VoidCallback setState) {
  String replyLengthLimit = ReplyItemGrpc.replyLengthLimit.toString();
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('评论折叠行数'),
      content: TextFormField(
        autofocus: true,
        initialValue: replyLengthLimit,
        keyboardType: TextInputType.number,
        onChanged: (value) => replyLengthLimit = value,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: const InputDecoration(suffixText: '行'),
      ),
      actions: [
        TextButton(
          onPressed: Get.back,
          child: Text(
            '取消',
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () async {
            try {
              final val = int.parse(replyLengthLimit);
              Get.back();
              ReplyItemGrpc.replyLengthLimit = val == 0 ? null : val;
              await GStorage.setting.put(SettingBoxKey.replyLengthLimit, val);
              setState();
            } catch (e) {
              SmartDialog.showToast(e.toString());
            }
          },
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

String _replyAtBlockSubtitle() {
  final blockReplyAtCount = Pref.blockReplyAtCount;
  if (blockReplyAtCount == null) {
    return '禁用';
  }
  return '屏蔽$blockReplyAtCount个@及以上的评论';
}

Future<void> _showReplyAtBlockDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  void onChanged([int? value]) {
    Get.back();
    ReplyGrpc.blockReplyAtCount = value;
    GStorage.setting
        .put(SettingBoxKey.blockReplyAtCount, value)
        .whenComplete(setState);
  }

  var countStr = Pref.blockReplyAtCount?.toString();
  await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('屏蔽@的数量'),
      content: TextFormField(
        autofocus: true,
        keyboardType: .number,
        initialValue: countStr,
        onChanged: (value) => countStr = value,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      ),
      actions: [
        TextButton(
          onPressed: onChanged,
          child: const Text('禁用'),
        ),
        TextButton(
          onPressed: Get.back,
          child: Text(
            '取消',
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () {
            try {
              final count = int.parse(countStr!);
              onChanged(count > 0 ? count : null);
            } catch (e) {
              SmartDialog.showToast(e.toString());
            }
          },
          child: const Text('确认'),
        ),
      ],
    ),
  );
}

void _onBlockAtOnlyReplyChanged(bool value) =>
    ReplyGrpc.blockAtOnlyReply = value;

Future<void> _showReplyDepthDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<double>(
    context: context,
    builder: (context) => SliderDialog(
      title: const Text('线程式评论折叠阈值'),
      min: 0,
      max: 18,
      divisions: 19,
      precise: 0,
      value: Pref.foldDepth.toDouble(),
    ),
  );
  if (res != null) {
    GStorage.setting.put(SettingBoxKey.foldDepth, res.toInt());
    setState();
  }
}

// ---- 发评辅助：随机表情方案 + 和谐字 ----

List<(String, List<String>)> _parseEmojiSchemes(String raw) {
  final result = <(String, List<String>)>[];
  for (final line in raw.split('\n')) {
    final idx = line.indexOf('=');
    if (idx < 0) continue;
    final name = line.substring(0, idx).trim();
    if (name.isEmpty) continue;
    final emojis = CommentTextProcessor.parseEmojis(line.substring(idx + 1));
    result.add((name, emojis));
  }
  return result;
}

String _emojiSchemesSubtitle() {
  final schemes = _parseEmojiSchemes(Pref.replyEmojiSchemes);
  return '${schemes.length} 套：${schemes.map((e) => e.$1).join(' / ')}';
}

String _activeEmojiSchemeSubtitle() => '当前：${Pref.replyEmojiSchemeActive}';

String _harmonyWordsSubtitle() {
  final custom = CommentTextProcessor.parseHarmonyRules(Pref.replyHarmonyWords);
  final builtin = CommentTextProcessor.builtinHarmony;
  final preview = builtin.take(5).map((e) => '${e.$1}→${e.$2}').join(' ');
  final customPart = custom.isEmpty ? '' : ' + 自定义${custom.length}组';
  return '内置${builtin.length}组：$preview$customPart';
}

Future<void> _showEmojiSchemesDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  String raw = Pref.replyEmojiSchemes;
  final controller = TextEditingController(text: raw);
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      constraints: Style.dialogFixedConstraints,
      title: const Text('随机表情方案'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '每行一套，格式「名称=[表情1] [表情2] ...」。可增加、删除、编辑任意套。'
              '保存后在「激活表情方案」选择使用哪一套。',
            ),
            const SizedBox(height: 12),
            TextField(
              autofocus: true,
              controller: controller,
              minLines: 4,
              maxLines: 10,
              onChanged: (value) => raw = value,
              decoration: const InputDecoration(
                hintText: '默认=[鸭科夫_流汗鸭] [偷笑] [吃瓜]',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: Get.back, child: const Text('取消')),
        TextButton(
          onPressed: () {
            final parsed = _parseEmojiSchemes(raw);
            if (parsed.isEmpty) {
              SmartDialog.showToast('至少保留一套有效方案');
              return;
            }
            Get.back();
            GStorage.setting.put(SettingBoxKey.replyEmojiSchemes, raw);
            setState();
            SmartDialog.showToast('已保存');
          },
          child: const Text('保存'),
        ),
      ],
    ),
  );
}

Future<void> _showActiveEmojiSchemeDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final schemes = _parseEmojiSchemes(Pref.replyEmojiSchemes);
  if (schemes.isEmpty) {
    SmartDialog.showToast('请先添加表情方案');
    return;
  }
  final current = Pref.replyEmojiSchemeActive;
  final res = await showDialog<String>(
    context: context,
    builder: (context) => SelectDialog<String>(
      title: '激活表情方案',
      value: schemes.any((e) => e.$1 == current) ? current : schemes.first.$1,
      values: schemes.map((e) => (e.$1, e.$1)).toList(),
    ),
  );
  if (res != null) {
    GStorage.setting.put(SettingBoxKey.replyEmojiSchemeActive, res);
    setState();
  }
}

Future<void> _showHarmonyWordsDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  String raw = Pref.replyHarmonyWords;
  bool onlyOnReply = Pref.replyHarmonyOnlyOnReply;
  final controller = TextEditingController(text: raw);
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      constraints: Style.dialogFixedConstraints,
      title: const Text('和谐字同义替换'),
      content: StatefulBuilder(
        builder: (context, setDialogState) => SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '自定义规则优先于内置；勾选下方选项后，自动替换在"回复"时触发。'
                '内置规则完整列出；自定义区每行一组「原词 同义词」，空格分隔。',
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Checkbox(
                    value: onlyOnReply,
                    onChanged: (value) =>
                        setDialogState(() => onlyOnReply = value ?? false),
                  ),
                  const Expanded(child: Text('在回复时才触发自动替换')),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '内置规则（${CommentTextProcessor.builtinHarmony.length} 组）',
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 8),
              Text(
                CommentTextProcessor.builtinHarmonyText,
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 16),
              const Text(
                '自定义规则（追加或覆盖内置）',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 8),
              TextField(
                autofocus: true,
                controller: controller,
                minLines: 5,
                maxLines: 12,
                onChanged: (value) => raw = value,
                decoration: const InputDecoration(
                  hintText: '脑子 恼子\n傻 刹',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: Get.back, child: const Text('取消')),
        TextButton(
          onPressed: () {
            Get.back();
            GStorage.setting.put(SettingBoxKey.replyHarmonyWords, raw);
            GStorage.setting.put(
              SettingBoxKey.replyHarmonyOnlyOnReply,
              onlyOnReply,
            );
            setState();
            SmartDialog.showToast('已保存');
          },
          child: const Text('保存'),
        ),
      ],
    ),
  );
}
