// 自动回复机器人语料仓库：处理流水线全部语料/规则/开关的持久化层
// 存储位置：GStorage.setting（Hive Box<dynamic>），JSON 编解码；
// 无存档或存档损坏时回退到 AutoReplyBotSeed 种子（来自原脚本 zidongpinglyxionshi2.py AST 提取）。

import 'dart:convert';

import 'package:PiliPlus/models/auto_reply_bot/auto_reply_bot_models.dart';
import 'package:PiliPlus/models/auto_reply_bot/auto_reply_bot_seed.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';

abstract final class AutoReplyBotRepository {
  /// 读取全部语料包；无存档时用种子，损坏时回退种子
  static List<BotPack> loadPacks() {
    try {
      final raw = GStorage.setting.get(SettingBoxKey.autoReplyBotCorpus);
      if (raw is String && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List<dynamic>;
        final packs = list
            .map((e) => BotPack.fromJson(e as Map<String, dynamic>))
            .toList();
        if (packs.isNotEmpty) return packs;
      }
    } catch (_) {
      // 存档损坏，回退种子
    }
    return seedPacks();
  }

  static List<BotPack> seedPacks() => AutoReplyBotSeed.packs();

  static Future<void> savePacks(List<BotPack> packs) => GStorage.setting.put(
    SettingBoxKey.autoReplyBotCorpus,
    jsonEncode(packs.map((p) => p.toJson()).toList()),
  );

  /// 读取分支规则；无存档时用种子，损坏时回退种子
  static List<BotRule> loadRules() {
    try {
      final raw = GStorage.setting.get(SettingBoxKey.autoReplyBotRules);
      if (raw is String && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List<dynamic>;
        final rules = list
            .map((e) => BotRule.fromJson(e as Map<String, dynamic>))
            .toList();
        if (rules.isNotEmpty) return rules;
      }
    } catch (_) {
      // 存档损坏，回退种子
    }
    return AutoReplyBotSeed.rules();
  }

  static Future<void> saveRules(List<BotRule> rules) => GStorage.setting.put(
    SettingBoxKey.autoReplyBotRules,
    jsonEncode(rules.map((r) => r.toJson()).toList()),
  );

  /// 机器人总开关
  static bool loadEnabled() =>
      GStorage.setting.get(SettingBoxKey.autoReplyBotEnabled) as bool? ?? false;

  static Future<void> saveEnabled(bool value) =>
      GStorage.setting.put(SettingBoxKey.autoReplyBotEnabled, value);

  /// 出站净化：拦截词（长词优先替换），来自脚本 BLOCKED_WORDS
  static Map<String, String> blockedWords() => AutoReplyBotSeed.blockedWords();

  /// 句尾表情池（出站净化·句尾加表情），来自脚本 suijimoji
  static List<String> suijimoji() => AutoReplyBotSeed.suijimoji();

  /// 标点后表情池（出站净化·标点后加表情），来自脚本 emoji_list
  static List<String> emojiPunct() => AutoReplyBotSeed.emojiPunct();

  /// 全部语料/规则重置回种子（不影响总开关）
  static Future<void> resetToSeed(List<BotPack> packs, List<BotRule> rules) {
    // 重置时保留用户在包上的启用状态不做特殊处理：直接整体回种子
    return Future.wait([
      savePacks(AutoReplyBotSeed.packs()),
      saveRules(AutoReplyBotSeed.rules()),
    ]);
  }
}
