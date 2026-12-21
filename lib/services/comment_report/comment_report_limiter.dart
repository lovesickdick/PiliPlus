// 评论批量举报·限流器（纯计算，便于单测）
// 多层闸门：基础间隔+抖动 / 相邻成功间隔（动态升级+回落）/ 滑动窗口 / 最小间隔 /
// 频率退避（指数）/ 风控与IP暂停 / 日限额 / 删除 -509 独立退避。

import 'dart:math';

import 'package:PiliPlus/models/comment_report/comment_report_models.dart';

/// 单次举报前等待计划
class CommentReportWaitPlan {
  const CommentReportWaitPlan({
    required this.totalMs,
    required this.baseMs,
    required this.gapWaitMs,
    required this.backoffMs,
    required this.needGapMs,
    required this.windowWaitMs,
    required this.sinceLastSuccessMs,
  });

  /// 最终等待毫秒数（各项取最大值，再与最小间隔、滑窗等待取最大）
  final int totalMs;
  final int baseMs;
  final int gapWaitMs;
  final int backoffMs;
  final int needGapMs;
  final int windowWaitMs;
  final int sinceLastSuccessMs;
}

abstract final class CommentReportLimiter {
  /// 当前等级下的相邻成功最小间隔（480s × 1.5^(level-1)，封顶 30min）
  static int needGapMs(
    CommentReportLimitState state,
    CommentReportConfig cfg,
  ) {
    final raw =
        cfg.successGapBaseMs * pow(cfg.successGapGrow, state.gapLevel - 1);
    return min(raw, cfg.successGapCapMs.toDouble()).round();
  }

  /// 频率限制退避（60s × 2^(level-1)，封顶 30min）
  static int backoffMs(int backoffLevel, CommentReportConfig cfg) {
    if (backoffLevel <= 0) return 0;
    final raw = cfg.backoffBaseMs * pow(cfg.backoffFactor, backoffLevel - 1);
    return min(raw, cfg.backoffMaxMs.toDouble()).round();
  }

  /// 删除 -509 独立退避（60s × 2^(level-1)，封顶 30min）
  static int deleteBackoffMs(int backoffLevel, CommentReportConfig cfg) {
    if (backoffLevel <= 0) return 0;
    final raw = cfg.deleteBackoffBaseMs * pow(2, backoffLevel - 1);
    return min(raw, cfg.deleteBackoffCapMs.toDouble()).round();
  }

  /// 清理滑动窗口外的成功时间
  static void pruneSuccessTimes(
    CommentReportLimitState state,
    int now,
    CommentReportConfig cfg,
  ) {
    state.successTimes.removeWhere((t) => now - t >= cfg.rlWindowMs);
  }

  /// 滑动窗口等待：窗口内满上限时等到最早一条出窗
  static int windowWaitMs(
    CommentReportLimitState state,
    int now,
    CommentReportConfig cfg,
  ) {
    pruneSuccessTimes(state, now, cfg);
    if (state.successTimes.length < cfg.rlMaxInWindow) return 0;
    final oldest = state.successTimes.reduce(min);
    final waitUntil = oldest + cfg.rlWindowMs;
    return max(0, waitUntil - now);
  }

  /// 计算下一条举报前需等待时长
  static CommentReportWaitPlan computeWait({
    required CommentReportLimitState state,
    required int now,
    required CommentReportConfig cfg,
    required double jitter,
  }) {
    final needGap = needGapMs(state, cfg);
    final base = (cfg.baseIntervalMs * jitter).round();
    final sinceLast = state.lastSuccessTime <= 0
        ? needGap
        : now - state.lastSuccessTime;
    final gapWait = max(0, needGap - sinceLast);
    final backoff = backoffMs(state.backoffLevel, cfg);
    var total = max(base, max(gapWait, backoff));
    if (total > cfg.successGapCapMs) total = cfg.successGapCapMs;
    final window = windowWaitMs(state, now, cfg);
    final finalWait = max(max(total, cfg.minGapMs), window);
    return CommentReportWaitPlan(
      totalMs: finalWait,
      baseMs: base,
      gapWaitMs: gapWait,
      backoffMs: backoff,
      needGapMs: needGap,
      windowWaitMs: window,
      sinceLastSuccessMs: sinceLast,
    );
  }

  /// 抖动倍率
  static double nextJitter(CommentReportConfig cfg, Random random) =>
      cfg.jitterMin + random.nextDouble() * (cfg.jitterMax - cfg.jitterMin);
}
