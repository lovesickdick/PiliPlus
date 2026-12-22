// 评论批量举报·数据模型
// 队列项、限流状态、删除退避状态、配置、执行器结果、导入结果。

/// 举报队列项状态（失败项保留队列，达到最大重试次数后标记 failed）
class CommentReportItem {
  CommentReportItem({
    required this.rpid,
    required this.oid,
    required this.type,
    required this.mid,
    this.content = '',
    this.sourceUrl = '',
    this.addedAt = 0,
    this.retryCount = 0,
    this.lastAttemptAt = 0,
    this.lastError = '',
    this.failed = false,
    this.autoAdded = false,
  });

  /// 评论 id
  final int rpid;

  /// 评论区所属对象 id（视频 aid / 动态 id 等），按评论数据直接取
  final int oid;

  /// 评论区类型（视频=1、动态=11 等），按评论数据真实值，不硬编码
  final int type;

  /// 评论作者 mid（一键举报黑名单按此匹配）
  final int mid;

  /// 入队时评论内容快照
  final String content;

  /// 来源页 URL
  final String sourceUrl;

  /// 入队时间戳(ms)
  final int addedAt;

  /// 失败次数（达到配置上限后标记 failed）
  int retryCount;

  /// 最近一次尝试时间戳(ms)
  int lastAttemptAt;

  /// 最近一次错误信息
  String lastError;

  /// 是否已停止自动重试（保留在队列中）
  bool failed;

  /// 是否由一键举报黑名单自动入队
  final bool autoAdded;

  /// 按 oid+type 分组键
  String get groupKey => '$oid:$type';

  Map<String, dynamic> toJson() => <String, dynamic>{
    'rpid': rpid,
    'oid': oid,
    'type': type,
    'mid': mid,
    'content': content,
    'sourceUrl': sourceUrl,
    'addedAt': addedAt,
    'retryCount': retryCount,
    'lastAttemptAt': lastAttemptAt,
    'lastError': lastError,
    'failed': failed,
    'autoAdded': autoAdded,
  };

  factory CommentReportItem.fromJson(Map<String, dynamic> json) =>
      CommentReportItem(
        rpid: _toInt(json['rpid']),
        oid: _toInt(json['oid']),
        type: _toInt(json['type']),
        mid: _toInt(json['mid']),
        content: json['content']?.toString() ?? '',
        sourceUrl: json['sourceUrl']?.toString() ?? '',
        addedAt: _toInt(json['addedAt']),
        retryCount: _toInt(json['retryCount']),
        lastAttemptAt: _toInt(json['lastAttemptAt']),
        lastError: json['lastError']?.toString() ?? '',
        failed: json['failed'] == true,
        autoAdded: json['autoAdded'] == true,
      );
}

int _toInt(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

double _toDouble(dynamic value, [double fallback = 0]) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim()) ?? fallback;
  return fallback;
}

/// 举报限流状态（全部持久化，跨重启保留）
class CommentReportLimitState {
  CommentReportLimitState({
    this.lastSuccessTime = 0,
    this.gapLevel = 1,
    this.backoffLevel = 0,
    this.consecutiveSuccess = 0,
    this.pauseUntil = 0,
    this.dailyKey = '',
    this.dailyCount = 0,
    List<int>? successTimes,
  }) : successTimes = successTimes ?? <int>[];

  /// 上次成功举报时间戳(ms)
  int lastSuccessTime;

  /// 相邻成功间隔等级（1=基线）
  int gapLevel;

  /// 频率限制退避级数
  int backoffLevel;

  /// 连续成功次数（驱动间隔等级回落）
  int consecutiveSuccess;

  /// 风控/IP 暂停截止时间戳(ms)
  int pauseUntil;

  /// 日计数所属自然日 yyyy-MM-dd
  String dailyKey;

  /// 当日成功举报数
  int dailyCount;

  /// 滑动窗口内的成功时间戳(ms)
  List<int> successTimes;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'lastSuccessTime': lastSuccessTime,
    'gapLevel': gapLevel,
    'backoffLevel': backoffLevel,
    'consecutiveSuccess': consecutiveSuccess,
    'pauseUntil': pauseUntil,
    'dailyKey': dailyKey,
    'dailyCount': dailyCount,
    'successTimes': successTimes,
  };

  factory CommentReportLimitState.fromJson(Map<String, dynamic> json) =>
      CommentReportLimitState(
        lastSuccessTime: _toInt(json['lastSuccessTime']),
        gapLevel: _toInt(json['gapLevel'], 1).clamp(1, 999).toInt(),
        backoffLevel: _toInt(json['backoffLevel']).clamp(0, 999).toInt(),
        consecutiveSuccess: _toInt(json['consecutiveSuccess']),
        pauseUntil: _toInt(json['pauseUntil']),
        dailyKey: json['dailyKey']?.toString() ?? '',
        dailyCount: _toInt(json['dailyCount']),
        successTimes: (json['successTimes'] as List<dynamic>?)
            ?.map((e) => _toInt(e))
            .where((e) => e > 0)
            .toList(),
      );
}

/// 批量删除退避状态（独立于举报限流）
class CommentReportDeleteState {
  CommentReportDeleteState({this.backoffLevel = 0, this.backoffUntil = 0});

  /// 删除 -509 退避级数（60s × 2^(level-1)，封顶 30min）
  int backoffLevel;

  /// 删除退避截止时间戳(ms)
  int backoffUntil;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'backoffLevel': backoffLevel,
    'backoffUntil': backoffUntil,
  };

  factory CommentReportDeleteState.fromJson(Map<String, dynamic> json) =>
      CommentReportDeleteState(
        backoffLevel: _toInt(json['backoffLevel']).clamp(0, 999).toInt(),
        backoffUntil: _toInt(json['backoffUntil']),
      );
}

/// 限流配置（默认值沿用油猴脚本 CFG 的保守值）
class CommentReportConfig {
  const CommentReportConfig({
    this.baseIntervalMs = 60000,
    this.jitterMin = 1.0,
    this.jitterMax = 1.6,
    this.dailyLimit = 80,
    this.dailyWarn = 70,
    this.successGapBaseMs = 480000,
    this.successGapGrow = 1.5,
    this.successGapCapMs = 1800000,
    this.gapLevelMax = 6,
    this.rateLimitCodes = const <int>[12019, -509],
    this.backoffBaseMs = 60000,
    this.backoffMaxMs = 1800000,
    this.backoffFactor = 2,
    this.riskPauseMs = 1800000,
    this.ipPauseMs = 1800000,
    this.alreadyCode = 12008,
    this.rlWindowMs = 3600000,
    this.rlMaxInWindow = 8,
    this.minGapMs = 120000,
    this.maxRetries = 3,
    this.deleteIntervalMs = 1000,
    this.deleteBackoffBaseMs = 60000,
    this.deleteBackoffCapMs = 1800000,
    this.deleteMaxRetries = 3,
  });

  final int baseIntervalMs;
  final double jitterMin;
  final double jitterMax;
  final int dailyLimit;
  final int dailyWarn;
  final int successGapBaseMs;
  final double successGapGrow;
  final int successGapCapMs;
  final int gapLevelMax;
  final List<int> rateLimitCodes;
  final int backoffBaseMs;
  final int backoffMaxMs;
  final int backoffFactor;
  final int riskPauseMs;
  final int ipPauseMs;
  final int alreadyCode;
  final int rlWindowMs;
  final int rlMaxInWindow;
  final int minGapMs;

  /// 失败项最大重试次数（达到后保留队列并标记 failed，不再自动处理）
  final int maxRetries;

  final int deleteIntervalMs;
  final int deleteBackoffBaseMs;
  final int deleteBackoffCapMs;

  /// 删除 -509 连续重试上限（达到后保留队列并跳过该项，继续下一条）
  final int deleteMaxRetries;

  CommentReportConfig copyWith({
    int? baseIntervalMs,
    double? jitterMin,
    double? jitterMax,
    int? dailyLimit,
    int? dailyWarn,
    int? successGapBaseMs,
    double? successGapGrow,
    int? successGapCapMs,
    int? gapLevelMax,
    List<int>? rateLimitCodes,
    int? backoffBaseMs,
    int? backoffMaxMs,
    int? backoffFactor,
    int? riskPauseMs,
    int? ipPauseMs,
    int? alreadyCode,
    int? rlWindowMs,
    int? rlMaxInWindow,
    int? minGapMs,
    int? maxRetries,
    int? deleteIntervalMs,
    int? deleteBackoffBaseMs,
    int? deleteBackoffCapMs,
    int? deleteMaxRetries,
  }) => CommentReportConfig(
    baseIntervalMs: baseIntervalMs ?? this.baseIntervalMs,
    jitterMin: jitterMin ?? this.jitterMin,
    jitterMax: jitterMax ?? this.jitterMax,
    dailyLimit: dailyLimit ?? this.dailyLimit,
    dailyWarn: dailyWarn ?? this.dailyWarn,
    successGapBaseMs: successGapBaseMs ?? this.successGapBaseMs,
    successGapGrow: successGapGrow ?? this.successGapGrow,
    successGapCapMs: successGapCapMs ?? this.successGapCapMs,
    gapLevelMax: gapLevelMax ?? this.gapLevelMax,
    rateLimitCodes: rateLimitCodes ?? this.rateLimitCodes,
    backoffBaseMs: backoffBaseMs ?? this.backoffBaseMs,
    backoffMaxMs: backoffMaxMs ?? this.backoffMaxMs,
    backoffFactor: backoffFactor ?? this.backoffFactor,
    riskPauseMs: riskPauseMs ?? this.riskPauseMs,
    ipPauseMs: ipPauseMs ?? this.ipPauseMs,
    alreadyCode: alreadyCode ?? this.alreadyCode,
    rlWindowMs: rlWindowMs ?? this.rlWindowMs,
    rlMaxInWindow: rlMaxInWindow ?? this.rlMaxInWindow,
    minGapMs: minGapMs ?? this.minGapMs,
    maxRetries: maxRetries ?? this.maxRetries,
    deleteIntervalMs: deleteIntervalMs ?? this.deleteIntervalMs,
    deleteBackoffBaseMs: deleteBackoffBaseMs ?? this.deleteBackoffBaseMs,
    deleteBackoffCapMs: deleteBackoffCapMs ?? this.deleteBackoffCapMs,
    deleteMaxRetries: deleteMaxRetries ?? this.deleteMaxRetries,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'baseIntervalMs': baseIntervalMs,
    'jitterMin': jitterMin,
    'jitterMax': jitterMax,
    'dailyLimit': dailyLimit,
    'dailyWarn': dailyWarn,
    'successGapBaseMs': successGapBaseMs,
    'successGapGrow': successGapGrow,
    'successGapCapMs': successGapCapMs,
    'gapLevelMax': gapLevelMax,
    'rateLimitCodes': rateLimitCodes,
    'backoffBaseMs': backoffBaseMs,
    'backoffMaxMs': backoffMaxMs,
    'backoffFactor': backoffFactor,
    'riskPauseMs': riskPauseMs,
    'ipPauseMs': ipPauseMs,
    'alreadyCode': alreadyCode,
    'rlWindowMs': rlWindowMs,
    'rlMaxInWindow': rlMaxInWindow,
    'minGapMs': minGapMs,
    'maxRetries': maxRetries,
    'deleteIntervalMs': deleteIntervalMs,
    'deleteBackoffBaseMs': deleteBackoffBaseMs,
    'deleteBackoffCapMs': deleteBackoffCapMs,
    'deleteMaxRetries': deleteMaxRetries,
  };

  factory CommentReportConfig.fromJson(Map<String, dynamic> json) {
    const def = CommentReportConfig();
    final rawCodes = json['rateLimitCodes'];
    final codes = rawCodes is List
        ? rawCodes
              .map((e) => _toInt(e, -999))
              .where((e) => e != -999)
              .toList()
        : null;
    return CommentReportConfig(
      baseIntervalMs: _toInt(json['baseIntervalMs'], def.baseIntervalMs)
          .clamp(0, 86400000)
          .toInt(),
      jitterMin: _toDouble(json['jitterMin'], def.jitterMin)
          .clamp(0.0, 10.0)
          .toDouble(),
      jitterMax: _toDouble(json['jitterMax'], def.jitterMax)
          .clamp(0.0, 10.0)
          .toDouble(),
      dailyLimit: _toInt(json['dailyLimit'], def.dailyLimit)
          .clamp(1, 100000)
          .toInt(),
      dailyWarn: _toInt(json['dailyWarn'], def.dailyWarn)
          .clamp(0, 100000)
          .toInt(),
      successGapBaseMs: _toInt(json['successGapBaseMs'], def.successGapBaseMs)
          .clamp(0, 86400000)
          .toInt(),
      successGapGrow: _toDouble(json['successGapGrow'], def.successGapGrow)
          .clamp(1.0, 10.0)
          .toDouble(),
      successGapCapMs: _toInt(json['successGapCapMs'], def.successGapCapMs)
          .clamp(0, 86400000)
          .toInt(),
      gapLevelMax: _toInt(json['gapLevelMax'], def.gapLevelMax)
          .clamp(1, 100)
          .toInt(),
      rateLimitCodes: (codes == null || codes.isEmpty)
          ? def.rateLimitCodes
          : codes,
      backoffBaseMs: _toInt(json['backoffBaseMs'], def.backoffBaseMs)
          .clamp(0, 86400000)
          .toInt(),
      backoffMaxMs: _toInt(json['backoffMaxMs'], def.backoffMaxMs)
          .clamp(0, 86400000)
          .toInt(),
      backoffFactor: _toInt(json['backoffFactor'], def.backoffFactor)
          .clamp(1, 10)
          .toInt(),
      riskPauseMs: _toInt(json['riskPauseMs'], def.riskPauseMs)
          .clamp(0, 86400000)
          .toInt(),
      ipPauseMs: _toInt(json['ipPauseMs'], def.ipPauseMs)
          .clamp(0, 86400000)
          .toInt(),
      alreadyCode: _toInt(json['alreadyCode'], def.alreadyCode),
      rlWindowMs: _toInt(json['rlWindowMs'], def.rlWindowMs)
          .clamp(1000, 86400000)
          .toInt(),
      rlMaxInWindow: _toInt(json['rlMaxInWindow'], def.rlMaxInWindow)
          .clamp(1, 100000)
          .toInt(),
      minGapMs: _toInt(json['minGapMs'], def.minGapMs)
          .clamp(0, 86400000)
          .toInt(),
      maxRetries: _toInt(json['maxRetries'], def.maxRetries)
          .clamp(1, 100)
          .toInt(),
      deleteIntervalMs: _toInt(json['deleteIntervalMs'], def.deleteIntervalMs)
          .clamp(0, 600000)
          .toInt(),
      deleteBackoffBaseMs:
          _toInt(json['deleteBackoffBaseMs'], def.deleteBackoffBaseMs)
              .clamp(0, 86400000)
              .toInt(),
      deleteBackoffCapMs:
          _toInt(json['deleteBackoffCapMs'], def.deleteBackoffCapMs)
              .clamp(0, 86400000)
              .toInt(),
      deleteMaxRetries: _toInt(json['deleteMaxRetries'], def.deleteMaxRetries)
          .clamp(1, 100)
          .toInt(),
    );
  }
}

/// 举报/删除执行器返回结果（由 HTTP 层适配）
class CommentReportApiResult {
  const CommentReportApiResult({this.code, this.message = ''});

  final int? code;
  final String message;
}

/// 单条举报结果分类（按 code 优先，避免 -412 被“频繁”关键词截胡）
enum ReportOutcome {
  success,
  already,
  rateLimited,
  riskControl,
  ipLimited,
  unknown,
}

/// 举报消费阶段（供底部面板展示）
enum ReportPhase {
  idle,
  waiting,
  reporting,
  result,
  paused,
  dailyLimit,
}

/// 最近一次举报结果
class CommentReportLastResult {
  const CommentReportLastResult({
    required this.rpid,
    required this.code,
    required this.message,
    required this.outcome,
    required this.time,
  });

  final int rpid;
  final int? code;
  final String message;
  final ReportOutcome outcome;
  final int time;
}

/// 导入结果
class CommentReportImportResult {
  const CommentReportImportResult({
    this.added = 0,
    this.duplicated = 0,
    this.invalid = 0,
    this.errors = const <String>[],
  });

  final int added;
  final int duplicated;
  final int invalid;
  final List<String> errors;
}
