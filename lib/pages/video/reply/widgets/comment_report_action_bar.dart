// 评论批量举报·多选批量操作条
// 仅在多选模式下显示；对已选评论执行：加入举报队列 / 批量屏蔽（本地屏蔽）/ 一键举报黑。
// 每个按钮点击都有明确 toast 反馈；一键举报黑会扫描当前已加载评论中该用户全部评论并勾选入队。

import 'package:PiliPlus/services/comment_report/comment_report_black_action.dart';
import 'package:PiliPlus/services/comment_report/comment_report_selection.dart';
import 'package:PiliPlus/services/comment_report/comment_report_service.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

class CommentReportActionBar extends StatelessWidget {
  const CommentReportActionBar({super.key});

  @override
  Widget build(BuildContext context) {
    final selection = CommentReportSelection.instance;
    final service = CommentReportService.instance;
    final colorScheme = ColorScheme.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge([selection, service]),
      builder: (context, _) {
        if (!selection.multiSelectMode) {
          return const SizedBox.shrink();
        }
        final items = selection.selectedItems;
        final count = items.length;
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
                                    final added = service.addItems(items);
                                    selection.clearSelection();
                                    SmartDialog.showToast(
                                      added > 0
                                          ? '已加入举报队列 $added 条'
                                          : '所选评论均已在举报队列中',
                                    );
                                  },
                            child: const Text('加入举报队列'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.tonal(
                            onPressed: count == 0
                                ? null
                                : () {
                                    var blocked = 0;
                                    for (final e in items) {
                                      if (e.mid <= 0) continue;
                                      Pref.setBlackMid(e.mid);
                                      blocked++;
                                    }
                                    selection.clearSelection();
                                    SmartDialog.showToast(
                                      blocked > 0
                                          ? '已加入批量屏蔽 $blocked 条'
                                          : '所选评论用户无效',
                                    );
                                  },
                            child: const Text('批量屏蔽'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.tonal(
                            onPressed: count == 0
                                ? null
                                : () {
                                    final mids = items
                                        .map((e) => e.mid)
                                        .where((e) => e > 0)
                                        .toSet();
                                    final result = commentReportAddBlackAndScan(
                                      mids,
                                      extraItems: items,
                                    );
                                    SmartDialog.showToast(result.message);
                                  },
                            child: const Text('一键举报黑'),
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
