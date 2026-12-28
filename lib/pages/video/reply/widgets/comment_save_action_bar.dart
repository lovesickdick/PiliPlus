// 评论保存·多选底部操作条
// 仅在保存多选模式下显示，与举报多选/举报状态条完全独立：
// 提供「清空 / 退出多选 / 保存所选评论」，按用户勾选顺序把完整 ReplyInfo 列表交给 SavePanel。

import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo;
import 'package:PiliPlus/pages/save_panel/view.dart';
import 'package:PiliPlus/services/comment_save/comment_save_selection.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

class CommentSaveActionBar extends StatelessWidget {
  const CommentSaveActionBar({
    super.key,
    this.upMid,
  });

  final dynamic upMid;

  @override
  Widget build(BuildContext context) {
    final selection = CommentSaveSelection.instance;
    final colorScheme = ColorScheme.of(context);
    return AnimatedBuilder(
      animation: selection,
      builder: (context, _) {
        if (!selection.multiSelectMode) {
          return const SizedBox.shrink();
        }
        final count = selection.selectedCount;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Material(
              elevation: 3,
              color: colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            count > 0 ? '已选 $count 条' : '多选模式：点击评论勾选',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: count == 0
                              ? null
                              : () {
                                  selection.clearSelection();
                                  SmartDialog.showToast('已清空所选评论');
                                },
                          child: const Text('清空'),
                        ),
                        TextButton(
                          onPressed: () {
                            selection.setMultiSelectMode(false);
                            SmartDialog.showToast('已退出多选模式');
                          },
                          child: const Text('退出多选'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.tonal(
                            onPressed: count == 0
                                ? null
                                : () {
                                    final List<ReplyInfo> replies =
                                        selection.selectedReplies;
                                    selection.setMultiSelectMode(false);
                                    SavePanel.toSavePanel(
                                      upMid: upMid,
                                      item: replies,
                                    );
                                  },
                            child: const Text('保存所选评论'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
