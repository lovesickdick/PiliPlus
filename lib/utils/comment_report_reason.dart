// 评论批量举报·举报理由选项工具
// 唯一数据源：ReportOptions.commentReport（工程举报弹窗使用的理由表）。
// 供全局底部悬浮条与评论举报设置页共用，避免两处各维护一份理由列表。

import 'package:PiliPlus/common/widgets/dialog/report.dart';

abstract final class CommentReportReasons {
  /// 展平为 {理由码: 显示文本}，保持 ReportOptions.commentReport 原始顺序
  static Map<int, String> get all {
    final result = <int, String>{};
    for (final group in ReportOptions.commentReport.values) {
      for (final entry in group.entries) {
        result[entry.key] = entry.value;
      }
    }
    return result;
  }
}
