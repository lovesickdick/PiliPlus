// 自动回复机器人·处理流水线模拟引擎
// 忠实移植原脚本 zidongpinglyxionshi2.py 的 11 环执行序：
// 1 轮询消息 → 2 目标评论门控 → 3 文本清洗 → 4 分支规则 → 5 自动覆写层
// → 6 取句 → 7 复读检测 → 8 出站净化 → 9 发送+举报 → 10 第二条 AI 回复通道 → 11 空闲状态机
// 模拟阶段：第 9 环不真实发送；第 10 环 AI 生成以"洗后句子"包随机代抽占位。
// 规则匹配按项目约定统一走 TextMatch（设置项与文本统一转小写）。

import 'dart:math';

import 'package:PiliPlus/models/auto_reply_bot/auto_reply_bot_models.dart';
import 'package:PiliPlus/utils/text_match.dart';

/// 模拟运行跨次状态（对应脚本全局变量）
class BotSimState {
  /// 已回复过的清洗后内容（脚本 oldneirong，"#"拼接，子串即判重复）
  String oldNeirong = '';

  /// 上条清洗后评论（脚本 _last_comment_content）
  String lastCommentContent = '';

  /// 连续复制计数（脚本 _consecutive_dup_count）
  int consecutiveDupCount = 0;

  /// 上条 AI 回复文本（脚本 _last_ai_reply_text）
  String? lastAiReplyText;

  /// AI 回复历史（脚本 _ai_reply_history，供复读检测比对）
  final List<String> aiReplyHistory = <String>[];

  /// 空闲状态机阶段（脚本 _auto_spam_state：0 未触发 / 1 已首次触发）
  int autoSpamState = 0;

  /// 清空全部跨次状态（对应脚本进程重启）
  void reset() {
    oldNeirong = '';
    lastCommentContent = '';
    consecutiveDupCount = 0;
    lastAiReplyText = null;
    aiReplyHistory.clear();
    autoSpamState = 0;
  }
}

abstract final class AutoReplyBotEngine {
  static final Random _rand = Random();

  // ---------- 包查找 ----------
  static BotPack? packById(List<BotPack> packs, String? id) {
    if (id == null) return null;
    for (final p in packs) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// 包可取句：启用且当前备选有句子
  static bool _packUsable(BotPack? p) =>
      p != null && p.enabled && p.current.sentences.isNotEmpty;

  static String _pick(List<String> list) => list[_rand.nextInt(list.length)];

  /// 兜底取句池：t10 兜底回复包可用则用之；否则任意可用包；全不可用给占位句
  static List<String> _fallbackSentences(List<BotPack> packs) {
    final fb = packById(packs, 't10');
    if (_packUsable(fb)) return fb!.current.sentences;
    for (final p in packs) {
      if (_packUsable(p)) return p.current.sentences;
    }
    return const ['……'];
  }

  // ---------- 第 3 环 文本清洗（脚本主流程 1513-1522） ----------
  static String cleanText(String input) {
    String t = input
        .replaceAll('，', '')
        .replaceAll('。', '')
        .replaceAll('？', '')
        .replaceAll('.', '')
        .replaceAll(',', '')
        .replaceAll('?', '');
    if (t.contains(':')) {
      t = t.split(':')[1];
    }
    // 去掉 [xxx] 标记（脚本 replace_brackets）
    return t.replaceAll(RegExp(r'\[.*?\]'), '');
  }

  // ---------- 码点语义辅助（脚本 Python len() 按 Unicode 码点计数） ----------
  /// 码点数（对应 Python len()）
  static int _charLen(String s) => s.runes.length;

  /// 码点字符列表（对应 Python 逐字符遍历；避免 UTF-16 代理对拆坏 emoji）
  static List<String> _chars(String s) =>
      s.runes.map((r) => String.fromCharCode(r)).toList();

  // ---------- 第 7 环 相似度（忠实移植 difflib.SequenceMatcher(None,a,b).ratio） ----------
  static double textSimilarity(String a, String b) {
    String cleanOne(String s) {
      s = s.replaceAll(RegExp(r'\[.*?\]'), '');
      const puncts = '，。？！.,?;:：；！、';
      for (final ch in puncts.split('')) {
        s = s.replaceAll(ch, '');
      }
      return s;
    }

    final xs = _chars(cleanOne(a));
    final ys = _chars(cleanOne(b));
    if (xs.isEmpty || ys.isEmpty) return 0.0;
    final m = _difflibMatchTotal(xs, ys);
    return 2 * m / (xs.length + ys.length);
  }

  /// 移植 difflib.SequenceMatcher.get_matching_blocks 的匹配总量
  /// （无 junk；autojunk：len(b)>=200 时把出现次数 > len(b)//100+1 的高频字符剔除）
  static int _difflibMatchTotal(List<String> a, List<String> b) {
    final b2j = <String, List<int>>{};
    for (var j = 0; j < b.length; j++) {
      b2j.putIfAbsent(b[j], () => <int>[]).add(j);
    }
    final n = b.length;
    if (n >= 200) {
      final ntest = n ~/ 100 + 1;
      b2j.removeWhere((_, idxs) => idxs.length > ntest);
    }
    var total = 0;
    final queue = <List<int>>[
      [0, a.length, 0, b.length],
    ];
    while (queue.isNotEmpty) {
      final q = queue.removeLast();
      final alo = q[0], ahi = q[1], blo = q[2], bhi = q[3];
      // find_longest_match（无 junk）：最长匹配块
      var besti = alo, bestj = blo, bestsize = 0;
      final j2len = <int, int>{};
      for (var i = alo; i < ahi; i++) {
        final newj2len = <int, int>{};
        final idxs = b2j[a[i]];
        if (idxs != null) {
          for (final j in idxs) {
            if (j < blo) continue;
            if (j >= bhi) break;
            final k = (j2len[j - 1] ?? 0) + 1;
            newj2len[j] = k;
            if (k > bestsize) {
              besti = i - k + 1;
              bestj = j - k + 1;
              bestsize = k;
            }
          }
        }
        j2len
          ..clear()
          ..addAll(newj2len);
      }
      // difflib 原文：向两端延伸最佳匹配（isbjunk 恒 false——本移植无 junk）
      // 注意即便 bestsize==0（autojunk 清空 b2j 时），也可从 (alo,blo) 延伸出匹配
      while (besti > alo && bestj > blo && a[besti - 1] == b[bestj - 1]) {
        besti--;
        bestj--;
        bestsize++;
      }
      while (besti + bestsize < ahi &&
          bestj + bestsize < bhi &&
          a[besti + bestsize] == b[bestj + bestsize]) {
        bestsize++;
      }
      if (bestsize > 0) {
        total += bestsize;
        if (alo < besti && blo < bestj) {
          queue.add([alo, besti, blo, bestj]);
        }
        if (besti + bestsize < ahi && bestj + bestsize < bhi) {
          queue.add([besti + bestsize, ahi, bestj + bestsize, bhi]);
        }
      }
    }
    return total;
  }

  // ---------- 第 8 环 出站净化（脚本 process_text / filter_blocked_words / append_emoji） ----------
  static String processText(String text) {
    // 中文标点转英文标点
    text = text.replaceAll('，', ',').replaceAll('。', '.').replaceAll('？', '?');
    // 清除 AI 回复特征
    text = text.replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => m.group(1)!);
    text = text.replaceAllMapped(RegExp(r'\*(.+?)\*'), (m) => m.group(1)!);
    text = text.replaceAll('*', '');
    text = text.replaceAll('—', '').replaceAll('–', '');
    text = text.replaceAllMapped(RegExp(r'#{1,6}\s*'), (m) => '');
    text = text.replaceAllMapped(RegExp(r'^\s*[-•·]\s+', multiLine: true), (
      m,
    ) => '');
    text = text.replaceAllMapped(RegExp(r'^\s*\d+[.）、]\s+', multiLine: true), (
      m,
    ) => '');
    text = text.replaceAllMapped(RegExp(r' {2,}'), (m) => ' ');
    text = text.trim();
    // 标点后随机表情（emoji_list 4 条；池为空则跳过）
    if (_emojiPunct.isEmpty) return text;
    return text.replaceAllMapped(
      RegExp(r'(?<![\]\d])([,.?])'),
      (m) => '${m.group(1)}${_pick(_emojiPunct)}',
    );
  }

  /// 拦截词替换：长词优先（脚本 BLOCKED_WORDS 长度降序遍历）
  static String filterBlockedWords(
    String text,
    List<MapEntry<String, String>> sortedWords,
  ) {
    for (final e in sortedWords) {
      text = text.replaceAll(e.key, e.value);
    }
    return text;
  }

  /// 表情追加：句中 [xxx] 随机替换 → 去尾部残余 → 尾部追加一个随机表情
  static String appendEmoji(String text, List<String> suijimoji) {
    if (suijimoji.isEmpty) return text;
    text = text.replaceAllMapped(
      RegExp(r'\[[^\[\]]*\]'),
      (m) => _pick(suijimoji),
    );
    text = text.replaceAll(RegExp(r'(\[[^\[\]]*\])+$'), '');
    return '$text${_pick(suijimoji)}';
  }

  // ---------- 第 10 环 判定（脚本 is_questioning_ai / is_garbled_text） ----------
  static bool isQuestioningAi(String content) {
    const keywords = [
      'ai',
      'AI',
      '机器人',
      '人机',
      '机器',
      '自动生成',
      '你是ai',
      '你是机器人',
    ];
    final lower = content.toLowerCase();
    for (final k in keywords) {
      if (lower.contains(k.toLowerCase())) return true;
    }
    return false;
  }

  static bool isGarbledText(String content) {
    if (content.isEmpty) return true;
    // 对应脚本 re.sub(r'[\s\W]', '')：仅保留字母/数字/下划线/汉字等文字字符
    final cleaned = content.replaceAll(
      RegExp(r'[^\p{L}\p{N}_]', unicode: true),
      '',
    );
    if (_charLen(cleaned) < 2) return true;
    if (RegExp(r'^\d+$').hasMatch(cleaned)) return true;
    if (_chars(cleaned).toSet().length <= 2 && _charLen(cleaned) > 3) {
      return true;
    }
    return false;
  }

  /// 数字干扰（脚本 generate_number_reply 5 种 pattern）
  static String generateNumberReply() {
    const digits = '123456789';
    String d(int n) => digits[_rand.nextInt(n)];
    switch (_rand.nextInt(5)) {
      case 0:
        return d(9) * (_rand.nextInt(4) + 3); // 3~6 次
      case 1:
        return List.generate(
          _rand.nextInt(5) + 4,
          (_) => d(9),
        ).join(); // 4~8 位
      case 2:
        return '${d(3)}${d(3)}${d(3)}';
      case 3:
        final pair = ['11', '22', '33', '66', '99'][_rand.nextInt(5)];
        return pair * (_rand.nextInt(2) + 2); // 2~3 次
      default:
        final base = ['666', '888', '999', '123', '321', '456'][_rand
            .nextInt(6)];
        final tail = ['', '', '6', '8', '9'][_rand.nextInt(5)];
        return '$base$tail';
    }
  }

  // ---------- 主入口 ----------
  static BotRunResult simulate({
    required String input,
    required List<BotPack> packs,
    required List<BotRule> rules,
    required BotSimState state,
    required List<String> emojiPunct,
    required List<String> suijimoji,
    String nickname = '模拟用户',
    bool simulateAi = true,
  }) {
    _emojiPunct = emojiPunct;
    final trace = <BotTraceStep>[];
    BotRule? hitRule;
    String? hitPackId;
    String? overrideRoute;
    String? overridePackId;
    String endju = '';
    var isDuplicate = false;

    BotPack? routePack(String? id) => packById(packs, id);

    // ===== 第 1 环 轮询消息 =====
    trace.add(
      BotTraceStep(1, '轮询消息', '模拟输入到达："${input.isEmpty ? '（空）' : input}"'),
    );

    // ===== 第 2 环 目标评论门控 =====
    trace.add(
      const BotTraceStep(2, '目标评论门控', '模拟输入直接视为目标评论，通过门控', hit: true),
    );

    // ===== 第 3 环 文本清洗 =====
    final cleaned = cleanText(input);
    trace.add(
      BotTraceStep(3, '文本清洗', '去除标点：，。？.,?；冒号后截取；去掉 [xxx] 标记 → "$cleaned"'),
    );

    // ===== 第 4 环 分支规则（脚本 elif 链，首次命中；兜底规则排最后兜底） =====
    // 先判断全部非兜底规则（列表顺序即脚本 elif 顺序），全部未命中才轮到兜底规则
    for (final r in rules) {
      if (!r.enabled || r.isFallback) continue;
      final isHit = TextMatch.containsAny(cleaned, r.inc) &&
          (r.exc.isEmpty || !TextMatch.containsAny(cleaned, r.exc));
      if (isHit) {
        hitRule = r;
        hitPackId = r.target;
        break;
      }
    }
    if (hitRule == null) {
      for (final r in rules) {
        if (!r.enabled || !r.isFallback) continue;
        hitRule = r;
        hitPackId = r.target;
        break;
      }
    }
    if (hitRule != null) {
      final p = routePack(hitRule.target);
      String packHint = '';
      if (p == null) {
        packHint = '（该回复包不存在/已删除，后续环节将回退兜底回复包）';
      } else if (!p.enabled) {
        packHint = '（该回复包当前已停用，后续环节将回退兜底回复包）';
      } else if (p.current.sentences.isEmpty) {
        packHint = '（该回复包当前备选无句子，后续环节将回退兜底回复包）';
      }
      trace.add(
        BotTraceStep(
          4,
          '分支规则',
          '命中规则「${hitRule.name}」→ 命中的回复包：${p?.label ?? hitRule.target}$packHint',
          hit: true,
        ),
      );
    } else {
      trace.add(const BotTraceStep(4, '分支规则', '全部规则未命中（含兜底规则未启用或已删除）'));
    }

    // ===== 第 5 环 自动覆写层（脚本覆写顺序：后者覆盖前者） =====
    final cleanedLen = _charLen(cleaned);
    List<String>? effective;
    String effectiveFrom = '';
    BotPack? listPack = routePack(hitPackId);
    if (_packUsable(listPack)) {
      effective = listPack!.current.sentences;
      effectiveFrom = listPack.label;
    }
    if (cleanedLen < 10) {
      final p = routePack('duanju');
      overrideRoute = '短评论';
      overridePackId = 'duanju';
      if (_packUsable(p)) {
        effective = p!.current.sentences;
        effectiveFrom = p.label;
      } else {
        effective = null;
        effectiveFrom = '';
      }
    }
    if (cleanedLen < 3) {
      final p = routePack('chaoduan');
      overrideRoute = '超短评论';
      overridePackId = 'chaoduan';
      if (_packUsable(p)) {
        effective = p!.current.sentences;
        effectiveFrom = p.label;
      } else {
        effective = null;
        effectiveFrom = '';
      }
    }
    if (cleaned.isNotEmpty && RegExp(r'^\d+$').hasMatch(cleaned)) {
      final p = routePack('shuzi');
      overrideRoute = '纯数字';
      overridePackId = 'shuzi';
      if (_packUsable(p)) {
        effective = p!.current.sentences;
        effectiveFrom = p.label;
      } else {
        effective = null;
        effectiveFrom = '';
      }
    }
    // 连续复制追踪（脚本：与本条清洗后内容比对）
    if (cleaned == state.lastCommentContent) {
      state.consecutiveDupCount += 1;
    } else {
      state.consecutiveDupCount = 0;
      state.lastCommentContent = cleaned;
    }
    // 重复消息检测：脚本 `neirong in oldneirong`（子串即判重复）
    if (state.oldNeirong.contains(cleaned)) {
      final p = routePack('chongfu');
      overrideRoute = '重复消息';
      overridePackId = 'chongfu';
      isDuplicate = true;
      if (_packUsable(p)) {
        effective = p!.current.sentences;
        effectiveFrom = p.label;
      } else {
        effective = null;
        effectiveFrom = '';
      }
    }
    final overrideDesc = overrideRoute == null
        ? '未命中，沿用分支规则去向（${effectiveFrom.isEmpty ? '无可取句列表' : effectiveFrom}）'
        : '$overrideRoute 命中 → 覆写为 ${effectiveFrom.isEmpty ? '空列表（取句时兜底）' : effectiveFrom}';
    trace.add(BotTraceStep(5, '自动覆写层', overrideDesc, hit: overrideRoute != null));

    // ===== 第 6 环 取句 =====
    if (isDuplicate) {
      endju = _packUsable(routePack('chongfu'))
          ? _pick(routePack('chongfu')!.current.sentences)
          : _pick(_fallbackSentences(packs));
      trace.add(BotTraceStep(6, '取句', '重复消息 → 直接取句："${_short(endju)}"', hit: true));
    } else if (cleanedLen < 3 || cleanedLen < 10) {
      if (effective != null && effective.isNotEmpty) {
        endju = _pick(effective);
        trace.add(
          BotTraceStep(6, '取句', '字数 $cleanedLen（${cleanedLen < 3 ? '超短评论' : '短评论'}）→ 从 $effectiveFrom 随机取句："${_short(endju)}"'),
        );
      } else {
        endju = _pick(_fallbackSentences(packs));
        trace.add(
          BotTraceStep(6, '取句', '字数 $cleanedLen 但列表为空 → 兜底回复包（t10）随机取句："${_short(endju)}"', hit: true),
        );
      }
    } else {
      // 正常长度：脚本 ai_select_from_washed（AI 从"洗后句子"包挑选）
      if (simulateAi) {
        final aiPack = routePack('ai1');
        endju = _packUsable(aiPack) ? _pick(aiPack!.current.sentences) : '';
        trace.add(
          BotTraceStep(6, '取句',
              '正常长度（$cleanedLen 字）→ AI 从"洗后句子"包代抽（模拟占位，未接入真实 AI）："${_short(endju)}"'),
        );
      } else {
        endju = '';
        trace.add(const BotTraceStep(6, '取句', '正常长度但 AI 模拟关闭 → 未取句'));
      }
      if (endju.isEmpty) {
        endju = _pick(_fallbackSentences(packs));
        trace.add(BotTraceStep(6, '取句', 'AI 取句失败 → 兜底回复包（t10）随机取句："${_short(endju)}"', hit: true));
      }
    }
    final takenSentence = endju;

    // ===== 第 7 环 复读检测 =====
    if (!isDuplicate && state.aiReplyHistory.isNotEmpty) {
      // 脚本语义：按历史顺序找到首个相似度 ≥ 0.55 的回复即停
      double? hitSim;
      for (final past in state.aiReplyHistory) {
        final sim = textSimilarity(cleaned, past);
        if (sim >= 0.55) {
          hitSim = sim;
          break;
        }
      }
      if (hitSim != null) {
        final p = routePack('t9');
        endju = _packUsable(p)
            ? _pick(p!.current.sentences)
            : _pick(_fallbackSentences(packs));
        trace.add(
          BotTraceStep(7, '复读检测',
              '与历史回复相似度 ${hitSim.toStringAsFixed(2)} ≥ 0.55（首个命中）→ 复读检测回复："${_short(endju)}"', hit: true),
        );
      } else {
        trace.add(const BotTraceStep(7, '复读检测', '与历史回复相似度均未达 0.55，不触发'));
      }
    } else {
      trace.add(
        BotTraceStep(7, '复读检测', isDuplicate ? '重复消息路径，跳过复读检测' : '无历史 AI 回复可比对，跳过'),
      );
    }

    // ===== 第 8 环 出站净化（脚本固定顺序：① process_text → ② 拦截词 → ③ 表情） =====
    final sortedWords = _sortedBlockedWords(packs, rules);
    final purified = appendEmoji(
      filterBlockedWords(processText(endju), sortedWords),
      suijimoji,
    );
    trace.add(
      BotTraceStep(8, '出站净化', '标点转英文 + AI 痕迹清除 + 标点后表情 → 拦截词长词优先替换 → 句中/句尾表情 → "$purified"'),
    );
    final finalReply = '回复 @$nickname :$purified';

    // ===== 第 9 环 发送+举报（模拟占位，不接真实发送） =====
    trace.add(
      BotTraceStep(9, '发送+举报', '模拟测试：不真实发送（实际脚本发送后立即以 reason=7 举报该评论）'),
    );

    // ===== 第 10 环 第二条 AI 回复通道 =====
    String? secondMessage;
    final channelOpen = !isDuplicate || state.consecutiveDupCount >= 1;
    if (channelOpen) {
      final original = input;
      if (isQuestioningAi(original) || isGarbledText(original)) {
        final numberReply = generateNumberReply();
        secondMessage = '回复 @$nickname :${filterBlockedWords(numberReply, sortedWords)}';
        state.lastAiReplyText = numberReply;
        state.aiReplyHistory.add(numberReply);
        trace.add(
          BotTraceStep(10, '第二条 AI 回复通道',
              isQuestioningAi(original) ? '质疑机器人判定命中 → 数字干扰："${_short(numberReply)}"' : '乱码判定命中 → 数字干扰："${_short(numberReply)}"',
              hit: true),
        );
      } else if (state.consecutiveDupCount >= 1 && state.lastAiReplyText != null) {
        final reused = state.lastAiReplyText!.replaceAll('<就是这样>', '');
        secondMessage = '回复 @$nickname :${appendEmoji(filterBlockedWords(processText(reused), sortedWords), suijimoji)}';
        trace.add(
          BotTraceStep(10, '第二条 AI 回复通道',
              '连续复制（第 ${state.consecutiveDupCount + 1} 次）→ 复用上次 AI 回复："${_short(reused)}"', hit: true),
        );
      } else if (simulateAi) {
        // 脚本：延时 60 秒后 generate_ai_reply（真实 AI 生成）；模拟以"洗后句子"代抽占位
        final aiPack = routePack('ai1');
        final aiReply = _packUsable(aiPack)
            ? _pick(aiPack!.current.sentences).replaceAll('<就是这样>', '')
            : '';
        String aiDetail;
        if (aiReply.isNotEmpty) {
          secondMessage = '回复 @$nickname :${appendEmoji(filterBlockedWords(processText(aiReply), sortedWords), suijimoji)}';
          state.lastAiReplyText = aiReply;
          state.aiReplyHistory.add(aiReply);
          aiDetail = '延时 60 秒 AI 生成（模拟以"洗后句子"代抽占位，未接入真实 AI）："${_short(aiReply)}"';
        } else if (effective != null && effective.isNotEmpty) {
          // 脚本 AI 失败回退：从当前分支/覆写列表再发一条
          final fb = _pick(effective);
          secondMessage = '回复 @$nickname :${appendEmoji(filterBlockedWords(processText(fb), sortedWords), suijimoji)}';
          aiDetail = 'AI 生成失败 → 从 $effectiveFrom 回退再发："${_short(fb)}"';
        } else {
          aiDetail = 'AI 生成失败且分支列表为空 → 跳过回退';
        }
        trace.add(
          BotTraceStep(10, '第二条 AI 回复通道', aiDetail, hit: true),
        );
      } else {
        trace.add(const BotTraceStep(10, '第二条 AI 回复通道', 'AI 模拟关闭，跳过生成'));
      }
    } else {
      trace.add(const BotTraceStep(10, '第二条 AI 回复通道', '重复消息且非连续复制，本通道不开启'));
    }

    // 状态登记（脚本：仅非重复时记入 oldneirong；thelast/endju 更新）
    if (!isDuplicate) {
      state.oldNeirong += '#$cleaned#';
    }

    // ===== 第 11 环 空闲状态机（时间驱动，模拟环境仅展示判定） =====
    trace.add(
      BotTraceStep(11, '空闲状态机',
          '时段 6:00~次日 2:00 内：无新回复 25 分钟首次触发，之后每 46 分钟循环；取句来源："闲时列表"包；当前阶段：${state.autoSpamState == 0 ? '未触发' : '已首次触发'}'),
    );

    return BotRunResult(
      input: input,
      cleaned: cleaned,
      hitRule: hitRule,
      hitPackId: hitPackId,
      overrideRoute: overrideRoute,
      overridePackId: overridePackId,
      takenSentence: takenSentence,
      finalReply: finalReply,
      secondMessage: secondMessage,
      trace: trace,
    );
  }

  static List<String> _emojiPunct = const [];

  static String _short(String s) {
    final chars = _chars(s);
    return chars.length > 30 ? '${chars.take(30).join()}…' : s;
  }

  /// 拦截词长词优先排序（缓存于种子解析，避免每次模拟重复排序）
  static List<MapEntry<String, String>>? _cachedSortedWords;

  static List<MapEntry<String, String>> _sortedBlockedWords(
    List<BotPack> packs,
    List<BotRule> rules,
  ) {
    final cached = _cachedSortedWords;
    if (cached != null) return cached;
    // 直接从仓库取拦截词（引擎不依赖仓库以保持可测；由页面在调用前注入）
    final words = _blockedWordsProvider?.call() ?? const <String, String>{};
    // Python sorted 稳定：同长词保持字典插入序（Dart sort 不保证稳定，用索引 tiebreak 复刻）
    final entries = words.entries.toList();
    final order = List<int>.generate(entries.length, (i) => i)
      ..sort((x, y) {
        final kx = entries[x].key.length, ky = entries[y].key.length;
        return kx != ky ? ky.compareTo(kx) : x.compareTo(y);
      });
    final sorted = [for (final i in order) entries[i]];
    _cachedSortedWords = sorted;
    return sorted;
  }

  /// 页面初始化时注入拦截词来源（避免引擎反向依赖仓库）
  static Map<String, String> Function()? _blockedWordsProvider;
  static void setBlockedWordsProvider(Map<String, String> Function()? p) =>
      _blockedWordsProvider = p;
}
