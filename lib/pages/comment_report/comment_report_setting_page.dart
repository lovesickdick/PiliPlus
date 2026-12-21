// 评论批量举报·设置页
// 管理开启状态、举报理由、限流参数、导入导出、队列操作、一键举报黑名单。
// 独立页面（与 WebDav/自动回复机器人一致），横屏内嵌时用 showAppBar: false。

import 'package:PiliPlus/models/comment_report/comment_report_models.dart';
import 'package:PiliPlus/services/comment_report/comment_report_service.dart';
import 'package:PiliPlus/utils/comment_report_reason.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

class CommentReportSettingPage extends StatefulWidget {
  const CommentReportSettingPage({super.key, this.showAppBar = true});

  final bool showAppBar;

  @override
  State<CommentReportSettingPage> createState() =>
      _CommentReportSettingPageState();
}

class _CommentReportSettingPageState extends State<CommentReportSettingPage> {
  final TextEditingController _descController = TextEditingController();
  final TextEditingController _importController = TextEditingController();
  final TextEditingController _exportController = TextEditingController();
  final TextEditingController _midController = TextEditingController();
  late CommentReportConfig _config;

  CommentReportService get _service => CommentReportService.instance;

  @override
  void initState() {
    super.initState();
    _config = _service.config;
    _descController.text = _service.reasonDesc;
  }

  @override
  void dispose() {
    _descController.dispose();
    _importController.dispose();
    _exportController.dispose();
    _midController.dispose();
    super.dispose();
  }

  void _applyConfig(CommentReportConfig next) {
    setState(() => _config = next);
    _service.updateConfig(next);
  }

  Widget _section(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 6),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }

  Widget _stepTile(
    String title,
    int value,
    String display,
    int step,
    int min,
    int max,
    void Function(int) onChanged,
  ) {
    return ListTile(
      dense: true,
      title: Text(title),
      subtitle: Text('当前：$display'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: '减少',
            icon: const Icon(Icons.remove_circle_outline),
            onPressed: value - step >= min
                ? () => onChanged((value - step).clamp(min, max).toInt())
                : null,
          ),
          IconButton(
            tooltip: '增加',
            icon: const Icon(Icons.add_circle_outline),
            onPressed: value + step <= max
                ? () => onChanged((value + step).clamp(min, max).toInt())
                : null,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.showAppBar
          ? AppBar(title: const Text('评论举报设置'))
          : null,
      body: AnimatedBuilder(
        animation: _service,
        builder: (context, _) {
          final service = _service;
          final reasons = CommentReportReasons.all;
          final reasonType = reasons.containsKey(service.reasonType)
              ? service.reasonType
              : null;
          final mids = service.blackMids;
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
            children: [
              _section('运行状态'),
              SwitchListTile(
                title: const Text('开启批量举报'),
                subtitle: Text(
                  '队列 ${service.totalCount} 条，待处理 ${service.pendingCount} 条，'
                  '失败 ${service.failedCount} 条，今日 '
                  '${service.dailyCount}/${service.dailyLimit}',
                ),
                value: service.isRunning,
                onChanged: (v) => v ? service.start() : service.stop(),
              ),
              ListTile(
                dense: true,
                title: const Text('当前状态'),
                subtitle: Text(
                  service.statusMessage.isEmpty ? '空闲' : service.statusMessage,
                ),
              ),
              if (service.lastResult != null)
                ListTile(
                  dense: true,
                  title: const Text('上次举报结果'),
                  subtitle: Text(
                    'rpid ${service.lastResult!.rpid} '
                    'code ${service.lastResult!.code ?? '-'} '
                    '${service.lastResult!.message}',
                  ),
                ),

              _section('举报理由（举报时取当前选中值）'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: DropdownButton<int>(
                  isExpanded: true,
                  value: reasonType,
                  hint: const Text('选择举报理由'),
                  items: reasons.entries
                      .map(
                        (e) => DropdownMenuItem<int>(
                          value: e.key,
                          child: Text(e.value),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) service.setReasonType(v);
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TextField(
                  controller: _descController,
                  decoration: const InputDecoration(
                    labelText: '补充说明',
                    hintText: '选择“其他”等理由时建议填写',
                    isDense: true,
                  ),
                  onChanged: service.setReasonDesc,
                ),
              ),

              _section('限流参数（保存后立即生效）'),
              _stepTile(
                '每日举报上限',
                _config.dailyLimit,
                '${_config.dailyLimit} 条',
                10,
                1,
                1000,
                (v) => _applyConfig(_config.copyWith(dailyLimit: v)),
              ),
              _stepTile(
                '相邻成功基础间隔',
                _config.successGapBaseMs,
                '${_config.successGapBaseMs ~/ 60000} 分钟',
                60000,
                60000,
                7200000,
                (v) => _applyConfig(
                  _config.copyWith(successGapBaseMs: v),
                ),
              ),
              _stepTile(
                '最小举报间隔',
                _config.minGapMs,
                '${_config.minGapMs ~/ 1000} 秒',
                10000,
                0,
                3600000,
                (v) => _applyConfig(_config.copyWith(minGapMs: v)),
              ),
              _stepTile(
                '退避基数',
                _config.backoffBaseMs,
                '${_config.backoffBaseMs ~/ 1000} 秒',
                10000,
                0,
                3600000,
                (v) => _applyConfig(_config.copyWith(backoffBaseMs: v)),
              ),
              _stepTile(
                '单条最大重试',
                _config.maxRetries,
                '${_config.maxRetries} 次',
                1,
                1,
                100,
                (v) => _applyConfig(_config.copyWith(maxRetries: v)),
              ),
              _stepTile(
                '滑动窗口上限',
                _config.rlMaxInWindow,
                '${_config.rlMaxInWindow} 条/小时',
                1,
                1,
                100,
                (v) => _applyConfig(_config.copyWith(rlMaxInWindow: v)),
              ),
              _stepTile(
                '批量删除间隔',
                _config.deleteIntervalMs,
                '${_config.deleteIntervalMs ~/ 1000} 秒',
                500,
                0,
                60000,
                (v) => _applyConfig(
                  _config.copyWith(deleteIntervalMs: v),
                ),
              ),
              _stepTile(
                '删除最大重试',
                _config.deleteMaxRetries,
                '${_config.deleteMaxRetries} 次',
                1,
                1,
                100,
                (v) => _applyConfig(
                  _config.copyWith(deleteMaxRetries: v),
                ),
              ),

              _section('队列操作'),
              ListTile(
                dense: true,
                title: const Text('重试失败项'),
                subtitle: Text('将 ${service.failedCount} 条失败项重置为待处理'),
                onTap: service.failedCount == 0
                    ? null
                    : () {
                        service.retryFailed();
                        SmartDialog.showToast('已重置失败项');
                      },
              ),
              ListTile(
                dense: true,
                title: const Text('清空队列'),
                subtitle: const Text('移除全部待举报评论（不可恢复）'),
                onTap: service.totalCount == 0
                    ? null
                    : () {
                        service.clearQueue();
                        SmartDialog.showToast('已清空举报队列');
                      },
              ),

              _section('队列导入 / 导出（JSON 数组）'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TextField(
                  controller: _exportController,
                  maxLines: 3,
                  readOnly: true,
                  decoration: const InputDecoration(
                    labelText: '导出结果（可长按全选复制）',
                    isDense: true,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () {
                      _exportController.text = service.exportJson();
                      SmartDialog.showToast('已生成 ${service.totalCount} 条');
                    },
                    child: const Text('生成导出内容'),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TextField(
                  controller: _importController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: '粘贴 JSON 数组导入',
                    isDense: true,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () {
                      final result = service.importJson(
                        _importController.text,
                      );
                      SmartDialog.showToast(
                        '导入 ${result.added} 条，重复 ${result.duplicated} 条，'
                        '无效 ${result.invalid} 条',
                      );
                      if (result.added > 0) _importController.clear();
                    },
                    child: const Text('导入队列'),
                  ),
                ),
              ),

              _section('一键举报黑（独立名单，命中即自动入队）'),
              if (mids.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Text('暂无名单', style: TextStyle(fontSize: 13)),
                )
              else
                ...mids.map(
                  (mid) => ListTile(
                    dense: true,
                    title: Text('mid $mid'),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => service.removeBlackMid(mid),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _midController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: '添加 mid',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () {
                        final mid = int.tryParse(
                          _midController.text.trim(),
                        );
                        if (mid == null || mid <= 0) {
                          SmartDialog.showToast('请输入有效 mid');
                          return;
                        }
                        final ok = service.addBlackMid(mid);
                        SmartDialog.showToast(ok ? '已添加' : '该 mid 已在名单中');
                        if (ok) _midController.clear();
                      },
                      child: const Text('添加'),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
