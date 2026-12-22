// 评论批量举报·一键举报黑动作
// 对齐油猴脚本：加入独立黑名单 → 立即扫描当前已加载评论中该用户全部评论 →
// 多选模式下全部勾选并全部加入举报队列，并返回明确的反馈文案。

import 'package:PiliPlus/models/comment_report/comment_report_models.dart';
import 'package:PiliPlus/services/comment_report/comment_report_loaded_registry.dart';
import 'package:PiliPlus/services/comment_report/comment_report_selection.dart';
import 'package:PiliPlus/services/comment_report/comment_report_service.dart';

class CommentReportBlackResult {
  const CommentReportBlackResult({
    required this.validMids,
    required this.addedMids,
    required this.matched,
    required this.selected,
    required this.enqueued,
  });

  final int validMids;
  final int addedMids;
  final int matched;
  final int selected;
  final int enqueued;

  String get message {
    if (validMids <= 0) return '该用户 mid 无效，无法加入一键举报黑';
    final head = addedMids > 0
        ? '拉黑成功：已加入一键举报黑名单 $validMids 个用户（新增 $addedMids）'
        : '这 $validMids 个用户已在一键举报黑名单中';
    if (matched <= 0) {
      return '$head；当前页暂无可勾选评论，后续加载该用户评论将自动入队';
    }
    final parts = <String>[
      head,
      '当前页命中 $matched 条评论',
      if (selected > 0) '已全部勾选 $selected 条',
      '加入举报队列 $enqueued 条',
    ];
    return parts.join('；');
  }
}

/// 一键举报黑：mids 加入独立黑名单，并扫描当前已加载评论中这些用户的全部评论
/// （外加 extraItems 兜底，如当前已选中的条目），在多选模式下全部勾选并全部加入举报队列。
CommentReportBlackResult commentReportAddBlackAndScan(
  Iterable<int> mids, {
  Iterable<CommentReportItem> extraItems = const <CommentReportItem>[],
}) {
  final service = CommentReportService.instance;
  final selection = CommentReportSelection.instance;
  final valid = mids.where((e) => e > 0).toSet().toList();
  final validSet = valid.toSet();
  final added = service.addBlackMids(valid);

  final byKey = <String, CommentReportItem>{};
  for (final item in CommentReportLoadedRegistry.instance.itemsOfMids(valid)) {
    byKey['${item.oid}:${item.type}:${item.rpid}'] = item;
  }
  for (final item in extraItems) {
    if (item.rpid <= 0 || item.oid <= 0 || item.type <= 0) continue;
    if (!validSet.contains(item.mid)) continue;
    byKey.putIfAbsent('${item.oid}:${item.type}:${item.rpid}', () => item);
  }
  final targets = byKey.values.toList(growable: false);

  var selected = 0;
  if (selection.multiSelectMode && targets.isNotEmpty) {
    selection.selectItems(targets);
    selected = targets.length;
  }
  final enqueued = targets.isEmpty
      ? 0
      : service.addItems(targets, autoAdded: true);
  return CommentReportBlackResult(
    validMids: valid.length,
    addedMids: added,
    matched: targets.length,
    selected: selected,
    enqueued: enqueued,
  );
}
