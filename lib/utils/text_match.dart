/// 设置文本匹配工具。
///
/// 所有“空白/竖线分隔，包含任意一项即命中”的设置判断统一走这里：
/// 设置项和被判断文本全部转为小写后再比较，避免大小写导致漏命中。
abstract final class TextMatch {
  /// 将设置文本拆成规范化关键词列表。
  /// 空白和竖线均视为分隔符；每项统一转小写。
  static List<String> splitWords(String raw) => raw
      .split(RegExp(r'[\s|]+'))
      .map((word) => word.trim().toLowerCase())
      .where((word) => word.isNotEmpty)
      .toList(growable: false);

  /// 单关键词包含判断，设置项和被判断文本统一转小写。
  static bool contains(String? text, String keyword) {
    final normalizedKeyword = keyword.trim().toLowerCase();
    if (normalizedKeyword.isEmpty || text == null || text.isEmpty) return false;
    return text.toLowerCase().contains(normalizedKeyword);
  }

  /// 多关键词包含判断，任意关键词命中即返回 true。
  static bool containsAny(String? text, String keywords) {
    if (text == null || text.isEmpty) return false;
    final lowerText = text.toLowerCase();
    for (final word in splitWords(keywords)) {
      if (lowerText.contains(word)) return true;
    }
    return false;
  }

  /// 由设置文本生成“任意关键词”正则。
  /// 关键词先统一转小写，再逐项转义，避免用户输入被当作正则语法。
  static RegExp buildAnyRegExp(String raw) {
    final words = splitWords(raw).map(RegExp.escape);
    return RegExp(words.join('|'), caseSensitive: false);
  }

  /// 使用“任意关键词”正则判断文本是否命中。
  /// 被判断文本先统一转小写；正则由 [buildAnyRegExp] 生成时，
  /// 设置项也已在构建阶段统一转小写。
  static bool hasAnyMatch(RegExp pattern, String? text) {
    if (text == null || text.isEmpty || pattern.pattern.isEmpty) return false;
    return pattern.hasMatch(text.toLowerCase());
  }
}
