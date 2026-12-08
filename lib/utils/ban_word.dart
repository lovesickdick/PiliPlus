abstract final class BanWord {
  /// 空白分隔的关键词转大小写不敏感的"或"正则。
  /// 同时兼容旧版 `|` 分隔的存储值，避免升级后旧设置失效。
  /// 每个词单独转义，避免输入被当作正则语法解析。
  static RegExp build(String input) {
    final words = input
        .split(RegExp(r'[\s|]+'))
        .where((word) => word.isNotEmpty)
        .map(RegExp.escape);
    return RegExp(words.join('|'), caseSensitive: false);
  }

  /// 右键菜单追加一个关键词，返回新的原始输入文本。
  static String append(String raw, String word) {
    final trimmed = word.trim();
    if (trimmed.isEmpty) return raw;
    if (raw.isEmpty) return trimmed;
    return '$raw $trimmed';
  }
}
