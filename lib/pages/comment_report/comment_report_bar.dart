// 评论批量举报·全局可拖动状态条
// 显示条件：评论区多选模式开启（准备举报）或举报运行中（含重启续跑）。
// 进入多选模式自动开启举报；状态条自带 开启/停止 按钮，不需要去设置页单独开关。
// 折叠态：缩成约 300×44 的可拖动胶囊，不再占满底部；展开态：可拖动面板，显示完整控件。
// 挂载于 MyApp._builder 的全局 Stack 内，由本组件自身返回 Positioned（可拖动定位）。

import 'dart:math' as math;

import 'package:PiliPlus/models/comment_report/comment_report_models.dart';
import 'package:PiliPlus/services/comment_report/comment_report_selection.dart';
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
  final GlobalKey _barKey = GlobalKey();
  bool _collapsed = false;
  bool _syncScheduled = false;

  /// 状态条左上/左下定位（拖动后记录；null 表示默认左下角）
  double? _left;
  double? _bottom;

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

  void _toggleRun() {
    if (_service.isRunning) {
      _service.stop();
      SmartDialog.showToast('已停止批量举报');
    } else {
      _service.start();
      SmartDialog.showToast('已开启批量举报');
    }
  }

  void _toggleCollapsed() {
    setState(() => _collapsed = !_collapsed);
    SmartDialog.showToast(_collapsed ? '已收起为可拖动胶囊' : '已展开举报状态条');
  }

  /// 拖动移动状态条（限制在屏幕范围内）
  void _dragBy(Offset delta) {
    final box = _barKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final screen = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final size = box.size;
    final curLeft = _left ?? 8.0;
    final curBottom = _bottom ?? (8.0 + pad.bottom);
    final maxLeft = math.max(0.0, screen.width - size.width);
    final maxBottom = math.max(0.0, screen.height - size.height);
    setState(() {
      _left = (curLeft - delta.dx).clamp(0.0, maxLeft).toDouble();
      _bottom = (curBottom - delta.dy).clamp(0.0, maxBottom).toDouble();
    });
  }

  static final ButtonStyle _compactButtonStyle = TextButton.styleFrom(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    minimumSize: const Size(0, 32),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.compact,
  );

  @override
  Widget build(BuildContext context) {
    final service = _service;
    final selection = CommentReportSelection.instance;
    return AnimatedBuilder(
      animation: Listenable.merge([service, selection]),
      builder: (context, _) {
        // 多选模式（准备举报）或举报运行中才显示；其余状态零占用
        if (!selection.multiSelectMode && !service.isRunning) {
          return const Positioned(
            left: 0,
            bottom: 0,
            child: SizedBox.shrink(),
          );
        }
        final colorScheme = ColorScheme.of(context);
        final media = MediaQuery.of(context);
        final screenWidth = media.size.width;
        final padBottom = media.padding.bottom;
        final width = _collapsed
            ? math.min(screenWidth - 16, 300.0)
            : math.min(screenWidth - 16, 420.0);
        final maxLeft = math.max(0.0, screenWidth - width);
        final left = (_left ?? 8.0).clamp(0.0, maxLeft).toDouble();
        final bottom = (_bottom ?? (8.0 + padBottom)).clamp(0.0, 1e6).toDouble();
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
          left: left,
          bottom: bottom,
          child: KeyedSubtree(
            key: _barKey,
            child: _collapsed
                ? _buildCollapsed(
                    colorScheme,
                    service,
                    width,
                    status,
                    freq,
                  )
                : _buildExpanded(
                    colorScheme,
                    service,
                    width,
                    reasons,
                    reasonType,
                    reasonItems,
                    status,
                    freq,
                    last,
                  ),
          ),
        );
      },
    );
  }

  /// 折叠态：约 300×44 的可拖动胶囊，只保留进度环、摘要、展开、开启/停止
  Widget _buildCollapsed(
    ColorScheme colorScheme,
    CommentReportService service,
    double width,
    String status,
    String freq,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanUpdate: (details) => _dragBy(details.delta),
      child: SizedBox(
        width: width,
        height: 44,
        child: Material(
          elevation: 4,
          color: colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsets.only(left: 12, right: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    value: service.progress,
                    strokeWidth: 2.5,
                    backgroundColor: colorScheme.surfaceContainerHighest,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '举报 ${service.progressDone}/${service.progressTotal} · '
                    '${service.isRunning ? '运行中' : '已停止'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
                TextButton(
                  style: _compactButtonStyle,
                  onPressed: _toggleCollapsed,
                  child: const Text('展开'),
                ),
                TextButton(
                  style: _compactButtonStyle,
                  onPressed: _toggleRun,
                  child: Text(service.isRunning ? '停止' : '开启'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 展开态：可拖动面板（左侧把手拖动），进度/统计/状态/上次结果/理由/补充说明/收起/开启停止
  Widget _buildExpanded(
    ColorScheme colorScheme,
    CommentReportService service,
    double width,
    Map<int, String> reasons,
    int? reasonType,
    List<DropdownMenuItem<int>> reasonItems,
    String status,
    String freq,
    CommentReportLastResult? last,
  ) {
    return SizedBox(
      width: width,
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
              LinearProgressIndicator(value: service.progress, minHeight: 4),
              const SizedBox(height: 4),
              Row(
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanUpdate: (details) => _dragBy(details.delta),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 4,
                      ),
                      child: Icon(
                        Icons.drag_indicator,
                        size: 18,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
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
                    style: _compactButtonStyle,
                    onPressed: _toggleCollapsed,
                    child: const Text('收起'),
                  ),
                  TextButton(
                    style: _compactButtonStyle,
                    onPressed: _toggleRun,
                    child: Text(service.isRunning ? '停止' : '开启'),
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
          ),
        ),
      ),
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
