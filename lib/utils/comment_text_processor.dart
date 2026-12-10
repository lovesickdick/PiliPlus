import 'dart:math';

/// 人工发评文本处理器。
/// - 和谐字：内置默认表 + 用户自定义（每行"原词 同义词"），全局无差别替换。
/// - 随机表情：每 1~2 句挑一个位置插入；用户已自带表情的段落跳过；
///   处理完若整体末尾没有表情则补一个。
abstract final class CommentTextProcessor {
  /// 内置默认同义表（含用户给的基础五组并扩充常见敏感字）。
  static const List<(String, String)> builtinHarmony = [
    ('脑子', '恼子'),
    ('傻', '刹'),
    ('逼', '毖'),
    ('死', '巳'),
    ('蠢', '醇'),
    ('妈', '吗'),
    ('屌', '雕'),
    ('尼玛', '泥马'),
    ('草泥马', '草泥吗'),
    ('垃圾', '拉机'),
    ('废物', '废舞'),
    ('智障', '知章'),
    ('白痴', '白吃'),
    ('滚', '棍'),
    ('操', '钞'),
  ];

  /// 句末标点（中英文），用于切分"一段话"。
  static final RegExp _sentenceEnd = RegExp(r'[。！？!?；;，,、\n]');

  /// 已存在的表情标记，如 [吃瓜]。
  static final RegExp _emojiMark = RegExp(r'\[[^\[\]]+\]');

  /// 文本末尾是否为表情标记。
  static final RegExp _emojiAtEnd = RegExp(r'\[[^\[\]]+\]$');

  static final Random _rnd = Random();

  /// 解析用户自定义同义规则：每行"原词 同义词"，空白分隔。
  static List<(String, String)> parseHarmonyRules(String raw) {
    final rules = <(String, String)>[];
    for (final line in raw.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final parts = trimmed.split(RegExp(r'\s+'));
      if (parts.length >= 2) rules.add((parts[0], parts[1]));
    }
    return rules;
  }

  /// 解析表情候选：空白分隔，仅保留形如 [xxx] 的项。
  static List<String> parseEmojis(String raw) {
    return raw
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty && _emojiMark.hasMatch(e))
        .toList();
  }

  /// 合成后的同义规则：内置 + 自定义，按原词长度降序，长词优先。
  static List<(String, String)> mergedRules(String customRules) {
    final rules = <(String, String)>[
      ...parseHarmonyRules(customRules),
      ...builtinHarmony,
    ]..sort((a, b) => b.$1.length.compareTo(a.$1.length));
    return rules;
  }

  /// 和谐字替换（公开给"未勾选表情但仍需和谐字"的场景）。
  static String applyHarmony(String raw, {required String customRules}) {
    if (raw.isEmpty) return raw;
    var result = raw;
    for (final (from, to) in mergedRules(customRules)) {
      if (from.isNotEmpty) result = result.replaceAll(from, to);
    }
    return result;
  }

  /// 取激活方案的候选表情列表。
  static List<String> emojisOfActiveScheme(String schemes, String activeName) {
    for (final line in schemes.split('\n')) {
      final idx = line.indexOf('=');
      if (idx < 0) continue;
      if (line.substring(0, idx).trim() == activeName) {
        return parseEmojis(line.substring(idx + 1));
      }
    }
    // 激活项不存在时回退第一套非空方案
    for (final line in schemes.split('\n')) {
      final idx = line.indexOf('=');
      if (idx >= 0) {
        final list = parseEmojis(line.substring(idx + 1));
        if (list.isNotEmpty) return list;
      }
    }
    return const [];
  }

  /// 插入随机表情（公开给已做和谐字替换的文本）。
  static String insertEmojis(String text, List<String> emojis) {
    if (text.isEmpty || emojis.isEmpty) return text;
    return _insertEmojis(text, emojis);
  }

  static String _insertEmojis(String text, List<String> emojis) {
    final segments = _splitSegments(text);
    if (segments.isEmpty) return text;

    final buffer = StringBuffer();
    var gap = _nextGap();
    var since = 0;

    for (final segment in segments) {
      final core = _coreOf(segment);
      final tail = segment.substring(core.length);
      final hasEmoji = _emojiMark.hasMatch(core);

      if (hasEmoji) {
        // 用户已自带表情：该段之后不再追加，间隔计数归零
        since = 0;
        buffer.write(segment);
        continue;
      }

      since++;
      if (since >= gap) {
        buffer
          ..write(core)
          ..write(emojis[_rnd.nextInt(emojis.length)])
          ..write(tail);
        since = 0;
        gap = _nextGap();
      } else {
        buffer.write(segment);
      }
    }

    // 判断整体文本末尾有没有表情，没有则在末尾补一个
    final trailing = _trailingPunctuations(buffer.toString());
    final body = trailing.isEmpty
        ? buffer.toString()
        : buffer.toString().substring(0, buffer.length - trailing.length);
    if (_emojiAtEnd.firstMatch(body) == null) {
      buffer
        ..clear()
        ..write(body)
        ..write(emojis[_rnd.nextInt(emojis.length)])
        ..write(trailing);
    }
    return buffer.toString();
  }

  /// 按句末标点切段，每段含末尾标点。纯文字无标点时整体为一段。
  static List<String> _splitSegments(String text) {
    final segments = <String>[];
    final current = StringBuffer();
    for (int i = 0; i < text.length; i++) {
      final char = text[i];
      current.write(char);
      if (_sentenceEnd.hasMatch(char)) {
        segments.add(current.toString());
        current.clear();
      }
    }
    if (current.isNotEmpty) segments.add(current.toString());
    return segments;
  }

  /// 去掉段尾连续标点，得到正文。
  static String _coreOf(String segment) {
    int end = segment.length;
    while (end > 0 && _sentenceEnd.hasMatch(segment[end - 1])) {
      end--;
    }
    return segment.substring(0, end);
  }

  /// 取字符串末尾连续标点。
  static String _trailingPunctuations(String text) {
    int start = text.length;
    while (start > 0 && _sentenceEnd.hasMatch(text[start - 1])) {
      start--;
    }
    return text.substring(start);
  }

  static int _nextGap() => 1 + _rnd.nextInt(2);
}
