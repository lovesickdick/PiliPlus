// 评论批量举报·服务层
// 职责：队列、限流器、错误码分级、持久化、并发锁、可中断等待（取消令牌）、自动消费循环。
// 队列项自带 oid/type，执行时按项自身 oid/type 举报，禁止用当前页 OID 套用全部 rpid。

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:PiliPlus/http/reply.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/comment_report/comment_report_models.dart';
import 'package:PiliPlus/services/comment_report/comment_report_limiter.dart';
import 'package:PiliPlus/services/comment_report/comment_report_repository.dart';
import 'package:flutter/foundation.dart';

/// 举报执行器：由 HTTP 层注入（阶段二接 ReplyHttp.reportRaw）
typedef CommentReportExecutor =
    Future<CommentReportApiResult> Function(
      CommentReportItem item,
      int reasonType,
      String reasonDesc,
    );

/// 删除执行器：由 HTTP 层注入（阶段二接 VideoHttp.replyDelRaw）
typedef CommentReportDeleteExecutor =
    Future<CommentReportApiResult> Function(CommentReportItem item);

class CommentReportService extends ChangeNotifier {
  CommentReportService._();

  static final CommentReportService instance = CommentReportService._();

  final Random _random = Random();

  /// 限流配置（默认沿用油猴脚本 CFG 的保守值）
  CommentReportConfig config = const CommentReportConfig();

  final List<CommentReportItem> _queue = <CommentReportItem>[];
  CommentReportLimitState _limitState = CommentReportLimitState();
  CommentReportDeleteState _deleteState = CommentReportDeleteState();
  final List<int> _blackMids = <int>[];

  bool _initialized = false;
  bool _enabled = false;
  bool _processing = false;
  bool _pendingWake = false;
  int _generation = 0;
  int _reasonType = CommentReportRepository.defaultReasonType;
  String _reasonDesc = '';

  ReportPhase _phase = ReportPhase.idle;
  String _statusMessage = '';
  int? _currentRpid;
  CommentReportLastResult? _lastResult;

  Completer<void>? _waitCompleter;
  Timer? _resumeTimer;

  CommentReportExecutor? _reportExecutor;
  CommentReportDeleteExecutor? _deleteExecutor;

  // 批量删除运行态（独立于举报消费循环：固定间隔、-509 独立退避、不复用举报冷却）
  bool _deleteRunning = false;
  int _deleteGeneration = 0;
  int _deleteTotal = 0;
  int _deleteDone = 0;
  int _deleteSuccess = 0;
  int _deleteFail = 0;
  String _deleteStatusMessage = '';
  int? _deleteCurrentRpid;
  Completer<void>? _deleteWaitCompleter;

  // 批量举报进度（底部悬浮条显示）
  int _progressTotal = 0;
  int _progressDone = 0;

  // ---------- 只读状态 ----------
  bool get isInitialized => _initialized;
  bool get isRunning => _enabled;
  bool get isProcessing => _processing;
  List<CommentReportItem> get queue => List.unmodifiable(_queue);
  int get totalCount => _queue.length;
  int get pendingCount => _queue.where((e) => !e.failed).length;
  int get failedCount => _queue.where((e) => e.failed).length;
  int get dailyCount => _limitState.dailyCount;
  int get dailyLimit => config.dailyLimit;
  int get gapLevel => _limitState.gapLevel;
  int get backoffLevel => _limitState.backoffLevel;
  int get pauseUntil => _limitState.pauseUntil;
  int get reasonType => _reasonType;
  String get reasonDesc => _reasonDesc;
  ReportPhase get phase => _phase;
  String get statusMessage => _statusMessage;
  int? get currentRpid => _currentRpid;
  CommentReportLastResult? get lastResult => _lastResult;
  List<int> get blackMids => List.unmodifiable(_blackMids);
  CommentReportLimitState get limitState => _limitState;
  CommentReportDeleteState get deleteState => _deleteState;
  bool get isDeleting => _deleteRunning;
  int get deleteTotal => _deleteTotal;
  int get deleteDone => _deleteDone;
  int get deleteSuccessCount => _deleteSuccess;
  int get deleteFailCount => _deleteFail;
  String get deleteStatusMessage => _deleteStatusMessage;
  int? get deleteCurrentRpid => _deleteCurrentRpid;
  int get progressTotal => _progressTotal;
  int get progressDone => _progressDone;
  double get progress => _progressTotal <= 0
      ? 0.0
      : (_progressDone / _progressTotal).clamp(0.0, 1.0).toDouble();

  /// 当前滑动窗口内的成功数（只读计算，不修改状态）
  int get slidingCount {
    final now = DateTime.now().millisecondsSinceEpoch;
    return _limitState.successTimes
        .where((t) => now - t < config.rlWindowMs)
        .length;
  }

  /// 按 oid+type 分组视图
  Map<String, List<CommentReportItem>> get groupedByOidType {
    final map = <String, List<CommentReportItem>>{};
    for (final item in _queue) {
      map.putIfAbsent(item.groupKey, () => <CommentReportItem>[]).add(item);
    }
    return map;
  }

  static String todayKey([DateTime? time]) {
    final d = time ?? DateTime.now();
    final month = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$month-$day';
  }

  /// 从存储恢复状态；开启状态持久化，重启后队列非空则自动续跑
  void init() {
    if (_initialized) return;
    _initialized = true;
    _bindDefaultExecutors();
    config = CommentReportRepository.loadConfig();
    _queue
      ..clear()
      ..addAll(CommentReportRepository.loadQueue());
    _limitState = CommentReportRepository.loadLimitState();
    _deleteState = CommentReportRepository.loadDeleteState();
    _enabled = CommentReportRepository.loadEnabled();
    _reasonType = CommentReportRepository.loadReasonType();
    _reasonDesc = CommentReportRepository.loadReasonDesc();
    _blackMids
      ..clear()
      ..addAll(CommentReportRepository.loadBlackMids());
    final savedTotal = CommentReportRepository.loadProgressTotal();
    final savedDone = CommentReportRepository.loadProgressDone();
    if (savedTotal >= 0 && savedDone >= 0 && savedTotal >= savedDone) {
      _progressTotal = savedTotal;
      _progressDone = savedDone;
    } else {
      _progressTotal = _queue.length;
      _progressDone = _queue.where((e) => e.failed).length;
    }
    _rolloverDailyIfNeeded();
    notifyListeners();
    if (_enabled && _hasProcessable()) {
      _wake();
    }
  }

  void setReportExecutor(CommentReportExecutor? executor) {
    _reportExecutor = executor;
    if (executor != null && _enabled && _hasProcessable()) {
      _wake();
    }
  }

  void setDeleteExecutor(CommentReportDeleteExecutor? executor) {
    _deleteExecutor = executor;
  }

  /// 默认执行器：举报走网页 cookie 接口 ReplyHttp.reportRaw，删除走 VideoHttp.replyDelRaw
  void _bindDefaultExecutors() {
    _reportExecutor ??= (item, reasonType, reasonDesc) => ReplyHttp.reportRaw(
      rpid: item.rpid,
      oid: item.oid,
      type: item.type,
      reasonType: reasonType,
      reasonDesc: reasonDesc,
    );
    _deleteExecutor ??= (item) => VideoHttp.replyDelRaw(
      type: item.type,
      oid: item.oid,
      rpid: item.rpid,
    );
  }

  // ---------- 队列操作 ----------
  bool addItem({
    required int rpid,
    required int oid,
    required int type,
    required int mid,
    String content = '',
    String sourceUrl = '',
    bool autoAdded = false,
  }) {
    if (rpid <= 0 || oid <= 0 || type <= 0) return false;
    if (_contains(rpid, oid, type)) return false;
    _queue.add(
      CommentReportItem(
        rpid: rpid,
        oid: oid,
        type: type,
        mid: mid,
        content: content,
        sourceUrl: sourceUrl,
        addedAt: DateTime.now().millisecondsSinceEpoch,
        autoAdded: autoAdded,
      ),
    );
    _persistQueue();
    _progressTotal++;
    _persistProgress();
    notifyListeners();
    if (_enabled) _wake();
    return true;
  }

  /// 批量入队（多选批量操作）：按 rpid+oid+type 去重，返回实际新增条数
  int addItems(Iterable<CommentReportItem> items, {bool autoAdded = false}) {
    var added = 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final item in items) {
      if (item.rpid <= 0 || item.oid <= 0 || item.type <= 0) continue;
      if (_contains(item.rpid, item.oid, item.type)) continue;
      _queue.add(
        CommentReportItem(
          rpid: item.rpid,
          oid: item.oid,
          type: item.type,
          mid: item.mid,
          content: item.content,
          sourceUrl: item.sourceUrl,
          addedAt: item.addedAt > 0 ? item.addedAt : now,
          autoAdded: autoAdded || item.autoAdded,
        ),
      );
      added++;
    }
    if (added == 0) return 0;
    _persistQueue();
    _progressTotal += added;
    _persistProgress();
    notifyListeners();
    if (_enabled) _wake();
    return added;
  }

  /// 一键举报黑自动入队：仅命中名单的评论作者才入队；
  /// 在评论项 build 中调用，因此通知与唤醒延后到微任务，避免 build 期间同步 notify。
  bool enqueueAuto(CommentReportItem item) {
    if (!isBlackMid(item.mid)) return false;
    if (item.rpid <= 0 || item.oid <= 0 || item.type <= 0) return false;
    if (_contains(item.rpid, item.oid, item.type)) return false;
    _queue.add(
      CommentReportItem(
        rpid: item.rpid,
        oid: item.oid,
        type: item.type,
        mid: item.mid,
        content: item.content,
        sourceUrl: item.sourceUrl,
        addedAt: DateTime.now().millisecondsSinceEpoch,
        autoAdded: true,
      ),
    );
    _persistQueue();
    _progressTotal++;
    _persistProgress();
    scheduleMicrotask(() {
      notifyListeners();
      if (_enabled) _wake();
    });
    return true;
  }

  /// 批量加入一键举报黑名单（增量），返回实际新增人数
  int addBlackMids(Iterable<int> mids) {
    var added = 0;
    for (final mid in mids) {
      if (mid <= 0 || _blackMids.contains(mid)) continue;
      _blackMids.add(mid);
      added++;
    }
    if (added == 0) return 0;
    unawaited(CommentReportRepository.saveBlackMids(_blackMids));
    notifyListeners();
    return added;
  }

  bool _contains(int rpid, int oid, int type) =>
      _queue.any((e) => e.rpid == rpid && e.oid == oid && e.type == type);

  bool removeItem(int rpid) {
    final before = _queue.length;
    final removed = _queue.where((e) => e.rpid == rpid && !e.failed).length;
    _queue.removeWhere((e) => e.rpid == rpid);
    if (_queue.length == before) return false;
    if (removed > 0) {
      _progressTotal = max(_progressDone, _progressTotal - removed);
      _persistProgress();
    }
    _persistQueue();
    notifyListeners();
    return true;
  }

  bool removeItemExact(int rpid, int oid, int type) {
    final before = _queue.length;
    final removed = _queue
        .where(
          (e) => e.rpid == rpid && e.oid == oid && e.type == type && !e.failed,
        )
        .length;
    _queue.removeWhere(
      (e) => e.rpid == rpid && e.oid == oid && e.type == type,
    );
    if (_queue.length == before) return false;
    if (removed > 0) {
      _progressTotal = max(_progressDone, _progressTotal - removed);
      _persistProgress();
    }
    _persistQueue();
    notifyListeners();
    return true;
  }

  void clearQueue() {
    if (_queue.isEmpty) return;
    _queue.clear();
    _progressTotal = _progressDone;
    _persistProgress();
    _persistQueue();
    notifyListeners();
  }

  /// 重置失败标记与重试计数，重新进入自动消费
  void retryFailed() {
    var changed = 0;
    for (final e in _queue) {
      if (e.failed) {
        e.failed = false;
        e.retryCount = 0;
        e.lastError = '';
        changed++;
      }
    }
    if (changed == 0) return;
    _progressDone = max(0, _progressDone - changed);
    _persistProgress();
    _persistQueue();
    notifyListeners();
    if (_enabled) _wake();
  }

  /// 更新限流配置并通知监听者（设置页调用，悬浮条即时刷新）
  void updateConfig(CommentReportConfig next) {
    config = next;
    unawaited(CommentReportRepository.saveConfig(next));
    notifyListeners();
  }

  // ---------- 理由（举报时取当前选中值） ----------
  void setReasonType(int value) {
    if (value == _reasonType) return;
    _reasonType = value;
    unawaited(CommentReportRepository.saveReasonType(value));
    notifyListeners();
  }

  void setReasonDesc(String value) {
    if (value == _reasonDesc) return;
    _reasonDesc = value;
    unawaited(CommentReportRepository.saveReasonDesc(value));
    notifyListeners();
  }

  // ---------- 一键举报黑名单（独立存储，与本地屏蔽无关） ----------
  bool isBlackMid(int mid) => _blackMids.contains(mid);

  bool addBlackMid(int mid) {
    if (mid <= 0 || _blackMids.contains(mid)) return false;
    _blackMids.add(mid);
    unawaited(CommentReportRepository.saveBlackMids(_blackMids));
    notifyListeners();
    return true;
  }

  bool removeBlackMid(int mid) {
    if (!_blackMids.remove(mid)) return false;
    unawaited(CommentReportRepository.saveBlackMids(_blackMids));
    notifyListeners();
    return true;
  }

  void setBlackMids(Iterable<int> mids) {
    final next = mids.where((e) => e > 0).toSet().toList();
    _blackMids
      ..clear()
      ..addAll(next);
    unawaited(CommentReportRepository.saveBlackMids(_blackMids));
    notifyListeners();
  }

  // ---------- 开启 / 停止（取消令牌） ----------
  void start() {
    if (_enabled) {
      _wake();
      return;
    }
    _enabled = true;
    unawaited(CommentReportRepository.saveEnabled(true));
    if (_hasProcessable()) {
      _phase = ReportPhase.waiting;
      _statusMessage = '等待开始';
    }
    notifyListeners();
    _wake();
  }

  void stop() {
    if (!_enabled && !_processing) return;
    _enabled = false;
    _generation++;
    _pendingWake = false;
    _resumeTimer?.cancel();
    _resumeTimer = null;
    _cancelWait();
    unawaited(CommentReportRepository.saveEnabled(false));
    _phase = ReportPhase.idle;
    _statusMessage = '已停止';
    _currentRpid = null;
    notifyListeners();
  }

  // ---------- 批量删除（独立通道：固定间隔 + -509 独立退避，不复用举报冷却） ----------
  /// 开始批量删除；已在删除中或没有有效项时返回 false
  bool batchDelete(List<CommentReportItem> items) {
    if (_deleteRunning) return false;
    final valid = <CommentReportItem>[];
    final seen = <String>{};
    for (final item in items) {
      if (item.rpid <= 0 || item.oid <= 0 || item.type <= 0) continue;
      if (!seen.add(_deleteKey(item))) continue;
      valid.add(item);
    }
    if (valid.isEmpty) return false;
    final generation = ++_deleteGeneration;
    _deleteRunning = true;
    _deleteTotal = valid.length;
    _deleteDone = 0;
    _deleteSuccess = 0;
    _deleteFail = 0;
    _deleteStatusMessage = '开始批量删除，共 ${valid.length} 条';
    notifyListeners();
    unawaited(_runDeleteLoop(valid, generation));
    return true;
  }

  void stopDelete() {
    if (!_deleteRunning) return;
    _deleteGeneration++;
    _deleteRunning = false;
    _cancelDeleteWait();
    _deleteCurrentRpid = null;
    _deleteStatusMessage = '已停止批量删除';
    notifyListeners();
  }

  Future<void> _runDeleteLoop(
    List<CommentReportItem> items,
    int generation,
  ) async {
    final done = <String>{};
    final attempts = <String, int>{};
    var fatal = false;
    try {
      while (_deleteRunning && generation == _deleteGeneration) {
        final item = _nextDeleteItem(items, done);
        if (item == null) break;
        final key = _deleteKey(item);

        // 持久化的删除退避（含重启后续用）
        final now = DateTime.now().millisecondsSinceEpoch;
        if (_deleteState.backoffUntil > 0 &&
            _deleteState.backoffUntil <= now) {
          _deleteState.backoffUntil = 0;
          _persistDeleteState();
        }
        if (_deleteState.backoffUntil > now) {
          final remain = _deleteState.backoffUntil - now;
          _deleteCurrentRpid = item.rpid;
          _deleteStatusMessage =
              '删除退避中，剩余 ${(remain / 1000).ceil()}s（等级 L${_deleteState.backoffLevel}）';
          notifyListeners();
          final waited = await _sleepDeleteInterruptible(remain, generation);
          if (!waited) break;
          _deleteState.backoffUntil = 0;
          _persistDeleteState();
        }

        final executor = _deleteExecutor;
        if (executor == null) {
          _deleteStatusMessage = '删除执行器未配置';
          notifyListeners();
          break;
        }

        _deleteCurrentRpid = item.rpid;
        _deleteStatusMessage = '正在删除 rpid ${item.rpid}';
        notifyListeners();

        CommentReportApiResult result;
        try {
          result = await executor(item);
        } catch (e) {
          result = CommentReportApiResult(message: '请求异常: $e');
        }
        if (!_deleteRunning || generation != _deleteGeneration) break;

        final code = result.code;
        final message = result.message;
        final finishedAt = DateTime.now().millisecondsSinceEpoch;

        if (code == 0 ||
            code == 12022 ||
            code == -404 ||
            code == 12006 ||
            message.contains('已经')) {
          done.add(key);
          _deleteDone++;
          _deleteSuccess++;
          if (_deleteState.backoffLevel > 0) {
            _deleteState.backoffLevel--;
          }
          _deleteState.backoffUntil = 0;
          _persistDeleteState();
          _deleteStatusMessage = code == 0
              ? '删除成功 rpid ${item.rpid}'
              : '已删除或不存在，跳过 rpid ${item.rpid}';
        } else if (code == -101 || code == -111) {
          done.add(key);
          _deleteDone++;
          _deleteFail++;
          fatal = true;
          _deleteStatusMessage = '登录态失效(code $code)，终止批量删除';
        } else if (code == -403) {
          done.add(key);
          _deleteDone++;
          _deleteFail++;
          _deleteStatusMessage = '权限不足(-403)，跳过 rpid ${item.rpid}';
        } else if (code == -509 || code == -412 || message.contains('频繁')) {
          final tries = (attempts[key] ?? 0) + 1;
          attempts[key] = tries;
          _deleteState.backoffLevel++;
          final waitMs = CommentReportLimiter.deleteBackoffMs(
            _deleteState.backoffLevel,
            config,
          );
          _deleteState.backoffUntil = finishedAt + waitMs;
          _persistDeleteState();
          if (tries >= config.deleteMaxRetries) {
            done.add(key);
            _deleteDone++;
            _deleteFail++;
            _deleteStatusMessage =
                '删除受限(code ${code ?? '-'}) 重试达上限，跳过 rpid ${item.rpid}';
          } else {
            _deleteStatusMessage =
                '删除受限(code ${code ?? '-'})，退避 L${_deleteState.backoffLevel} ${waitMs ~/ 1000}s 后重试 rpid ${item.rpid}';
          }
        } else {
          final tries = (attempts[key] ?? 0) + 1;
          attempts[key] = tries;
          if (tries >= config.deleteMaxRetries) {
            done.add(key);
            _deleteDone++;
            _deleteFail++;
            _deleteStatusMessage =
                '删除失败 code ${code ?? '-'}，重试达上限跳过 rpid ${item.rpid}';
          } else {
            _deleteStatusMessage =
                '删除失败 code ${code ?? '-'} $message，稍后重试 rpid ${item.rpid}';
          }
        }
        _deleteCurrentRpid = null;
        notifyListeners();
        if (fatal) break;

        // 固定间隔（最后一条不再等待）
        if (_nextDeleteItem(items, done) != null) {
          final waited = await _sleepDeleteInterruptible(
            config.deleteIntervalMs,
            generation,
          );
          if (!waited) break;
        }
      }
    } finally {
      if (generation == _deleteGeneration) {
        _deleteRunning = false;
        _deleteCurrentRpid = null;
        _deleteStatusMessage = fatal
            ? '$_deleteStatusMessage（成功 $_deleteSuccess，失败/跳过 $_deleteFail）'
            : '批量删除结束：共 $_deleteTotal 条，成功 $_deleteSuccess，失败/跳过 $_deleteFail';
        notifyListeners();
      }
    }
  }

  CommentReportItem? _nextDeleteItem(
    List<CommentReportItem> items,
    Set<String> done,
  ) {
    for (final item in items) {
      if (!done.contains(_deleteKey(item))) return item;
    }
    return null;
  }

  String _deleteKey(CommentReportItem item) =>
      '${item.oid}:${item.type}:${item.rpid}';

  Future<bool> _sleepDeleteInterruptible(int ms, int generation) async {
    if (!_deleteRunning || generation != _deleteGeneration) return false;
    if (ms <= 0) return true;
    final completer = Completer<void>();
    _deleteWaitCompleter = completer;
    final timer = Timer(Duration(milliseconds: ms), () {
      if (!completer.isCompleted) completer.complete();
    });
    try {
      await completer.future;
    } finally {
      timer.cancel();
      if (identical(_deleteWaitCompleter, completer)) {
        _deleteWaitCompleter = null;
      }
    }
    return _deleteRunning && generation == _deleteGeneration;
  }

  void _cancelDeleteWait() {
    final completer = _deleteWaitCompleter;
    _deleteWaitCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  void _persistDeleteState() =>
      unawaited(CommentReportRepository.saveDeleteState(_deleteState));

  /// 错误码分级（按 code 优先，避免 -412 被“频繁/过多”关键词截胡）
  ReportOutcome classify(CommentReportApiResult result) {
    final code = result.code;
    final message = result.message;
    if (code == 0) return ReportOutcome.success;
    if (code == config.alreadyCode) return ReportOutcome.already;
    if (code == -412) return ReportOutcome.ipLimited;
    if (code == -352) return ReportOutcome.riskControl;
    if (message.contains('请求过于频繁')) return ReportOutcome.ipLimited;
    if ((code != null && config.rateLimitCodes.contains(code)) ||
        message.contains('频率') ||
        message.contains('频繁') ||
        message.contains('过多')) {
      return ReportOutcome.rateLimited;
    }
    if (message.contains('已经')) return ReportOutcome.already;
    if (message.contains('风控') || message.contains('验证')) {
      return ReportOutcome.riskControl;
    }
    return ReportOutcome.unknown;
  }

  // ---------- 导入 / 导出 ----------
  String exportJson() => jsonEncode(_queue.map((e) => e.toJson()).toList());

  /// 导入对象数组；缺 oid/type 的项拒绝；按 rpid+oid+type 去重
  CommentReportImportResult importJson(String raw) {
    dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return const CommentReportImportResult(
        invalid: 1,
        errors: <String>['JSON 解析失败'],
      );
    }
    if (decoded is! List) {
      return const CommentReportImportResult(
        invalid: 1,
        errors: <String>['导入内容必须为数组'],
      );
    }
    var added = 0;
    var duplicated = 0;
    var invalid = 0;
    final errors = <String>[];
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < decoded.length; i++) {
      final entry = decoded[i];
      if (entry is! Map<String, dynamic>) {
        invalid++;
        errors.add('第 ${i + 1} 项不是对象');
        continue;
      }
      final item = CommentReportItem.fromJson(entry);
      if (item.rpid <= 0 || item.oid <= 0 || item.type <= 0) {
        invalid++;
        errors.add('第 ${i + 1} 项缺少 rpid/oid/type');
        continue;
      }
      if (_contains(item.rpid, item.oid, item.type)) {
        duplicated++;
        continue;
      }
      _queue.add(
        CommentReportItem(
          rpid: item.rpid,
          oid: item.oid,
          type: item.type,
          mid: item.mid,
          content: item.content,
          sourceUrl: item.sourceUrl,
          addedAt: item.addedAt > 0 ? item.addedAt : now,
          autoAdded: item.autoAdded,
        ),
      );
      added++;
    }
    if (added > 0) {
      _persistQueue();
      _progressTotal += added;
      _persistProgress();
      notifyListeners();
      if (_enabled) _wake();
    }
    return CommentReportImportResult(
      added: added,
      duplicated: duplicated,
      invalid: invalid,
      errors: errors,
    );
  }

  // ---------- 内部：消费循环 ----------
  bool _hasProcessable() => _queue.any((e) => !e.failed);

  CommentReportItem? _nextItem() {
    for (final item in _queue) {
      if (!item.failed) return item;
    }
    return null;
  }

  void _wake() {
    if (!_enabled) return;
    if (_reportExecutor == null) return;
    if (_processing) {
      _pendingWake = true;
      return;
    }
    if (!_hasProcessable()) return;
    _processing = true;
    unawaited(_runLoop());
  }

  Future<void> _runLoop() async {
    final generation = _generation;
    try {
      while (_enabled && generation == _generation) {
        _rolloverDailyIfNeeded();
        final now = DateTime.now().millisecondsSinceEpoch;

        if (_limitState.pauseUntil > 0 && _limitState.pauseUntil <= now) {
          _limitState.pauseUntil = 0;
          _persistLimit();
        }
        if (_limitState.pauseUntil > now) {
          final remain = _limitState.pauseUntil - now;
          _phase = ReportPhase.paused;
          _statusMessage = '暂停中，剩余 ${(remain / 60000).ceil()} 分钟';
          notifyListeners();
          final ok = await _sleepInterruptible(
            remain,
            generation,
            onTick: (left) {
              _statusMessage = '暂停中，剩余 ${(left / 60000).ceil()} 分钟';
              notifyListeners();
            },
          );
          if (!ok) break;
          _limitState.pauseUntil = 0;
          _persistLimit();
          continue;
        }

        if (_limitState.dailyCount >= config.dailyLimit) {
          _phase = ReportPhase.dailyLimit;
          _statusMessage = '已达本日举报上限 ${config.dailyLimit} 条，明日自动恢复';
          notifyListeners();
          _scheduleResume(_durationUntilNextDay());
          break;
        }

        final item = _nextItem();
        if (item == null) {
          _phase = ReportPhase.idle;
          _currentRpid = null;
          _statusMessage = _queue.isEmpty ? '队列为空' : '队列剩余项均已达最大重试次数';
          notifyListeners();
          break;
        }

        final executor = _reportExecutor;
        if (executor == null) {
          _phase = ReportPhase.idle;
          _currentRpid = null;
          _statusMessage = '举报执行器未配置';
          notifyListeners();
          break;
        }

        final plan = CommentReportLimiter.computeWait(
          state: _limitState,
          now: now,
          cfg: config,
          jitter: CommentReportLimiter.nextJitter(config, _random),
        );
        _currentRpid = item.rpid;
        _phase = ReportPhase.waiting;
        _statusMessage = '等待 ${(plan.totalMs / 1000).round()}s 后举报';
        notifyListeners();

        final ok = await _sleepInterruptible(plan.totalMs, generation);
        if (!ok) break;

        // 等待期间该项可能已被移出队列或队列被清空，不能继续举报已不在队列的评论
        if (!_queue.any((e) => identical(e, item))) {
          _currentRpid = null;
          continue;
        }

        _rolloverDailyIfNeeded();
        final afterWait = DateTime.now().millisecondsSinceEpoch;
        if (_limitState.pauseUntil > afterWait) continue;
        if (_limitState.dailyCount >= config.dailyLimit) continue;

        final executor2 = _reportExecutor;
        if (executor2 == null) {
          _phase = ReportPhase.idle;
          _currentRpid = null;
          _statusMessage = '举报执行器未配置';
          notifyListeners();
          break;
        }
        _phase = ReportPhase.reporting;
        _statusMessage = '正在举报 rpid ${item.rpid}';
        notifyListeners();

        CommentReportApiResult result;
        try {
          result = await executor2(item, _reasonType, _reasonDesc);
        } catch (e) {
          result = CommentReportApiResult(message: '请求异常: $e');
        }

        final outcome = classify(result);
        final finishedAt = DateTime.now().millisecondsSinceEpoch;
        _applyOutcome(item, result, outcome, finishedAt);
        _lastResult = CommentReportLastResult(
          rpid: item.rpid,
          code: result.code,
          message: result.message,
          outcome: outcome,
          time: finishedAt,
        );
        _currentRpid = null;
        notifyListeners();

        if (!_enabled || generation != _generation) {
          _phase = ReportPhase.idle;
          _statusMessage = '已停止';
          notifyListeners();
          break;
        }
        if (outcome == ReportOutcome.ipLimited) break;
      }
    } finally {
      _processing = false;
      final shouldRestart = _pendingWake;
      _pendingWake = false;
      if (shouldRestart && _enabled && _hasProcessable()) {
        _wake();
      }
    }
  }

  void _applyOutcome(
    CommentReportItem item,
    CommentReportApiResult result,
    ReportOutcome outcome,
    int now,
  ) {
    switch (outcome) {
      case ReportOutcome.success:
        _removeExact(item);
        _progressDone++;
        _persistProgress();
        _rolloverDailyIfNeeded();
        _limitState.dailyCount++;
        _limitState.lastSuccessTime = now;
        _limitState.successTimes.add(now);
        CommentReportLimiter.pruneSuccessTimes(_limitState, now, config);
        _onRecovered();
        _phase = ReportPhase.result;
        _statusMessage =
            '举报成功 rpid ${item.rpid}（今日第 ${_limitState.dailyCount}/${config.dailyLimit} 条）';
        _persistQueue();
        _persistLimit();
        break;
      case ReportOutcome.already:
        _removeExact(item);
        _progressDone++;
        _persistProgress();
        _limitState.backoffLevel = 0;
        _phase = ReportPhase.result;
        _statusMessage = '已举报过，跳过 rpid ${item.rpid}';
        _persistQueue();
        _persistLimit();
        break;
      case ReportOutcome.rateLimited:
        _limitState.backoffLevel++;
        _limitState.consecutiveSuccess = 0;
        if (_limitState.gapLevel < config.gapLevelMax) {
          _limitState.gapLevel++;
        }
        _markFailure(item, result.message, now);
        _phase = ReportPhase.result;
        _statusMessage =
            '频率限制（code ${result.code ?? '-'}），退避 L${_limitState.backoffLevel}，间隔等级 Lv${_limitState.gapLevel}';
        _persistQueue();
        _persistLimit();
        break;
      case ReportOutcome.riskControl:
        _limitState.pauseUntil = now + config.riskPauseMs;
        _limitState.consecutiveSuccess = 0;
        _markFailure(item, result.message, now);
        _phase = ReportPhase.paused;
        _statusMessage = '触发风控(-352)，暂停 ${config.riskPauseMs ~/ 60000} 分钟';
        _persistQueue();
        _persistLimit();
        _scheduleResume(Duration(milliseconds: config.riskPauseMs + 1000));
        break;
      case ReportOutcome.ipLimited:
        _limitState.pauseUntil = now + config.ipPauseMs;
        _limitState.consecutiveSuccess = 0;
        _markFailure(item, result.message, now);
        _phase = ReportPhase.paused;
        _statusMessage = 'IP 限制(-412)，暂停 ${config.ipPauseMs ~/ 60000} 分钟，请更换出口 IP';
        _persistQueue();
        _persistLimit();
        _scheduleResume(Duration(milliseconds: config.ipPauseMs + 1000));
        break;
      case ReportOutcome.unknown:
        _limitState.backoffLevel++;
        _limitState.consecutiveSuccess = 0;
        _markFailure(item, result.message, now);
        _phase = ReportPhase.result;
        _statusMessage = '举报失败 code ${result.code ?? '-'} ${result.message}';
        _persistQueue();
        _persistLimit();
        break;
    }
  }

  void _markFailure(CommentReportItem item, String message, int now) {
    item.retryCount++;
    item.lastAttemptAt = now;
    item.lastError = message;
    if (item.retryCount >= config.maxRetries) {
      item.failed = true;
      _progressDone++;
      _persistProgress();
    }
  }

  void _removeExact(CommentReportItem item) {
    _queue.removeWhere(
      (e) => e.rpid == item.rpid && e.oid == item.oid && e.type == item.type,
    );
  }

  void _onRecovered() {
    _limitState.consecutiveSuccess++;
    if (_limitState.backoffLevel > 0) {
      _limitState.backoffLevel--;
    }
    if (_limitState.consecutiveSuccess >= 3 && _limitState.gapLevel > 1) {
      _limitState.gapLevel--;
      _limitState.consecutiveSuccess = 0;
    }
  }

  void _rolloverDailyIfNeeded() {
    final key = todayKey();
    if (_limitState.dailyKey == key) return;
    _limitState
      ..dailyKey = key
      ..dailyCount = 0;
    _persistLimit();
  }

  Future<bool> _sleepInterruptible(
    int ms,
    int generation, {
    void Function(int remainMs)? onTick,
  }) async {
    if (!_enabled || generation != _generation) return false;
    if (ms <= 0) return true;
    final completer = Completer<void>();
    _waitCompleter = completer;
    final timer = Timer(Duration(milliseconds: ms), () {
      if (!completer.isCompleted) completer.complete();
    });
    Timer? tickTimer;
    if (onTick != null) {
      tickTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (!_enabled || generation != _generation) return;
        final remain =
            _limitState.pauseUntil - DateTime.now().millisecondsSinceEpoch;
        if (remain > 0) onTick(remain);
      });
    }
    try {
      await completer.future;
    } finally {
      timer.cancel();
      tickTimer?.cancel();
      if (identical(_waitCompleter, completer)) {
        _waitCompleter = null;
      }
    }
    return _enabled && generation == _generation;
  }

  void _cancelWait() {
    final completer = _waitCompleter;
    _waitCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  void _scheduleResume(Duration delay) {
    _resumeTimer?.cancel();
    _resumeTimer = Timer(delay, () {
      _resumeTimer = null;
      if (_enabled && _hasProcessable()) {
        _wake();
      }
    });
  }

  Duration _durationUntilNextDay() {
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day + 1, 0, 0, 5);
    final diff = next.difference(now);
    return diff.isNegative ? const Duration(minutes: 1) : diff;
  }

  void _persistQueue() =>
      unawaited(CommentReportRepository.saveQueue(_queue));

  void _persistLimit() =>
      unawaited(CommentReportRepository.saveLimitState(_limitState));

  void _persistProgress() => unawaited(
    CommentReportRepository.saveProgress(_progressTotal, _progressDone),
  );
}
