import 'dart:math';

/// 人工发评文本处理器。
/// - 和谐字：内置默认表 + 用户自定义（每行"原词 同义词"），全局无差别替换。
/// - 随机表情：每 1~2 句挑一个位置插入；用户已自带表情的段落跳过；
///   处理完若整体末尾没有表情则补一个。
abstract final class CommentTextProcessor {
  /// 内置默认同义表。
  /// 前五组为用户明确指定的基础规则，其后为扩充的常见敏感字/词替换。
  /// 所有替换均为全局无差别替换，用户已接受同音误伤。
  static const List<(String, String)> builtinHarmony = [
    // 用户明确指定的基础五组
    ('脑子', '恼子'),
    ('傻', '刹'),
    ('逼', '毖'),
    ('死', '巳'),
    ('蠢', '醇'),

    // 扩充：脏话/粗口类
    ('傻逼', '刹毖'),
    ('煞笔', '刹毖'),
    ('沙雕', '沙凋'),
    ('傻叉', '刹叉'),
    ('沙比', '沙毖'),
    ('二逼', '二毖'),
    ('装逼', '装毖'),
    ('牛逼', '牛毖'),
    ('逼格', '毖格'),
    ('尼玛', '泥马'),
    ('草泥马', '草泥吗'),
    ('妈的', '吗的'),
    ('他妈', '他吗'),
    ('你妈', '你吗'),
    ('妈卖批', '吗卖毖'),
    ('卖批', '卖毖'),
    ('屌丝', '雕丝'),
    ('吊丝', '雕丝'),
    ('屌', '雕'),
    ('鸡巴', '鸡八'),
    ('几把', '几八'),
    ('妈', '吗'),
    ('草', '曹'),
    ('操', '钞'),
    ('操你', '钞你'),

    // 扩充：贬损/愚笨类
    ('垃圾', '拉机'),
    ('废物', '废舞'),
    ('废柴', '废材'),
    ('智障', '知章'),
    ('弱智', '弱知'),
    ('脑残', '恼残'),
    ('白痴', '白吃'),
    ('呆逼', '呆毖'),
    ('蠢货', '醇货'),
    ('蠢材', '醇材'),
    ('笨蛋', '笨旦'),
    ('贱人', '建人'),
    ('贱货', '建货'),
    ('贱', '建'),

    // 扩充：死亡/厌恶/侮辱类
    ('滚蛋', '棍蛋'),
    ('滚', '棍'),
    ('去死', '去巳'),
    ('找死', '找巳'),
    ('该死', '该巳'),
    ('作死', '作巳'),
    ('死鬼', '巳鬼'),
    ('恶心', '饿心'),
    ('恶心的', '饿心的'),
    ('臭婊', '臭表'),
    ('婊子', '表子'),
    ('烂货', '烂和'),
  ];

  /// 句末标点（中英文），用于切分"一段话"。
  static final RegExp _sentenceEnd = RegExp(r'[。！？!?；;，,、\n]');

  /// 已存在的表情标记，如 [吃瓜]。
  static final RegExp _emojiMark = RegExp(r'\[[^\[\]]+\]');

  /// 文本末尾是否为表情标记。
  static final RegExp _emojiAtEnd = RegExp(r'\[[^\[\]]+\]$');

  /// 段尾标点：在句末标点基础上补充半角句号等常见收尾符号。
  /// 刻意不包含 ']'，避免把表情标记自身的结束括号误当作标点剥掉。
  static final RegExp _trailingPunct = RegExp(
    r'[。！？!?；;，,、.…~～”’）)】》」』]',
  );

  /// 截取名默认边界：起始符 '@'，结束符 ':' 与 '：'（兼容中英文冒号）。
  static const String defaultStripAtNamePrefix = '@';
  static const String defaultStripAtNameSuffix = ':：';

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

  /// 内置规则的可展示文本，供设置页完整展示。
  static String get builtinHarmonyText =>
      builtinHarmony.map((e) => '${e.$1} ${e.$2}').join('\n');

  /// 合成后的同义规则：自定义优先于内置，再按原词长度降序保证长词优先。
  static List<(String, String)> mergedRules(String customRules) {
    final custom = parseHarmonyRules(customRules);
    final rules = <(String, String, int)>[
      for (final e in custom) (e.$1, e.$2, 0),
      for (final e in builtinHarmony) (e.$1, e.$2, 1),
    ]..sort((a, b) {
      final byLength = b.$1.length.compareTo(a.$1.length);
      if (byLength != 0) return byLength;
      return a.$3.compareTo(b.$3); // 自定义(0) 优先于内置(1)
    });
    return rules.map((e) => (e.$1, e.$2)).toList(growable: false);
  }

  /// 和谐字替换（公开给"未勾选表情但仍需和谐字"的场景）。
  /// 使用一次扫描的正则 alternation：长词分支在前，避免长词替换结果
  /// 被后续短词二次破坏（例如「草泥马」被再次替换成「曹泥吗」）。
  static String applyHarmony(String raw, {required String customRules}) {
    if (raw.isEmpty) return raw;
    final rules = mergedRules(customRules);
    if (rules.isEmpty) return raw;
    final replacements = <String, String>{};
    for (final e in rules) {
      replacements.putIfAbsent(e.$1, () => e.$2);
    }
    final pattern = RegExp(rules.map((e) => RegExp.escape(e.$1)).join('|'));
    return raw.replaceAllMapped(
      pattern,
      (match) => replacements[match.group(0)] ?? match.group(0)!,
    );
  }

  /// 发送前过滤词：按空白分割，逐词删除每个词的一次出现（整段置空）。
  /// 词与词之间用空白分隔；为空词或文本为空时不处理。
  static String removeFilterWords(String text, String rawWords) {
    if (text.isEmpty || rawWords.trim().isEmpty) return text;
    var result = text;
    for (final word in rawWords.split(RegExp(r'\s+'))) {
      if (word.isEmpty) continue;
      final index = result.indexOf(word);
      if (index < 0) continue;
      result = result.substring(0, index) +
          result.substring(index + word.length);
    }
    return result;
  }

  /// 截取名：删除所有「起始符 + 名字 + 结束符」片段（含两端），整段置空。
  /// 起始符整体按字面转义；结束符按字符集处理（多个字符任一命中即可）；不跨行。
  /// 兼容工具栏 @ 按钮插入的「@名字 」（无结束符、以空白/行尾收尾）：
  /// 除配置的结束符外，空白与行尾也视为合法结束边界，否则按钮选人后勾截取名
  /// 永远匹配不到，表现为「没有字符截取」。
  ///
  /// 双分支设计（避免误删正文）：
  /// - 分支一：名字后紧跟「结束符或空白」，用宽泛 `.*?` 匹配，保证名字本身
  ///   含标点（如 `张三.李四`）也能截到——这是工具栏选人的主路径。
  /// - 分支二：名字到行尾都无结束符时，用「窄名字体」匹配，窄名字体排除空白、
  ///   起始符字符、结束符字符与常见句读标点，确保 `$` 兜底不会跨越标点把
  ///   `@名字，你好`、`test@example.com` 这类正文整段吞掉。
  static String stripAtName(
    String text, {
    required String prefix,
    required String suffix,
  }) {
    if (text.isEmpty) return text;
    final pre = prefix.isEmpty ? defaultStripAtNamePrefix : prefix;
    final suf = suffix.isEmpty ? defaultStripAtNameSuffix : suffix;
    final preEsc = RegExp.escape(pre);
    final sufChars = suf.split('');
    final sufAlt = sufChars.map(RegExp.escape).join('|');

    // 窄名字体需排除的字符：空白、起始符各字符、结束符各字符、常见句读标点。
    // 在字符类内仅 ']' '\' '^' '-' 需转义，其余按字面写入。
    final excluded = <String>{
      ...pre.split(''),
      ...sufChars,
      ...' \t\n\r',
      ...'，。！？；、,.!?;()（）[]{}<>《》「」『』【】"\'#@',
    };
    final cls = excluded.map((c) {
      switch (c) {
        case ']':
        case '\\':
        case '^':
        case '-':
          return '\\$c';
        default:
          return c;
      }
    }).join();
    final narrowName = '[^$cls]*?';

    // 分支一：preEsc + 宽泛名字 + (结束符|空白)；分支二：preEsc + 窄名字 + 行尾。
    return text.replaceAll(
      RegExp('$preEsc(?:.*?(?:$sufAlt|\\s)|$narrowName\$)'),
      '',
    );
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
    while (end > 0 && _trailingPunct.hasMatch(segment[end - 1])) {
      end--;
    }
    return segment.substring(0, end);
  }

  /// 取字符串末尾连续标点。
  static String _trailingPunctuations(String text) {
    int start = text.length;
    while (start > 0 && _trailingPunct.hasMatch(text[start - 1])) {
      start--;
    }
    return text.substring(start);
  }

  static int _nextGap() => 1 + _rnd.nextInt(2);
}
