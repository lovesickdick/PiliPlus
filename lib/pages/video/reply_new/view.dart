import 'dart:async';
import 'dart:io';
import 'dart:math' show max;

import 'package:PiliPlus/common/widgets/button/toolbar_icon_button.dart';
import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/flutter/text_field/controller.dart'
    show RichTextItem, RichTextType, RichTextEditingDeltaReplacement;
import 'package:PiliPlus/common/widgets/flutter/text_field/text_field.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart'
    show platformClampingPhysics;
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo;
import 'package:PiliPlus/http/ai_polish.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/dynamics/result.dart' show FilePicModel;
import 'package:PiliPlus/models_new/dynamic/dyn_mention/item.dart';
import 'package:PiliPlus/pages/common/publish/common_rich_text_pub_page.dart';
import 'package:PiliPlus/pages/dynamics_mention/controller.dart';
import 'package:PiliPlus/pages/emote/controller.dart';
import 'package:PiliPlus/pages/emote/view.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/reply_search_item/view.dart';
import 'package:PiliPlus/utils/comment_text_processor.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/latex_to_unicode.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/reply_pic_attachment.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' hide TextField;

class ReplyPage extends CommonRichTextPubPage {
  const ReplyPage({
    super.key,
    super.items,
    super.pics,
    super.imageLengthLimit,
    super.onSave,
    required this.oid,
    required this.root,
    required this.parent,
    required this.replyType,
    this.replyItem,
    this.hint,
    this.canUploadPic = true,
    this.mentionItem,
  });

  final int oid;
  final int root;
  final int parent;
  final int replyType;
  final ReplyInfo? replyItem;
  final String? hint;
  final bool canUploadPic;
  // mention
  final MentionItem? mentionItem;

  @override
  State<ReplyPage> createState() => _ReplyPageState();
}

class _ReplyPageState extends CommonRichTextPubPageState<ReplyPage> {
  final RxBool _syncToDynamic = false.obs;
  final RxBool _useStoredPic = false.obs;
  final heroTag = Get.arguments?['heroTag'];

  @override
  void initPubState() {
    super.initPubState();
    _useStoredPic.value = ReplyPicAttachment.current.value != null;
    if (_useStoredPic.value) {
      enablePublish.value = true;
    }
  }

  void _toggleStoredPic([bool? value]) {
    final next = value ?? !_useStoredPic.value;
    if (next && ReplyPicAttachment.current.value == null) {
      _useStoredPic.value = false;
      return;
    }
    _useStoredPic.value = next;
    if (next) {
      enablePublish.value = true;
    } else if (imageList.isEmpty && editController.rawText.trim().isEmpty) {
      enablePublish.value = false;
    }
  }

  @override
  void onChanged(String value) {
    super.onChanged(value);
    if (_useStoredPic.value && ReplyPicAttachment.current.value != null) {
      enablePublish.value = true;
    }
  }

  final RxBool _latexOn = false.obs;

  // 发评辅助：新增表情 / 和谐字 / 截取名（发送时才处理，编辑区保持原文）
  final RxBool _addEmoji = Pref.replyAddEmoji.obs;
  final RxBool _stripAtName = Pref.replyStripAtName.obs;

  /// 发送文本 = 和谐字替换 + 随机表情；未勾选新增表情时只做和谐字替换。
  /// 勾选「在回复时才触发自动替换」后，自动替换在"回复"时触发。
  String _processMessage(String raw) {
    final custom = Pref.replyHarmonyWords;
    // 勾选后：自动替换在"回复"时触发；未勾选走原行为
    final harmony = CommentTextProcessor.applyHarmony(raw, customRules: custom);
    if (!_addEmoji.value) return harmony;
    final emojis = CommentTextProcessor.emojisOfActiveScheme(
      Pref.replyEmojiSchemes,
      Pref.replyEmojiSchemeActive,
    );
    return CommentTextProcessor.insertEmojis(harmony, emojis);
  }

  @override
  void dispose() {
    Get
      ..delete<EmotePanelController>()
      ..delete<DynMentionController>();
    super.dispose();
  }

  @override
  void initTheme() {
    theme = darkVideoPage ? ThemeUtils.darkTheme : Theme.of(context);
  }

  @override
  Future<void>? onMention([bool fromClick = false]) {
    // 输入 '@' 的自动触发不弹 at 列表；仅保留工具栏 @ 按钮主动选人
    if (!fromClick) return null;
    return super.onMention(fromClick);
  }

  late final darkVideoPage =
      Get.currentRoute == '/videoV' && Pref.darkVideoPage;

  @override
  Widget build(BuildContext context) {
    Widget child = ViewSafeArea(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 640),
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            color: theme.colorScheme.surface,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ...buildInputView(),
              buildImagePreview(),
              Flexible(child: buildPanelContainer(Colors.transparent)),
            ],
          ),
        ),
      ),
    );
    return darkVideoPage ? Theme(data: theme, child: child) : child;
  }

  @override
  Widget? get customPanel => EmotePanel(onChoose: onChooseEmote);

  Widget buildImagePreview() {
    return Obx(
      () {
        final stored = ReplyPicAttachment.current.value;
        final showStored = _useStoredPic.value && stored != null;
        if (imageList.isNotEmpty || showStored) {
          return SizedBox(
            height: 85,
            child: ListView(
              scrollDirection: .horizontal,
              padding: const .fromLTRB(15, 0, 15, 10),
              children: [
                if (showStored && stored != null) ...[
                  ClipRRect(
                    borderRadius: const .all(.circular(4)),
                    child: NetworkImgLayer(
                      src: stored.url,
                      width: 75,
                      height: 75,
                      borderRadius: BorderRadius.zero,
                    ),
                  ),
                  if (imageList.isNotEmpty) const SizedBox(width: 10),
                ],
                for (int i = 0; i < imageList.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  buildImage(i, 75),
                ],
              ],
            ),
          );
        } else {
          return const SizedBox.shrink();
        }
      },
    );
  }

  Widget get _storedPicToggle => Obx(() {
    if (ReplyPicAttachment.current.value == null) {
      return const SizedBox.shrink();
    }
    final selected = _useStoredPic.value;
    final color = selected
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ToolbarIconButton(
          tooltip: '有图',
          selected: selected,
          icon: const Icon(Icons.photo_library_outlined, size: 22),
          onPressed: _toggleStoredPic,
        ),
        Checkbox(
          value: selected,
          onChanged: (value) => _toggleStoredPic(value ?? false),
          visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleStoredPic,
          child: Text('有图', style: TextStyle(fontSize: 12, color: color)),
        ),
      ],
    );
  });

  List<Widget> buildInputView() {
    return [
      Padding(
        padding: const .only(top: 12, right: 15, left: 15, bottom: 10),
        child: RichTextField(
          key: key,
          controller: editController,
          minLines: 4,
          maxLines: 8,
          autofocus: false,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          focusNode: focusNode,
          decoration: InputDecoration(
            hintText: widget.hint ?? "输入回复内容",
            border: InputBorder.none,
            hintStyle: const TextStyle(fontSize: 14),
          ),
          style: theme.textTheme.bodyLarge,
        ),
      ),
      Divider(
        height: 1,
        color: theme.dividerColor.withValues(alpha: 0.1),
      ),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  emojiBtn,
                  if (widget.root == 0)
                    ToolbarIconButton(
                      tooltip: '图片',
                      selected: false,
                      icon: widget.canUploadPic
                          ? const Icon(Icons.image, size: 22)
                          : const Icon(Icons.image_not_supported, size: 22),
                      onPressed: widget.canUploadPic
                          ? onPickImageThrottle
                          : () => SmartDialog.showToast('当前评论区不支持发送图片'),
                    ),
                  atBtn,
                  _storedPicToggle,
                  latexBtn,
                  moreBtn,
                  Obx(
                    () => ToolbarIconButton(
                      tooltip: '转到动态',
                      onPressed: _syncToDynamic.toggle,
                      icon: const Icon(
                        CustomIcons.repeat_rounded_rotate_90,
                        size: 22,
                      ),
                      selected: _syncToDynamic.value,
                    ),
                  ),
                  Obx(
                    () => ToolbarIconButton(
                      tooltip: '新增表情',
                      onPressed: () async {
                        _addEmoji.toggle();
                        await GStorage.setting.put(
                          SettingBoxKey.replyAddEmoji,
                          _addEmoji.value,
                        );
                      },
                      icon: const Icon(Icons.emoji_emotions_outlined, size: 22),
                      selected: _addEmoji.value,
                    ),
                  ),
                  Obx(
                    () => ToolbarIconButton(
                      tooltip: '截取名',
                      onPressed: () async {
                        _stripAtName.toggle();
                        await GStorage.setting.put(
                          SettingBoxKey.replyStripAtName,
                          _stripAtName.value,
                        );
                      },
                      icon: const Icon(Icons.text_format_outlined, size: 22),
                      selected: _stripAtName.value,
                    ),
                  ),
                  ToolbarIconButton(
                    tooltip: '一键过和谐',
                    onPressed: _polishToSafeVersion,
                    icon: const Icon(Icons.auto_fix_high, size: 22),
                    selected: false,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Obx(
              () => FilledButton.tonal(
                onPressed:
                    enablePublish.value ||
                        (_useStoredPic.value &&
                            ReplyPicAttachment.current.value != null)
                    ? onPublishThrottle
                    : null,
                style: FilledButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 10,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('发送'),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  @override
  Widget buildMorePanel() {
    double height = MediaQuery.isTabletOf(context) ? 300 : 170;
    final keyboardHeight = controller.keyboardHeight;
    if (keyboardHeight != 0) {
      height = max(height, keyboardHeight);
    }

    Widget item({
      required VoidCallback onTap,
      required Icon icon,
      required String title,
    }) {
      return GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          spacing: 5,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: theme.colorScheme.onInverseSurface,
                  borderRadius: const BorderRadius.all(Radius.circular(6)),
                ),
                alignment: Alignment.center,
                child: icon,
              ),
            ),
            Text(
              title,
              maxLines: 1,
              style: TextStyle(
                fontSize: 13,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ],
        ),
      );
    }

    final isRoot = widget.root == 0;
    final color = theme.colorScheme.onSurfaceVariant;
    late final gridDelegate = SliverGridDelegateWithExtentAndRatio(
      maxCrossAxisExtent: 65,
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      mainAxisExtent: 25,
    );

    return SizedBox(
      height: height,
      child: GridView(
        physics: platformClampingPhysics,
        padding: const EdgeInsets.only(left: 12, bottom: 12, right: 12),
        gridDelegate: gridDelegate,
        children: [
          item(
            onTap: () async {
              final ({String title, String url})? res = await Get.to(
                ReplySearchPage(type: widget.replyType, oid: widget.oid),
              );
              if (res != null) {
                onInsertText(
                  '${res.title} ',
                  RichTextType.common,
                  rawText: '${res.url} ',
                );
              }
            },
            icon: Icon(Icons.post_add, size: 28, color: color),
            title: '插入内容',
          ),
          if (heroTag != null) ...[
            // if (isRoot)
            //   item(
            //     onTap: () {
            //       Get.back();
            //       try {
            //         Get.find<VideoDetailController>(tag: heroTag)
            //             .showNoteList(context);
            //       } catch (e) {
            //         debugPrint(e.toString());
            //       }
            //     },
            //     icon: Icon(Icons.edit_note, size: 28, color: color),
            //     title: '笔记',
            //   ),
            item(
              onTap: () {
                try {
                  final plPlayerController = Get.find<VideoDetailController>(
                    tag: heroTag,
                  );
                  onInsertText(
                    ' ${DurationUtils.formatDuration((plPlayerController.playedTime ?? Duration.zero).inSeconds)} ',
                    RichTextType.common,
                  );
                } catch (e) {
                  debugPrint(e.toString());
                }
              },
              icon: Icon(Icons.my_location, size: 28, color: color),
              title: '视频进度',
            ),
            if (isRoot && widget.canUploadPic)
              item(
                onTap: () async {
                  if (imageList.length >= limit) {
                    SmartDialog.showToast('最多选择$limit张图片');
                    return;
                  }
                  try {
                    final plPlayerController = Get.find<VideoDetailController>(
                      tag: heroTag,
                    );
                    final res = await plPlayerController
                        .plPlayerController
                        .videoPlayerController
                        ?.screenshot();
                    if (res != null) {
                      final png = await res.toByteData(format: .png);
                      if (png != null) {
                        final path =
                            '$tmpDirPath/${Utils.generateRandomString(8)}.png';
                        await File(path).writeAsBytes(png.buffer.asUint8List());
                        imageList.add(FilePicModel(path: path));
                      }
                      res.dispose();
                    } else {
                      debugPrint('null screenshot');
                    }
                  } catch (e) {
                    debugPrint(e.toString());
                  }
                },
                icon: Icon(
                  Icons.enhance_photo_translate_outlined,
                  size: 28,
                  color: color,
                ),
                title: '视频截图',
              ),
          ],
        ],
      ),
    );
  }

  @override
  Future<void> onCustomPublish({List? pictures}) async {
    Map<String, int> atNameToMid = {};
    for (final e in editController.items) {
      if (e.type == RichTextType.at) {
        atNameToMid[e.rawText] ??= int.parse(e.id!);
      }
    }
    // 发送内容只取输入框原文：历史代码曾在此硬编码拼接「 回复 @名字 : 」前缀，
    // 与截取名功能（删除 @名字: 片段）语义冲突，且删后残留「回复」二字与空格，已移除。
    // 被回复者的 @提及由 atNameToMid（富文本 at 项）承载，不依赖文本前缀。
    final message = _processMessage(editController.rawText);
    // 截取名：勾选后删除发送内容中所有「起始符+名字+结束符」片段（含手动 @）
    final stripped = _stripAtName.value
        ? CommentTextProcessor.stripAtName(
            message,
            prefix: Pref.replyStripAtNamePrefix,
            suffix: Pref.replyStripAtNameSuffix,
          )
        : message;
    // 过滤词：按空白分割，每个词在发送前删除一次（仅人工输入框生效）
    final finalMessage =
        CommentTextProcessor.removeFilterWords(stripped, Pref.replyFilterWords);
    final stored = ReplyPicAttachment.current.value;
    final List<Map<String, dynamic>>? effectivePictures;
    if (_useStoredPic.value && stored != null) {
      effectivePictures = [
        ...?pictures?.cast<Map<String, dynamic>>(),
        stored.toJson(),
      ];
    } else {
      effectivePictures = pictures?.cast<Map<String, dynamic>>();
    }
    final res = await VideoHttp.replyAdd(
      type: widget.replyType,
      oid: widget.oid,
      root: widget.root,
      parent: widget.parent,
      message: finalMessage,
      atNameToMid: atNameToMid,
      pictures: effectivePictures,
      syncToDynamic: _syncToDynamic.value,
    );
    if (res case Success(:final response)) {
      hasPub = true;
      SmartDialog.showToast('发送成功');
      Get.back(result: response);
    } else {
      res.toast();
    }
  }

  Widget get latexBtn => Obx(() {
    final latexOn = _latexOn.value;
    return ToolbarIconButton(
      onPressed: latexOn ? _unlatexify : _latexify,
      icon: const Icon(Icons.functions, size: 22),
      tooltip: '公式',
      selected: latexOn,
    );
  });

  Future<void> _latexify() async {
    // value.text is the display space (\uFFFC per emote), the same space
    // _replaceBlocks applies deltas in; formula spans hold no items, so the
    // text there is byte-equivalent to rawText.
    final rawText = editController.value.text;
    if (rawText.trim().isEmpty) return;

    final (spans, warnings) = LatexToUnicode.convertSpans(rawText);
    if (spans.isEmpty) {
      SmartDialog.showToast(
        warnings.isEmpty
            ? '未发现用 \$ 括起的公式'
            : '公式未能识别：${warnings.join('、')}（已保留原文）',
      );
      return;
    }

    _replaceBlocks(spans, rawText);
    _latexOn.value = true;
    if (warnings.isNotEmpty) {
      SmartDialog.showToast(
        '无法识别：${warnings.join('、')}（已保留原文）',
      );
    }
  }

  /// 一键过和谐：输入超过 8 字时询问，确认后用设置中的提示词调 AI 改写并整体回填。
  Future<void> _polishToSafeVersion() async {
    final current = editController.rawText;
    if (current.trim().length <= 8) {
      SmartDialog.showToast('输入超过 8 个字才能过和谐');
      return;
    }
    final ok = await showDialog<bool>(
      context: Get.context!,
      builder: (context) => AlertDialog(
        title: const Text('一键过和谐'),
        content: const Text('是否改为不容易被和谐版本？'),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Get.back(result: true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    SmartDialog.showLoading(msg: '正在改写…');
    try {
      final result = await AiPolish.polish(current);
      if (!mounted) {
        SmartDialog.dismiss();
        return;
      }
      // 整体替换正文：items 与 value 同步，避免 rawText 与富文本项脱节
      editController.items
        ..clear()
        ..add(
          RichTextItem(
            type: RichTextType.text,
            text: result,
            range: TextRange(start: 0, end: result.length),
          ),
        );
      editController.value = TextEditingValue(
        text: result,
        selection: TextSelection.collapsed(offset: result.length),
      );
      SmartDialog.dismiss();
      SmartDialog.showToast('已替换为过和谐版本');
    } on AiPolishException catch (e) {
      SmartDialog.dismiss();
      SmartDialog.showToast('改写失败：${e.message}');
    } catch (e) {
      SmartDialog.dismiss();
      SmartDialog.showToast('改写失败：$e');
    }
  }

  void _unlatexify() {
    // id 'latex' marks blocks created by _latexify.
    final blocks = editController.items
        .where((e) => e.type == .latex)
        .toList(growable: false);
    if (blocks.isEmpty) {
      _latexOn.value = false;
      return;
    }
    for (final item in blocks.reversed) {
      final oldValue = editController.value;
      final delta = RichTextEditingDeltaReplacement(
        oldText: oldValue.text,
        replacementText: item.rawText,
        replacedRange: TextRange(
          start: item.range.start,
          end: item.range.end,
        ),
        selection: TextSelection.collapsed(
          offset: item.range.start + item.rawText.length,
        ),
        composing: TextRange.empty,
        type: RichTextType.text,
      );
      final newValue = delta.apply(oldValue);
      if (oldValue == newValue) continue;
      editController
        ..syncRichText(delta)
        ..value = newValue;
    }
    _latexOn.value = false;
  }

  /// Replaces each formula span with a locked common-type block: the
  /// rendered Unicode goes into the block text, the LaTeX source into its
  /// rawText, and id 'latex' marks the block for toggling back.
  void _replaceBlocks(
    List<({int start, int end, String converted})> spans,
    String rawText,
  ) {
    for (final span in spans.reversed) {
      final oldValue = editController.value;
      final source = rawText.substring(span.start, span.end);
      final delta = RichTextEditingDeltaReplacement(
        oldText: oldValue.text,
        replacementText: span.converted,
        replacedRange: TextRange(start: span.start, end: span.end),
        selection: TextSelection.collapsed(
          offset: span.start + span.converted.length,
        ),
        composing: TextRange.empty,
        type: RichTextType.latex,
        rawText: source,
      );
      final newValue = delta.apply(oldValue);
      if (oldValue == newValue) continue;
      editController
        ..syncRichText(delta)
        ..value = newValue;
    }
  }

  @override
  MentionItem? get topMentionItem {
    final mentionItem = widget.mentionItem;
    if (mentionItem != null) return mentionItem;

    final replyItem = widget.replyItem;
    if (replyItem != null) {
      final basic = replyItem.memberV2.basic;
      return MentionItem(
        face: basic.face,
        name: basic.name,
        uid: replyItem.mid.toString(),
      );
    }

    return null;
  }
}
