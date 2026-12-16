import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/utils/comment_text_processor.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 发评工具：截取名开关、前后边界符、发送前过滤词。
/// 对应评论输入框工具栏「截取名」按钮，单独成菜单。
List<SettingsModel> get commentToolSettings => [
  const SwitchModel(
    title: '截取名',
    subtitle: '发送时删除「起始符+名字+结束符」片段（含回复前缀与手动 @）',
    leading: Icon(Icons.text_format_outlined),
    setKey: SettingBoxKey.replyStripAtName,
    defaultVal: false,
  ),
  NormalModel(
    title: '截取名起始符',
    getSubtitle: () => '当前：「${Pref.replyStripAtNamePrefix}」',
    leading: const Icon(Icons.alternate_email),
    onTap: _showPrefixDialog,
  ),
  NormalModel(
    title: '截取名结束符',
    getSubtitle: () => '当前：「${Pref.replyStripAtNameSuffix}」（多字符任一命中）',
    leading: const Icon(Icons.flag_outlined),
    onTap: _showSuffixDialog,
  ),
  const NormalModel(
    title: '截取名恢复默认',
    subtitle: '起始符 @，结束符 :：',
    leading: const Icon(Icons.settings_backup_restore_outlined),
    onTap: _resetBoundaries,
  ),
  NormalModel(
    title: '发送过滤词',
    getSubtitle: _filterWordsSubtitle,
    leading: const Icon(Icons.filter_alt_outlined),
    onTap: _showFilterWordsDialog,
  ),
];

String _filterWordsSubtitle() {
  final raw = Pref.replyFilterWords;
  const hint = '按空白分隔，每个词发送时删除一次；仅人工输入框生效';
  if (raw.trim().isEmpty) return '点击添加（$hint），如：广告 推广';
  return '$raw（$hint）';
}

void _showPrefixDialog(BuildContext context, VoidCallback setState) {
  String value = Pref.replyStripAtNamePrefix;
  final controller = TextEditingController(text: value);
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      constraints: Style.dialogFixedConstraints,
      title: const Text('截取名起始符'),
      content: TextField(
        autofocus: true,
        controller: controller,
        decoration: const InputDecoration(
          hintText: '@',
          border: OutlineInputBorder(),
        ),
        onChanged: (v) => value = v,
      ),
      actions: [
        TextButton(onPressed: Get.back, child: const Text('取消')),
        TextButton(
          onPressed: () {
            Get.back();
            GStorage.setting.put(
              SettingBoxKey.replyStripAtNamePrefix,
              value.isEmpty ? CommentTextProcessor.defaultStripAtNamePrefix : value,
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

void _showSuffixDialog(BuildContext context, VoidCallback setState) {
  String value = Pref.replyStripAtNameSuffix;
  final controller = TextEditingController(text: value);
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      constraints: Style.dialogFixedConstraints,
      title: const Text('截取名结束符'),
      content: TextField(
        autofocus: true,
        controller: controller,
        decoration: const InputDecoration(
          hintText: ':：',
          border: OutlineInputBorder(),
        ),
        onChanged: (v) => value = v,
      ),
      actions: [
        TextButton(onPressed: Get.back, child: const Text('取消')),
        TextButton(
          onPressed: () {
            Get.back();
            GStorage.setting.put(
              SettingBoxKey.replyStripAtNameSuffix,
              value.isEmpty ? CommentTextProcessor.defaultStripAtNameSuffix : value,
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

void _resetBoundaries(BuildContext context, VoidCallback setState) {
  GStorage.setting.put(
    SettingBoxKey.replyStripAtNamePrefix,
    CommentTextProcessor.defaultStripAtNamePrefix,
  );
  GStorage.setting.put(
    SettingBoxKey.replyStripAtNameSuffix,
    CommentTextProcessor.defaultStripAtNameSuffix,
  );
  setState();
  SmartDialog.showToast('已恢复默认');
}

void _showFilterWordsDialog(BuildContext context, VoidCallback setState) {
  String raw = Pref.replyFilterWords;
  final controller = TextEditingController(text: raw);
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      constraints: Style.dialogFixedConstraints,
      title: const Text('发送过滤词'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('按空白分隔；发送评论时每个词只删除第一次出现。留空不生效。'),
          const SizedBox(height: 12),
          TextField(
            autofocus: true,
            controller: controller,
            minLines: 2,
            maxLines: 6,
            decoration: const InputDecoration(
              hintText: '广告 推广 加群',
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => raw = v,
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: Get.back, child: const Text('取消')),
        TextButton(
          onPressed: () {
            Get.back();
            GStorage.setting.put(SettingBoxKey.replyFilterWords, raw.trim());
            setState();
            SmartDialog.showToast('已保存');
          },
          child: const Text('保存'),
        ),
      ],
    ),
  );
}
