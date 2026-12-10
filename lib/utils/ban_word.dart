import 'package:PiliPlus/utils/text_match.dart';

abstract final class BanWord {
  /// 空白分隔的关键词转大小写不敏感的"或"正则。
  /// 同时兼容旧版 `|` 分隔的存储值，避免升级后旧设置失效。
  /// 每个词单独转义，避免输入被当作正则语法解析。
  /// 设置项统一转小写，匹配文本也必须经 [matches] 统一转小写。
  static RegExp build(String input) => TextMatch.buildAnyRegExp(input);

  /// 判断文本是否命中关键词正则。
  /// 文本先统一转小写后再匹配。
  static bool matches(RegExp pattern, String? text) =>
      TextMatch.hasAnyMatch(pattern, text);

  /// 右键菜单追加一个关键词，返回新的原始输入文本。
  static String append(String raw, String word) {
    final trimmed = word.trim();
    if (trimmed.isEmpty) return raw;
    if (raw.isEmpty) return trimmed;
    return '$raw $trimmed';
  }
}
