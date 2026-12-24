// 评论批量举报·举报理由选项工具
// 数据源：ReportOptions.commentReport（与 B 站 comment-h5 线上举报理由表一致）。
// 核对来源：https://s1.hdslb.com/bfs/seed/jinkela/comment-h5/static/js/605.chunks.js
// 线上真实表（5 组 18 个理由 + 其他）：
// 违反法律法规: 9 违法违规 / 2 色情 / 10 低俗 / 12 赌博诈骗 / 23 违法信息外链
// 谣言类不实信息: 19 涉政谣言 / 22 虚假不实信息 / 20 涉社会事件谣言
// 侵犯个人权益: 7 人身攻击 / 15 侵犯隐私
// 有害社区环境: 1 垃圾广告 / 4 引战 / 5 剧透 / 3 刷屏 / 8 视频不相关 / 18 违规抽奖 / 17 青少年不良信息
// 其他: 0 其他（必填 2-200 字补充说明）

import 'package:PiliPlus/common/widgets/dialog/report.dart';

abstract final class CommentReportReasons {
  /// 去掉工程内部用于标记“必填说明”的尾部星号，展示 B 站真实名称
  static String cleanLabel(String label) {
    final trimmed = label.trim();
    if (trimmed.endsWith('*')) {
      return trimmed.substring(0, trimmed.length - 1).trim();
    }
    return trimmed;
  }

  /// 按分组返回 {分组名: {理由码: 显示文本}}，保持 ReportOptions.commentReport 原始顺序
  static Map<String, Map<int, String>> get groups {
    final result = <String, Map<int, String>>{};
    ReportOptions.commentReport.forEach((group, options) {
      final map = <int, String>{};
      options.forEach((code, label) {
        map[code] = cleanLabel(label);
      });
      result[group] = map;
    });
    return result;
  }

  /// 展平为 {理由码: 显示文本}，保持原始顺序
  static Map<int, String> get all {
    final result = <int, String>{};
    for (final options in groups.values) {
      result.addAll(options);
    }
    return result;
  }

  /// 该理由是否必须填写补充说明（B 站真实规则：仅“其他”code=0 必填 2-200 字）
  static bool requiresDesc(int reasonType) => reasonType == 0;
}
