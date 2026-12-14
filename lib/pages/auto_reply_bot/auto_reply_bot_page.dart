// 自动回复机器人设置页（处理流水线模拟测试 / 语料包 / 分支规则）
// 名词体系（全站唯一）：语料包 / 备选 / 命中的回复包 / 兜底规则 / 兜底回复包；
// 环名：轮询消息 / 目标评论门控 / 文本清洗 / 分支规则 / 自动覆写层 / 取句 /
// 复读检测 / 出站净化 / 发送+举报 / 第二条 AI 回复通道 / 空闲状态机；
// 覆写路由名：短评论 / 超短评论 / 纯数字 / 重复消息。

import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_insets_safe_area.dart';
import 'package:PiliPlus/models/auto_reply_bot/auto_reply_bot_models.dart';
import 'package:PiliPlus/services/auto_reply_bot/auto_reply_bot_engine.dart';
import 'package:PiliPlus/services/auto_reply_bot/auto_reply_bot_repository.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class AutoReplyBotPage extends StatefulWidget {
  const AutoReplyBotPage({super.key, this.showAppBar = true});

  final bool showAppBar;

  @override
  State<AutoReplyBotPage> createState() => _AutoReplyBotPageState();
}

class _AutoReplyBotPageState extends State<AutoReplyBotPage> {
  /// 处理流水线环名（与模拟轨迹一一对应）
  static const List<String> _ringNames = [
    '轮询消息',
    '目标评论门控',
    '文本清洗',
    '分支规则',
    '自动覆写层',
    '取句',
    '复读检测',
    '出站净化',
    '发送+举报',
    '第二条 AI 回复通道',
    '空闲状态机',
  ];

  List<BotPack> _packs = [];
  List<BotRule> _rules = [];
  Map<String, String> _blockedWords = {};
  List<String> _suijimoji = [];
  List<String> _emojiPunct = [];
  bool _enabled = false;
  bool _loaded = false;

  int _tab = 0; // 0 模拟测试 / 1 语料包 / 2 分支规则 / 3 AI 设置
  String? _packDetailId; // 语料包详情子页（空 = 列表）

  final _inputCtr = TextEditingController();
  final BotSimState _simState = BotSimState();
  final List<BotRunResult> _runs = [];
  // 模拟测试页滚动控制：运行后自动滚到最新结果
  final _simScrollCtr = ScrollController();

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _inputCtr.dispose();
    _simScrollCtr.dispose();
    super.dispose();
  }

  void _loadAll() {
    _packs = AutoReplyBotRepository.loadPacks();
    _rules = AutoReplyBotRepository.loadRules();
    _blockedWords = AutoReplyBotRepository.blockedWords();
    _suijimoji = AutoReplyBotRepository.suijimoji();
    _emojiPunct = AutoReplyBotRepository.emojiPunct();
    _enabled = AutoReplyBotRepository.loadEnabled();
    AutoReplyBotEngine.setBlockedWordsProvider(() => _blockedWords);
    _loaded = true;
    if (mounted) setState(() {});
  }

  BotPack? _packById(String? id) {
    if (id == null) return null;
    for (final p in _packs) {
      if (p.id == id) return p;
    }
    return null;
  }

  // ================= 模拟测试 =================

  Future<void> _runSimulate() async {
    final input = _inputCtr.text.trim();
    if (input.isEmpty) {
      SmartDialog.showToast('请先输入模拟评论文本');
      return;
    }
    final result = AutoReplyBotEngine.simulate(
      input: input,
      packs: _packs,
      rules: _rules,
      state: _simState,
      emojiPunct: _emojiPunct,
      suijimoji: _suijimoji,
    );
    setState(() {
      _runs.insert(0, result);
      if (_runs.length > 5) _runs.removeLast();
    });
    FocusManager.instance.primaryFocus?.unfocus();
    // 滚动到底部，让最新结果进入视口
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_simScrollCtr.hasClients) {
        _simScrollCtr.animateTo(
          _simScrollCtr.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Widget _buildSimTab(ThemeData theme) {
    // 与 webdav 等表单页同构：单 ListView（项目验证过的嵌入布局形态）
    return ListView(
      controller: _simScrollCtr,
      padding: EdgeInsets.fromLTRB(
        12,
        12,
        12,
        12 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      children: [
        _buildEnabledCard(theme),
        const SizedBox(height: 12),
        _buildPipelineCard(theme),
        const SizedBox(height: 12),
        _buildSimStateCard(theme),
        const SizedBox(height: 12),
        _buildInputCard(theme),
        const SizedBox(height: 12),
        if (_runs.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: Text(
                '在上方输入模拟评论文本，点「模拟回复」走一遍处理流水线',
                style: TextStyle(color: theme.colorScheme.outline),
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          ..._runs.map((r) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _buildRunCard(theme, r),
              )),
      ],
    );
  }

  /// 模拟输入卡片（列表内，键盘由 ViewInsetsSafeArea 处理）
  Widget _buildInputCard(ThemeData theme) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('模拟输入', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            TextField(
              controller: _inputCtr,
              minLines: 2,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _runSimulate(),
              decoration: const InputDecoration(
                hintText: '输入模拟评论文本',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _runSimulate,
                icon: const Icon(Icons.play_arrow, size: 18),
                label: const Text('模拟回复'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEnabledCard(ThemeData theme) {
    return Card(
      margin: EdgeInsets.zero,
      child: SwitchListTile(
        title: const Text('机器人总开关'),
        subtitle: Text(
          _enabled ? '已开启（模拟阶段不接入真实发送）' : '已关闭',
          style: TextStyle(color: theme.colorScheme.outline, fontSize: 12),
        ),
        value: _enabled,
        onChanged: (v) async {
          setState(() => _enabled = v);
          await AutoReplyBotRepository.saveEnabled(v);
        },
      ),
    );
  }

  Widget _buildPipelineCard(ThemeData theme) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('处理流水线总览', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: List.generate(_ringNames.length, (i) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.onInverseSurface,
                    borderRadius: const BorderRadius.all(Radius.circular(6)),
                  ),
                  child: Text(
                    '第 ${i + 1} 环 ${_ringNames[i]}',
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  /// 模拟跨次状态卡片：展示引擎跨次保留的状态（对应脚本进程内全局变量）
  Widget _buildSimStateCard(ThemeData theme) {
    final dupPoolCount = _simState.oldNeirong
        .split('#')
        .where((s) => s.isNotEmpty)
        .length;
    final lastAi = _simState.lastAiReplyText;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('模拟跨次状态', style: theme.textTheme.titleSmall),
                ),
                TextButton.icon(
                  onPressed: () {
                    setState(() => _simState.reset());
                    SmartDialog.showToast('已清空模拟状态');
                  },
                  icon: const Icon(Icons.clear_all, size: 18),
                  label: const Text('清空状态'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            _stateRow(theme, '已回复内容条数（重复消息判定池）',
                '$dupPoolCount 条'),
            _stateRow(theme, '复读检测历史条数',
                '${_simState.aiReplyHistory.length} 条'),
            _stateRow(theme, '连续复制计数',
                '${_simState.consecutiveDupCount}（同一评论连发两次即 ≥1）'),
            _stateRow(theme, '上次 AI 回复',
                lastAi == null ? '（无）' : _simState.lastAiReplyText!),
            _stateRow(theme, '空闲状态机阶段',
                _simState.autoSpamState == 0 ? '未触发' : '已首次触发'),
          ],
        ),
      ),
    );
  }

  Widget _stateRow(ThemeData theme, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 弹性宽度：标签可换行，避免系统字体放大后溢出
          Expanded(
            flex: 2,
            child: Text(label,
                style: TextStyle(
                    fontSize: 12, color: theme.colorScheme.outline)),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Text(value, style: theme.textTheme.bodySmall),
          ),
        ],
      ),
    );
  }

  Widget _buildRunCard(ThemeData theme, BotRunResult r) {
    final hitRuleName = r.hitRule?.name ?? '未命中';
    final routeText = r.overrideRoute == null
        ? '未命中覆写'
        : '${r.overrideRoute}（覆写为 ${_packById(r.overridePackId)?.label ?? r.overridePackId}）';
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('输入：${r.input}', style: theme.textTheme.bodySmall),
            const SizedBox(height: 4),
            Text('清洗后：${r.cleaned.isEmpty ? '（空）' : r.cleaned}',
                style: theme.textTheme.bodySmall),
            const Divider(height: 16),
            _resultRow(theme, '命中规则', hitRuleName),
            if (r.hitPackId != null)
              _resultRow(
                  theme, '命中的回复包', _packById(r.hitPackId)?.label ?? r.hitPackId!),
            _resultRow(theme, '自动覆写层', routeText),
            if (r.takenSentence != null && r.takenSentence!.isNotEmpty)
              _resultRow(theme, '取句', r.takenSentence!),
            const Divider(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text('最终回复：${r.finalReply}',
                      style: theme.textTheme.bodyMedium),
                ),
                IconButton(
                  tooltip: '复制最终回复',
                  icon: const Icon(Icons.copy, size: 18),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: r.finalReply));
                    SmartDialog.showToast('已复制最终回复');
                  },
                ),
              ],
            ),
            if (r.secondMessage != null)
              Row(
                children: [
                  Expanded(
                    child: Text('第二条 AI 回复通道：${r.secondMessage}',
                        style: theme.textTheme.bodyMedium),
                  ),
                  IconButton(
                    tooltip: '复制第二条回复',
                    icon: const Icon(Icons.copy, size: 18),
                    onPressed: () {
                      Clipboard.setData(
                          ClipboardData(text: r.secondMessage!));
                      SmartDialog.showToast('已复制第二条回复');
                    },
                  ),
                ],
              ),
            const Divider(height: 16),
            Text('处理流水线轨迹', style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            ...r.trace.map((t) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: t.hit
                              ? theme.colorScheme.primaryContainer
                              : theme.colorScheme.onInverseSurface,
                          borderRadius:
                              const BorderRadius.all(Radius.circular(6)),
                        ),
                        child: Text(
                          '${t.ring}',
                          style: TextStyle(
                            fontSize: 11,
                            color: t.hit
                                ? theme.colorScheme.onPrimaryContainer
                                : theme.colorScheme.outline,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '第 ${t.ring} 环 ${_ringTitle(t.ring)}${t.hit ? ' · 命中' : ''}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: t.hit
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurface,
                              ),
                            ),
                            Text(
                              t.detail,
                              style: TextStyle(
                                fontSize: 12,
                                color: theme.colorScheme.outline,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )),
          ],
        ),
      ),
    );
  }

  String _ringTitle(int ring) =>
      ring >= 1 && ring <= _ringNames.length ? _ringNames[ring - 1] : '';

  Widget _resultRow(ThemeData theme, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 弹性宽度：标签可换行，避免系统字体放大后溢出
          Expanded(
            flex: 2,
            child: Text(label,
                style: TextStyle(
                    fontSize: 12, color: theme.colorScheme.outline)),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Text(value, style: theme.textTheme.bodySmall),
          ),
        ],
      ),
    );
  }

  // ================= 语料包 =================

  static const List<String> _groupOrder = [
    '多备选包',
    '主题语料包',
    '分支语料包',
    'AI 通道语料包',
  ];

  Widget _buildPacksTab(ThemeData theme) {
    // 详情子页
    final detail = _packById(_packDetailId);
    if (detail != null) {
      return _buildPackDetail(theme, detail);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '共 ${_packs.length} 个语料包 · '
                  '${_packs.fold<int>(0, (n, p) => n + p.totalSentences)} 句',
                  style: TextStyle(color: theme.colorScheme.outline),
                ),
              ),
              TextButton.icon(
                onPressed: _confirmResetSeed,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('重置回种子'),
              ),
            ],
          ),
        ),
        for (final group in _groupOrder) ..._buildGroup(theme, group),
      ],
    );
  }

  List<Widget> _buildGroup(ThemeData theme, String group) {
    final items = _packs.where((p) => p.group == group).toList();
    if (items.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4, left: 4),
        child: Text('$group（${items.length}）',
            style: theme.textTheme.titleSmall),
      ),
      Card(
        margin: EdgeInsets.zero,
        child: Column(
          children: items.map((p) {
            return ListTile(
              onTap: () => setState(() => _packDetailId = p.id),
              title: Text(
                p.label,
                style: TextStyle(
                  color: p.enabled ? null : theme.colorScheme.outline,
                ),
              ),
              subtitle: Text(
                '${p.desc} · ${p.totalSentences} 句 · ${p.versions.length} 备选',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
              trailing: Switch(
                value: p.enabled,
                onChanged: (v) async {
                  setState(() => p.enabled = v);
                  await AutoReplyBotRepository.savePacks(_packs);
                },
              ),
            );
          }).toList(),
        ),
      ),
    ];
  }

  Widget _buildPackDetail(ThemeData theme, BotPack pack) {
    return Column(
      children: [
        // 顶部返回行（嵌入横屏右栏也有返回）
        Row(
          children: [
            IconButton(
              tooltip: '返回语料包列表',
              icon: const Icon(Icons.arrow_back),
              onPressed: () => setState(() => _packDetailId = null),
            ),
            Expanded(
              child: Text(
                pack.label,
                style: theme.textTheme.titleMedium,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Switch(
              value: pack.enabled,
              onChanged: (v) async {
                setState(() => pack.enabled = v);
                await AutoReplyBotRepository.savePacks(_packs);
              },
            ),
          ],
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
            children: [
              Text(pack.desc,
                  style: TextStyle(
                      color: theme.colorScheme.outline, fontSize: 12)),
              Text(
                '所属分组：${pack.group} · 共 ${pack.totalSentences} 句',
                style: TextStyle(
                    color: theme.colorScheme.outline, fontSize: 12),
              ),
              const SizedBox(height: 12),
              if (pack.versions.length > 1) ...[
                Text('备选（点卡片切换，取句从当前点选的备选抽取）',
                    style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: List.generate(pack.versions.length, (i) {
                    final v = pack.versions[i];
                    final selected = i == pack.active;
                    return InkWell(
                      borderRadius:
                          const BorderRadius.all(Radius.circular(8)),
                      onTap: () async {
                        setState(() => pack.active = i);
                        await AutoReplyBotRepository.savePacks(_packs);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: selected
                              ? theme.colorScheme.primaryContainer
                              : theme.colorScheme.onInverseSurface,
                          borderRadius:
                              const BorderRadius.all(Radius.circular(8)),
                        ),
                        child: Text(
                          '${v.name}（${v.sentences.length} 句）',
                          style: TextStyle(
                            fontSize: 13,
                            color: selected
                                ? theme.colorScheme.onPrimaryContainer
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 12),
              ] else
                Text(
                  '当前备选：${pack.current.name}（${pack.current.sentences.length} 句）',
                  style: theme.textTheme.titleSmall,
                ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(child: Text('句子列表', style: theme.textTheme.titleSmall)),
                  TextButton.icon(
                    onPressed: () => _editSentence(pack, -1),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('添加句子'),
                  ),
                ],
              ),
              Card(
                margin: const EdgeInsets.only(top: 4),
                child: Column(
                  children: List.generate(pack.current.sentences.length, (i) {
                    final s = pack.current.sentences[i];
                    return ListTile(
                      dense: true,
                      title: Text(s, style: const TextStyle(fontSize: 13)),
                      // 自适应宽度：不定宽容器，避免溢出条纹
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: '编辑',
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            onPressed: () => _editSentence(pack, i),
                          ),
                          IconButton(
                            tooltip: '删除',
                            icon: const Icon(Icons.delete_outline, size: 18),
                            onPressed: () => _confirmDeleteSentence(pack, i),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _editSentence(BotPack pack, int index) async {
    final isAdd = index < 0;
    final ctr = TextEditingController(
      text: isAdd ? '' : pack.current.sentences[index],
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isAdd ? '添加句子（${pack.name}）' : '编辑句子（${pack.name}）'),
        content: TextField(
          controller: ctr,
          minLines: 1,
          maxLines: 6,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '输入句子内容',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Get.back(result: true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final text = ctr.text.trim();
    if (text.isEmpty) {
      SmartDialog.showToast('句子内容不能为空');
      return;
    }
    setState(() {
      if (isAdd) {
        pack.current.sentences.add(text);
      } else {
        pack.current.sentences[index] = text;
      }
    });
    await AutoReplyBotRepository.savePacks(_packs);
    SmartDialog.showToast(isAdd ? '已添加' : '已保存');
  }

  Future<void> _confirmDeleteSentence(BotPack pack, int index) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除句子'),
        content: const Text('确定删除这条句子吗？删除后不可恢复（可点「重置回种子」还原）。'),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Get.back(result: true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => pack.current.sentences.removeAt(index));
    await AutoReplyBotRepository.savePacks(_packs);
    SmartDialog.showToast('已删除');
  }

  Future<void> _confirmResetSeed() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重置回种子'),
        content: Text(
          '全部语料包与分支规则将恢复为脚本种子内容，'
          '当前改动（备选切换、句子增删改、规则编辑）都会丢失。\n\n确定重置吗？',
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Get.back(result: true),
            child: const Text('重置'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await AutoReplyBotRepository.resetToSeed(_packs, _rules);
    _loadAll();
    SmartDialog.showToast('已重置回种子');
  }

  // ================= 分支规则 =================

  Widget _buildRulesTab(ThemeData theme) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8, left: 4),
          child: Text(
            '第 4 环 分支规则：按顺序逐条判断，首次命中即去往对应的命中的回复包；'
            '含关键词留空的规则即兜底规则（排最后）。',
            style: TextStyle(color: theme.colorScheme.outline, fontSize: 12),
          ),
        ),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: _rules.map((r) {
              final target = _packById(r.target);
              return ListTile(
                onTap: () => _editRule(r),
                title: Text(
                  r.name + (r.isFallback ? '（兜底规则）' : ''),
                  style: TextStyle(
                    color: r.enabled ? null : theme.colorScheme.outline,
                  ),
                ),
                subtitle: Text(
                  r.isFallback
                      ? '含关键词为空，全部未命中时兜底 → ${target?.label ?? r.target}'
                      : '含：${r.inc.isEmpty ? '—' : r.inc}\n排除：${r.exc.isEmpty ? '—' : r.exc}\n→ ${target?.label ?? r.target}',
                  style: const TextStyle(fontSize: 12),
                ),
                isThreeLine: !r.isFallback,
                trailing: Switch(
                  value: r.enabled,
                  onChanged: (v) async {
                    setState(() => r.enabled = v);
                    await AutoReplyBotRepository.saveRules(_rules);
                  },
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: FilledButton.tonalIcon(
            onPressed: () => _editRule(null),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('新增规则'),
          ),
        ),
      ],
    );
  }

  /// 选择命中的回复包（二级弹层，showModalBottomSheet 为项目验证模式）
  Future<String?> _pickTargetPack(
    List<MapEntry<String, String>> targets,
    String current,
  ) {
    return showModalBottomSheet<String>(
      context: context,
      builder: (context) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              for (final e in targets)
                ListTile(
                  dense: true,
                  title: Text(e.value, overflow: TextOverflow.ellipsis),
                  trailing: e.key == current
                      ? Icon(Icons.check,
                          size: 20, color: Theme.of(context).colorScheme.primary)
                      : null,
                  onTap: () => Get.back(result: e.key),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _editRule(BotRule? rule) async {
    final isNew = rule == null;
    final nameCtr = TextEditingController(text: rule?.name ?? '');
    final incCtr = TextEditingController(text: rule?.inc ?? '');
    final excCtr = TextEditingController(text: rule?.exc ?? '');
    String target = rule?.target ?? 'zhuanjuc';
    var enabled = rule?.enabled ?? true;
    final targets = _packs
        .map((p) => MapEntry<String, String>(p.id, p.label))
        .toList();

    final ok = await showModalBottomSheet<Object?>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                16 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(isNew ? '新增规则' : '编辑规则（${rule!.name}）',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameCtr,
                      decoration: const InputDecoration(
                        labelText: '规则名称',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: incCtr,
                      decoration: const InputDecoration(
                        labelText: '含关键词（竖线分隔，任一命中；留空即为兜底规则）',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: excCtr,
                      decoration: const InputDecoration(
                        labelText: '排除关键词（命中则跳过本规则，竖线分隔）',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // 命中的回复包选择：点击字段弹出二级选择列表
                    // （showModalBottomSheet 为项目验证模式，替代 DropdownButtonFormField）
                    InkWell(
                      borderRadius: const BorderRadius.all(Radius.circular(8)),
                      onTap: () async {
                        final picked = await _pickTargetPack(targets, target);
                        if (picked != null) {
                          setSheetState(() => target = picked);
                        }
                      },
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 14),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: Theme.of(context).colorScheme.outline,
                          ),
                          borderRadius:
                              const BorderRadius.all(Radius.circular(8)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('命中的回复包',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .outline)),
                                  const SizedBox(height: 2),
                                  Text(
                                    _packById(target)?.label ?? target,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            Icon(Icons.expand_more,
                                size: 20,
                                color: Theme.of(context).colorScheme.outline),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    SwitchListTile(
                      title: const Text('启用'),
                      value: enabled,
                      onChanged: (v) => setSheetState(() => enabled = v),
                    ),
                    Row(
                      children: [
                        if (!isNew)
                          TextButton(
                            onPressed: () => Get.back(result: 'delete'),
                            child: Text(
                              '删除规则',
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error),
                            ),
                          ),
                        const Spacer(),
                        TextButton(
                          onPressed: () => Get.back(result: false),
                          child: const Text('取消'),
                        ),
                        FilledButton(
                          onPressed: () => Get.back(result: true),
                          child: const Text('保存'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (ok == 'delete') {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('删除规则'),
          content: Text('确定删除规则「${rule!.name}」吗？'),
          actions: [
            TextButton(
              onPressed: () => Get.back(result: false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Get.back(result: true),
              child: const Text('删除'),
            ),
          ],
        ),
      );
      if (confirm == true) {
        setState(() => _rules.remove(rule));
        await AutoReplyBotRepository.saveRules(_rules);
        SmartDialog.showToast('已删除');
      }
      return;
    }
    if (ok != true) return;
    final name = nameCtr.text.trim();
    if (name.isEmpty) {
      SmartDialog.showToast('规则名称不能为空');
      return;
    }
    setState(() {
      if (isNew) {
        _rules.add(
          BotRule(
            id: 'r${DateTime.now().millisecondsSinceEpoch}',
            name: name,
            inc: incCtr.text.trim(),
            exc: excCtr.text.trim(),
            target: target,
            enabled: enabled,
          ),
        );
      } else {
        rule!
          ..name = name
          ..inc = incCtr.text.trim()
          ..exc = excCtr.text.trim()
          ..target = target
          ..enabled = enabled;
      }
    });
    await AutoReplyBotRepository.saveRules(_rules);
    SmartDialog.showToast(isNew ? '已新增' : '已保存');
  }

  // ================= 骨架 =================

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final showAppBar = widget.showAppBar;
    return SimpleScaffold(
      appBar: showAppBar ? AppBar(title: const Text('自动回复机器人')) : null,
      body: ViewInsetsSafeArea(
        child: Column(
          children: [
            // 页签（页名与底栏同串：模拟测试 / 语料包 / 分支规则）
            // 自绘三段页签：仅用基础组件，避免冷门组件在项目主题下渲染异常
            Padding(
              padding: EdgeInsets.fromLTRB(12, 8, 12, showAppBar ? 0 : 8),
              child: Row(
                children: List.generate(4, (i) {
                  const titles = ['模拟测试', '语料包', '分支规则', 'AI设置'];
                  final selected = _tab == i;
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: i < 3 ? 8 : 0),
                      child: Material(
                        color: selected
                            ? theme.colorScheme.primaryContainer
                            : theme.colorScheme.onInverseSurface,
                        borderRadius:
                            const BorderRadius.all(Radius.circular(8)),
                        child: InkWell(
                          borderRadius:
                              const BorderRadius.all(Radius.circular(8)),
                          onTap: () => setState(() {
                            _tab = i;
                            if (_tab != 1) _packDetailId = null;
                          }),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Center(
                              child: Text(
                                titles[i],
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: selected
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                  color: selected
                                      ? theme.colorScheme.onPrimaryContainer
                                      : theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
            Expanded(
              child: switch (_tab) {
                0 => _buildSimTab(theme),
                1 => _buildPacksTab(theme),
                2 => _buildRulesTab(theme),
                _ => _buildAiSettingsTab(theme),
              },
            ),
          ],
        ),
      ),
    );
  }

  /// AI 设置页签：接口地址 / API Key / 模型 / 一键过和谐提示词
  Widget _buildAiSettingsTab(ThemeData theme) {
    final urlCtr = TextEditingController(text: Pref.aiApiUrl);
    final keyCtr = TextEditingController(text: Pref.aiApiKey);
    final modelCtr = TextEditingController(text: Pref.aiModel);
    final promptCtr = TextEditingController(text: Pref.aiPolishPrompt);

    Widget field(String label, TextEditingController ctr, {int maxLines = 1}) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: ctr,
          maxLines: maxLines,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Text(
          'AI 接口（评论区一键过和谐）',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        field('接口地址', urlCtr),
        field('API Key', keyCtr),
        field('模型', modelCtr),
        field('过和谐提示词（{input} 为待改写正文占位符）', promptCtr, maxLines: 8),
        FilledButton.icon(
          onPressed: () async {
            await GStorage.setting.putAll({
              SettingBoxKey.aiApiUrl: urlCtr.text.trim(),
              SettingBoxKey.aiApiKey: keyCtr.text.trim(),
              SettingBoxKey.aiModel: modelCtr.text.trim(),
              SettingBoxKey.aiPolishPrompt: promptCtr.text,
            });
            SmartDialog.showToast('已保存 AI 设置');
          },
          icon: const Icon(Icons.save),
          label: const Text('保存'),
        ),
      ],
    );
  }
}
