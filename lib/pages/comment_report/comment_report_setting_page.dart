// 评论批量举报·设置页
// 管理开启状态、举报理由、限流参数、导入导出、队列操作、一键举报黑名单。
// 独立页面（与 WebDav/自动回复机器人一致），横屏内嵌时用 showAppBar: false。
// 所有可点击项都给出明确 toast 反馈。

import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/models/comment_report/comment_report_models.dart';
import 'package:PiliPlus/pages/comment_report/comment_report_reason_picker.dart';
import 'package:PiliPlus/services/comment_report/comment_report_black_action.dart';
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
  final FocusNode _descFocus = FocusNode();
  final TextEditingController _importController = TextEditingController();
  final TextEditingController _exportController = TextEditingController();
  final TextEditingController _midController = TextEditingController();
  final TextEditingController _blackListController = TextEditingController();
  late CommentReportConfig _config;
  bool _wasDeleting = false;
  String _lastDesc = '';
  bool _descSyncScheduled = false;

  CommentReportService get _service => CommentReportService.instance;

  @override
  void initState() {
    super.initState();
    _config = _service.config;
    _lastDesc = _service.reasonDesc;
    _descController.text = _lastDesc;
    _descController.addListener(_onDescChanged);
    _descFocus.addListener(_onDescFocusChanged);
    _blackListController.text = _service.blackMids.join('\n');
    _wasDeleting = _service.isDeleting;
    _service.addListener(_onServiceChanged);
  }

  @override
  void dispose() {
    _service.removeListener(_onServiceChanged);
    _descFocus.removeListener(_onDescFocusChanged);
    _descController.removeListener(_onDescChanged);
    _descController.dispose();
    _descFocus.dispose();
    _importController.dispose();
    _exportController.dispose();
    _midController.dispose();
    _blackListController.dispose();
    super.dispose();
  }

  /// 失焦时补一次外部同步检查（聚焦期间外部改动被跳过的，在这里对齐）
  void _onDescFocusChanged() {
    if (!_descFocus.hasFocus) _syncDesc();
  }

  /// 输入框 → 服务：用户输入是唯一写入口
  void _onDescChanged() {
    final text = _descController.text;
    if (text == _lastDesc) return;
    _lastDesc = text;
    _service.setReasonDesc(text);
  }

  /// 服务 → 输入框：仅外部来源（状态条等）改动且本输入框未聚焦时才回写，
  /// 绝不用服务值覆盖正在输入的内容。
  void _syncDesc() {
    final desc = _service.reasonDesc;
    if (desc == _lastDesc) return;
    // 正在本输入框输入时不接受外部回写（也不记 _lastDesc，失焦后下次通知再同步）
    if (_descFocus.hasFocus) return;
    _lastDesc = desc;
    if (_descController.text == desc) return;
    if (_descSyncScheduled) return;
    _descSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _descSyncScheduled = false;
      if (!mounted || _descFocus.hasFocus) return;
      final next = _service.reasonDesc;
      if (_descController.text == next) return;
      _descController.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    });
  }

  /// 批量删除结束时给出完成 toast（进行中→结束 的状态切换）
  void _onServiceChanged() {
    _syncDesc();
    final deleting = _service.isDeleting;
    if (_wasDeleting && !deleting) {
      final msg = _service.deleteStatusMessage;
      if (msg.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          SmartDialog.showToast(msg);
        });
      }
    }
    _wasDeleting = deleting;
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
                ? () {
                    onChanged((value - step).clamp(min, max).toInt());
                    SmartDialog.showToast('已更新：$title');
                  }
                : null,
          ),
          IconButton(
            tooltip: '增加',
            icon: const Icon(Icons.add_circle_outline),
            onPressed: value + step <= max
                ? () {
                    onChanged((value + step).clamp(min, max).toInt());
                    SmartDialog.showToast('已更新：$title');
                  }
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
              _section('运行状态（进入评论区多选模式自动开启）'),
              ListTile(
                dense: true,
                title: Text(service.isRunning ? '批量举报运行中' : '批量举报未开启'),
                subtitle: Text(
                  '队列 ${service.totalCount} 条，待处理 ${service.pendingCount} 条，'
                  '失败 ${service.failedCount} 条，今日 '
                  '${service.dailyCount}/${service.dailyLimit}；'
                  '开启评论区多选会自动开启举报并显示底部状态条，状态条上可开启/停止',
                ),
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
                child: CommentReportReasonPicker(
                  reasonType: reasonType,
                  onChanged: (v) {
                    service.setReasonType(v);
                    SmartDialog.showToast(
                      '已选择举报理由：${reasons[v] ?? v}',
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TextField(
                  key: const ValueKey('commentReportSettingDescField'),
                  controller: _descController,
                  focusNode: _descFocus,
                  decoration: const InputDecoration(
                    labelText: '补充说明',
                    hintText: '选“其他”时必填（2-200 字）',
                    isDense: true,
                  ),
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
                (v) => _applyConfig(_config.copyWith(successGapBaseMs: v)),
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
                (v) => _applyConfig(_config.copyWith(deleteIntervalMs: v)),
              ),
              _stepTile(
                '删除最大重试',
                _config.deleteMaxRetries,
                '${_config.deleteMaxRetries} 次',
                1,
                1,
                100,
                (v) => _applyConfig(_config.copyWith(deleteMaxRetries: v)),
              ),

              _section('队列操作'),
              ListTile(
                dense: true,
                title: const Text('重试失败项'),
                subtitle: Text('将 ${service.failedCount} 条失败项重置为待处理'),
                onTap: service.failedCount == 0
                    ? () => SmartDialog.showToast('当前没有失败项')
                    : () {
                        final count = service.failedCount;
                        service.retryFailed();
                        SmartDialog.showToast('已重置 $count 条失败项为待处理');
                      },
              ),
              ListTile(
                dense: true,
                title: Text(
                  service.isDeleting ? '批量删除进行中' : '批量删除队列评论',
                ),
                subtitle: Text(
                  service.isDeleting
                      ? '${service.deleteStatusMessage}'
                            '（${service.deleteDone}/${service.deleteTotal}）'
                      : (service.deleteStatusMessage.isEmpty
                            ? '对队列中的评论逐条调用删除接口（仅能删除自己发布的评论）'
                            : service.deleteStatusMessage),
                ),
                trailing: service.isDeleting
                    ? TextButton(
                        onPressed: () {
                          service.stopDelete();
                          SmartDialog.showToast('已停止批量删除');
                        },
                        child: const Text('停止'),
                      )
                    : null,
                onTap: service.isDeleting
                    ? () => SmartDialog.showToast('批量删除进行中，可点击“停止”中断')
                    : () async {
                        if (service.totalCount == 0) {
                          SmartDialog.showToast('队列为空，没有可删除的评论');
                          return;
                        }
                        final count = service.totalCount;
                        final ok = await showConfirmDialog(
                          context: context,
                          title: const Text('批量删除评论'),
                          content: Text(
                            '将对队列中的 $count 条评论调用删除接口'
                            '（仅能删除你自己发布的评论），确认继续？',
                          ),
                        );
                        if (!ok) {
                          SmartDialog.showToast('已取消批量删除');
                          return;
                        }
                        final started = service.batchDelete(service.queue);
                        SmartDialog.showToast(
                          started
                              ? '已开始批量删除 $count 条'
                              : '批量删除未启动（可能正在运行或队列无效）',
                        );
                      },
              ),
              ListTile(
                dense: true,
                title: const Text('清空队列'),
                subtitle: const Text('移除全部待举报评论（不可恢复）'),
                onTap: () {
                  final count = service.totalCount;
                  if (count == 0) {
                    SmartDialog.showToast('队列已为空');
                    return;
                  }
                  service.clearQueue();
                  SmartDialog.showToast('已清空举报队列（原 $count 条）');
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
                      final json = service.exportJson();
                      _exportController.text = json;
                      SmartDialog.showToast(
                        '已生成导出内容：${service.totalCount} 条',
                      );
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
                      final result = service.importJson(_importController.text);
                      final err = result.errors.isEmpty
                          ? ''
                          : '（${result.errors.first}）';
                      SmartDialog.showToast(
                        '导入 ${result.added} 条，重复 ${result.duplicated} 条，'
                        '无效 ${result.invalid} 条$err',
                      );
                      if (result.added > 0) _importController.clear();
                    },
                    child: const Text('导入队列'),
                  ),
                ),
              ),

              _section('一键举报黑（独立名单，命中即自动入队）'),
              ListTile(
                dense: true,
                title: const Text('扫描当前已加载评论'),
                subtitle: Text('命中名单的评论全部勾选并加入举报队列（当前 ${mids.length} 人）'),
                onTap: () {
                  if (mids.isEmpty) {
                    SmartDialog.showToast('一键举报黑名单为空，请先添加 mid');
                    return;
                  }
                  final result = commentReportAddBlackAndScan(mids);
                  SmartDialog.showToast(result.message);
                },
              ),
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
                      onPressed: () {
                        final ok = service.removeBlackMid(mid);
                        _blackListController.text =
                            _service.blackMids.join('\n');
                        SmartDialog.showToast(
                          ok
                              ? '已将 mid $mid 移出一键举报黑名单'
                              : 'mid $mid 不在名单中',
                        );
                      },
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
                        final mid = int.tryParse(_midController.text.trim());
                        if (mid == null || mid <= 0) {
                          SmartDialog.showToast('请输入有效 mid');
                          return;
                        }
                        final result = commentReportAddBlackAndScan(<int>[mid]);
                        SmartDialog.showToast(result.message);
                        _midController.clear();
                        _blackListController.text =
                            _service.blackMids.join('\n');
                      },
                      child: const Text('添加'),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: TextField(
                  controller: _blackListController,
                  maxLines: 3,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '批量编辑名单（UID 每行一个）',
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
                      final parsed = _blackListController.text
                          .split(RegExp(r'[\s,，]+'))
                          .map((e) => int.tryParse(e.trim()) ?? 0)
                          .where((e) => e > 0)
                          .toSet()
                          .toList();
                      service.setBlackMids(parsed);
                      _blackListController.text = parsed.join('\n');
                      final result = commentReportAddBlackAndScan(parsed);
                      SmartDialog.showToast(
                        '名单已保存（共 ${parsed.length} 人）；${result.message}',
                      );
                    },
                    child: const Text('保存名单'),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
