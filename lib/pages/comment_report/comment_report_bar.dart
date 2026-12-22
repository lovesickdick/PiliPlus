// 评论批量举报·全局底部悬浮条
// 仅在举报模式开启（CommentReportService.isRunning）时渲染；
// 关闭态零占用（SizedBox.shrink），不渲染任何按钮，不遮挡主界面与导航栏。
// 挂载于 MyApp._builder 的全局 Stack 内（外层 Positioned 定位），本组件自身不返回 Positioned。
// 开启入口在设置页 CommentReportSettingPage，全局浮层只提供运行中的状态与停止/理由/补充说明。

import 'package:PiliPlus/models/comment_report/comment_report_models.dart';
import 'package:PiliPlus/services/comment_report/comment_report_service.dart';
import 'package:PiliPlus/utils/comment_report_reason.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

class CommentReportBar extends StatefulWidget {
  const CommentReportBar({super.key});

  @override
  State<CommentReportBar> createState() => _CommentReportBarState();
}

class _CommentReportBarState extends State<CommentReportBar> {
  final TextEditingController _descController = TextEditingController();
  bool _collapsed = false;
  bool _syncScheduled = false;

  CommentReportService get _service => CommentReportService.instance;

  @override
  void initState() {
    super.initState();
    _descController.text = _service.reasonDesc;
    _service.addListener(_syncDesc);
  }

  @override
  void dispose() {
    _service.removeListener(_syncDesc);
    _descController.dispose();
    super.dispose();
  }

  /// 设置页等外部改动补充说明时同步到输入框（延后到帧结束，避免 build 期间通知）
  void _syncDesc() {
    if (_syncScheduled) return;
    if (_descController.text == _service.reasonDesc) return;
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      if (!mounted) return;
      final desc = _service.reasonDesc;
      if (_descController.text != desc) {
        _descController.text = desc;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final service = _service;
    return AnimatedBuilder(
      animation: service,
      builder: (context, _) {
        // 关闭态必须零占用：不渲染任何可见控件，绝不遮挡主界面与导航栏。
        if (!service.isRunning) {
          return const SizedBox.shrink();
        }
        final colorScheme = ColorScheme.of(context);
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

        return Material(
          color: Colors.transparent,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Material(
                elevation: 4,
                color: colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LinearProgressIndicator(
                        value: service.progress,
                        minHeight: 4,
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '队列 ${service.totalCount} · 进度 '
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
                            onPressed: () {
                              final next = !_collapsed;
                              setState(() => _collapsed = next);
                              SmartDialog.showToast(
                                next ? '已收起举报悬浮条' : '已展开举报悬浮条',
                              );
                            },
                            child: Text(_collapsed ? '展开' : '收起'),
                          ),
                          TextButton(
                            onPressed: () {
                              service.stop();
                              SmartDialog.showToast('已停止批量举报');
                            },
                            child: const Text('停止'),
                          ),
                        ],
                      ),
                      Text(
                        '状态：$status$freq',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (!_collapsed) ...[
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
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            DropdownButton<int>(
                              value: reasonType,
                              hint: const Text('举报理由'),
                              isDense: true,
                              items: reasonItems,
                              onChanged: (value) {
                                if (value == null) return;
                                service.setReasonType(value);
                                SmartDialog.showToast(
                                  '已选择举报理由：${reasons[value] ?? value}',
                                );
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
        final sec = (remain / 1000).ceil();
        parts.add(
          sec >= 60 ? '暂停 ${sec ~/ 60}分${sec % 60}秒' : '暂停 ${sec}秒',
        );
      }
    }
    return parts.isEmpty ? '' : ' · 频繁程度：${parts.join(' / ')}';
  }
}
