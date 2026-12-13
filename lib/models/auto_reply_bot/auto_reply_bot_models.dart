import 'dart:convert';

/// 备选：一个语料包里同一用途的多份句子内容
class BotSentenceSet {
  final String name;
  final List<String> sentences;

  const BotSentenceSet({required this.name, required this.sentences});

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'sentences': sentences,
  };

  factory BotSentenceSet.fromJson(Map<String, dynamic> json) => BotSentenceSet(
    name: json['name'] as String? ?? '唯一备选',
    sentences: (json['sentences'] as List<dynamic>? ?? <dynamic>[])
        .cast<String>(),
  );
}

/// 语料包：处理流水线各环节取材的最小容器
class BotPack {
  final String id;
  final String group;
  final String name;
  final String desc;
  final List<BotSentenceSet> versions;
  int active;
  bool enabled;

  BotPack({
    required this.id,
    required this.group,
    required this.name,
    required this.desc,
    required this.versions,
    this.active = 0,
    this.enabled = true,
  });

  /// 当前点选的备选
  BotSentenceSet get current =>
      versions.isNotEmpty ? versions[active.clamp(0, versions.length - 1)] : const BotSentenceSet(name: '', sentences: []);

  /// 总句子数（跨全部备选）
  int get totalSentences =>
      versions.fold(0, (n, v) => n + v.sentences.length);

  /// 引用处显示名：单备选包 = 包名；多备选包 = 包名（备选名）
  String get label =>
      versions.length > 1 ? '$name（${current.name}）' : name;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'group': group,
    'name': name,
    'desc': desc,
    'active': active,
    'enabled': enabled,
    'versions': versions.map((v) => v.toJson()).toList(),
  };

  factory BotPack.fromJson(Map<String, dynamic> json) => BotPack(
    id: json['id'] as String,
    group: json['group'] as String? ?? '主题语料包',
    name: json['name'] as String? ?? '',
    desc: json['desc'] as String? ?? '',
    versions: (json['versions'] as List<dynamic>? ?? <dynamic>[])
        .map((v) => BotSentenceSet.fromJson(v as Map<String, dynamic>))
        .toList(),
    active: json['active'] as int? ?? 0,
    enabled: json['enabled'] as bool? ?? true,
  );
}

/// 分支规则：处理流水线第 4 环的自定义关键词分支
class BotRule {
  final String id;
  String name;
  /// 命中关键词，竖线分隔，任一命中
  String inc;
  /// 排除关键词，命中则跳过本规则
  String exc;
  /// 命中的回复包 id
  String target;
  bool enabled;

  BotRule({
    required this.id,
    required this.name,
    required this.inc,
    required this.exc,
    required this.target,
    this.enabled = true,
  });

  bool get isFallback => inc.isEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'inc': inc,
    'exc': exc,
    'target': target,
    'enabled': enabled,
  };

  factory BotRule.fromJson(Map<String, dynamic> json) => BotRule(
    id: json['id'] as String,
    name: json['name'] as String? ?? '',
    inc: json['inc'] as String? ?? '',
    exc: json['exc'] as String? ?? '',
    target: json['target'] as String? ?? 'zhuanjuc',
    enabled: json['enabled'] as bool? ?? true,
  );
}

/// 模拟运行轨迹：处理流水线单环的判定记录
class BotTraceStep {
  final int ring;
  final String title;
  final String detail;
  final bool hit;

  const BotTraceStep(this.ring, this.title, this.detail, {this.hit = false});

  Map<String, dynamic> toJson() => <String, dynamic>{
    'ring': ring,
    'title': title,
    'detail': detail,
    'hit': hit,
  };

  factory BotTraceStep.fromJson(Map<String, dynamic> json) => BotTraceStep(
    json['ring'] as int? ?? 0,
    json['title'] as String? ?? '',
    json['detail'] as String? ?? '',
    hit: json['hit'] as bool? ?? false,
  );
}

/// 模拟运行结果
class BotRunResult {
  final String input;
  final String cleaned;
  final BotRule? hitRule;
  final String? hitPackId;
  /// 第 5 环最终生效的覆写路由（'短评论'/'超短评论'/'纯数字'/'重复消息'，未命中为 null）
  final String? overrideRoute;
  final String? overridePackId;
  final String? takenSentence;
  final String finalReply;
  final String? secondMessage;
  final List<BotTraceStep> trace;

  const BotRunResult({
    required this.input,
    required this.cleaned,
    this.hitRule,
    this.hitPackId,
    this.overrideRoute,
    this.overridePackId,
    this.takenSentence,
    required this.finalReply,
    this.secondMessage,
    required this.trace,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
    'input': input,
    'cleaned': cleaned,
    'hitRule': hitRule?.toJson(),
    'hitPackId': hitPackId,
    'overrideRoute': overrideRoute,
    'overridePackId': overridePackId,
    'takenSentence': takenSentence,
    'finalReply': finalReply,
    'secondMessage': secondMessage,
    'trace': trace.map((t) => t.toJson()).toList(),
  };

  factory BotRunResult.fromJson(Map<String, dynamic> json) => BotRunResult(
    input: json['input'] as String? ?? '',
    cleaned: json['cleaned'] as String? ?? '',
    hitRule: json['hitRule'] == null
        ? null
        : BotRule.fromJson(json['hitRule'] as Map<String, dynamic>),
    hitPackId: json['hitPackId'] as String?,
    overrideRoute: json['overrideRoute'] as String?,
    overridePackId: json['overridePackId'] as String?,
    takenSentence: json['takenSentence'] as String?,
    finalReply: json['finalReply'] as String? ?? '',
    secondMessage: json['secondMessage'] as String?,
    trace: (json['trace'] as List<dynamic>? ?? <dynamic>[])
        .map((t) => BotTraceStep.fromJson(t as Map<String, dynamic>))
        .toList(),
  );

  static String encodeList(List<BotRunResult> list) =>
      jsonEncode(list.map((r) => r.toJson()).toList());

  static List<BotRunResult> decodeList(String raw) =>
      (jsonDecode(raw) as List<dynamic>)
          .map((r) => BotRunResult.fromJson(r as Map<String, dynamic>))
          .toList();
}
