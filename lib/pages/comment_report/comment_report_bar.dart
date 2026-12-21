// 评论批量举报·全局底部悬浮条
// 仅在举报模式开启（CommentReportService.isRunning）时显示。
// 挂载于 MyApp._builder 返回的全局 Stack，覆盖所有页面；不拦截触摸（自身仅占据底部区域）。

import 'package:PiliPlus/models/comment_report/comment_report_models.dart';
import 'package:PiliPlus/services/comment_report/comment_report_service.dart';
import 'package:PiliPlus/utils/comment_report_reason.dart';
import 'package:material_ui/material_ui.dart';

class CommentReportBar extends StatefulWidget {
  const CommentReportBar({super.key});

  @override
  State<CommentReportBar> createState() => _CommentReportBarState();
}

class _CommentReportBarState extends State<CommentReportBar> {
  final TextEditingController _descController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _descController.text = CommentReportService.instance.reasonDesc;
  }

  @override
  void dispose() {
    _descController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final service = CommentReportService.instance;
    final colorScheme = ColorScheme.of(context);
    return AnimatedBuilder(
      animation: service,
      builder: (context, _) {
        // 关闭态显示精简开启入口，开启后展开完整面板
        if (!service.isRunning) {
          return Positioned(
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Material(
                  elevation: 3,
                  color: colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(24),
                  child: InkWell(
                    onTap: service.start,
                    borderRadius: BorderRadius.circular(24),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.flag_outlined, size: 18),
                          SizedBox(width: 6),
                          Text('开启举报'),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        // 设置页可能改动补充说明，这里同步；正在输入时两者相等，不会重置光标
        if (_descController.text != service.reasonDesc) {
          _descController.text = service.reasonDesc;
        }

        final reasons = CommentReportReasons.all;
        final reasonType = reasons.containsKey(service.reasonType)
            ? service.reasonType
            : null;
        final reasonItems = reasons.entries
            .map(
              (e) => DropdownMenuItem<int>(
                value: e.key,
                child: Text(e.value, overflow: TextOverflow.ellipsis),
              ),
            )
            .toList();

        final status = service.statusMessage.isEmpty
            ? _phaseLabel(service.phase)
            : service.statusMessage;
        final last = service.lastResult;
        final freq = _freqLabel(service);

        return Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Material(
                elevation: 4,
                color: colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LinearProgressIndicator(
                        value: service.progress,
                        minHeight: 4,
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '队列 ${service.totalCount} · 已处理 '
                              '${service.progressDone}/${service.progressTotal} · '
                              '今日 ${service.dailyCount}/${service.dailyLimit}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: colorScheme.onSurface,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: service.stop,
                            child: const Text('停止'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '状态：$status$freq',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (last != null)
                        Text(
                          '上次结果：rpid ${last.rpid} '
                          '${_outcomeLabel(last.outcome)} ${last.message}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          DropdownButton<int>(
                            value: reasonType,
                            hint: const Text('举报理由'),
                            isDense: true,
                            items: reasonItems,
                            onChanged: (value) {
                              if (value != null) service.setReasonType(value);
                            },
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: SizedBox(
                              height: 34,
                              child: TextField(
                                controller: _descController,
                                decoration: InputDecoration(
                                  hintText: '补充说明（可选）',
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 6,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                onChanged: service.setReasonDesc,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static String _phaseLabel(ReportPhase phase) {
    switch (phase) {
      case ReportPhase.waiting:
        return '等待中';
      case ReportPhase.reporting:
        return '举报中';
      case ReportPhase.result:
        return '举报结果';
      case ReportPhase.paused:
        return '暂停中';
      case ReportPhase.dailyLimit:
        return '已达日上限';
      case ReportPhase.idle:
        return '空闲';
    }
  }

  static String _outcomeLabel(ReportOutcome outcome) {
    switch (outcome) {
      case ReportOutcome.success:
        return '成功';
      case ReportOutcome.already:
        return '已举报';
      case ReportOutcome.rateLimited:
        return '频率限制';
      case ReportOutcome.riskControl:
        return '风控';
      case ReportOutcome.ipLimited:
        return 'IP 限制';
      case ReportOutcome.unknown:
        return '失败';
    }
  }

  static String _freqLabel(CommentReportService service) {
    final parts = <String>[];
    if (service.gapLevel > 0) {
      parts.add('间隔 Lv${service.gapLevel}');
    }
    if (service.backoffLevel > 0) {
      parts.add('退避 L${service.backoffLevel}');
    }
    final pause = service.pauseUntil;
    if (pause > 0) {
      final remain = pause - DateTime.now().millisecondsSinceEpoch;
      if (remain > 0) {
        parts.add('暂停 ${(remain / 60000).ceil()} 分钟');
      }
    }
    return parts.isEmpty ? '' : ' · 频繁程度：${parts.join(' / ')}';
  }
}
