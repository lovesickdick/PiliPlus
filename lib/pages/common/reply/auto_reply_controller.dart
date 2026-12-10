import 'dart:async';
import 'dart:math';

import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show Mode, ReplyInfo;
import 'package:PiliPlus/grpc/reply.dart' show ReplyGrpc;
import 'package:PiliPlus/http/loading_state.dart' show Success;
import 'package:PiliPlus/http/msg.dart' show MsgHttp;
import 'package:PiliPlus/http/video.dart' show VideoHttp;
import 'package:PiliPlus/utils/accounts.dart' show Accounts;
import 'package:PiliPlus/utils/storage_pref.dart' show Pref;
import 'package:PiliPlus/utils/text_match.dart' show TextMatch;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart'
    show SmartDialog;
import 'package:get/get.dart';

/// 刷置顶自动：四种互斥模式，每种模式一个独立编排函数。
/// 0=竞评触发  1=每天定时  2=循环间隔  3=补评（评论区前3无我就发）
///
/// 硬约束：
/// - 发送(_post)与删除(_deleteOldRpids)彻底分离，任何模式不得混用。
/// - 删除台账按模式独立，竞评/定时/循环各存一份，补评不登记也不删旧。
/// - 改模式立即停止全部运行（设置页保存时 stopAll + 每轮/续排复核）。
/// - 状态栏模式名是实例自己的响应式字段，与 Pref 完全脱钩。
class AutoReplyController extends GetxController {
  AutoReplyController({
    required this.oid,
    required this.replyType,
  }) {
    _instances.add(this);
  }

  final int oid;
  final int replyType;

  static final Set<AutoReplyController> _instances = {};

  /// 设置页保存模式时调用：所有实例立刻停止，杜绝跨模式残留
  static void stopAll() {
    for (final c in _instances.toList()) {
      if (c.isRunning) c.stop();
    }
  }

  Timer? _timer;
  Future<void>? _inflight;

  /// 代际号：每次停止/改模式递增。旧轮的完成回调据此失效，
  /// 防止它清掉新轮的 _inflight 或额外续排造成双重调度。
  int _generation = 0;

  /// 本次启动锁定的模式，null=未运行。运行期一律用它，不回读 Pref 分派
  int? _activeMode;

  /// 「竞评显示」开关的响应式镜像
  static final showStatusBar = Pref.autoTopShowBar.obs;

  final running = false.obs;
  final round = 0.obs;
  final status = ''.obs;

  /// 状态栏模式名：实例独立、响应式，改模式/停止时立即变化
  final modeLabel = '未启动'.obs;

  /// 删除台账：竞评/定时/循环各存一份，互不干扰；补评不登记
  final List<int> _competitionRpids = [];
  final List<int> _dailyRpids = [];
  final List<int> _loopRpids = [];

  List<String> get _textPool {
    final raw = Pref.autoTopTexts;
    var list = raw
        .split(RegExp(r'[\r\n]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (list.isEmpty) {
      final single = Pref.autoTopCommentText.trim();
      if (single.isNotEmpty) list = [single];
    }
    return list;
  }

  List<String> get _emojis => Pref.autoTopEmojis
      .split(RegExp(r'\s+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  int get _myMid => Accounts.main.mid;

  /// 仅用于检测用户是否改了模式，绝不作为运行期分派依据
  int get _prefMode => Pref.autoSendMode;

  bool get isRunning => running.value;

  Duration _nextDailyDelay() {
    final now = DateTime.now();
    final parts = Pref.autoSendTime.split(':');
    final hour = int.tryParse(parts.first) ?? 20;
    final minute = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
    var next = DateTime(now.year, now.month, now.day, hour, minute);
    if (!next.isAfter(now)) next = next.add(const Duration(days: 1));
    return next.difference(now);
  }

  void _log(String msg) => status.value = msg;

  void toggle() {
    if (isRunning) {
      stop();
    } else {
      start();
    }
  }

  void start() {
    if (_timer != null || _inflight != null) return;
    if (!Pref.autoTopEnabled) {
      SmartDialog.showToast('请先在设置里打开「刷置顶自动」总开关');
      return;
    }
    final mode = _prefMode;
    if (mode == 0 && Pref.autoTopRivalName.trim().isEmpty) {
      SmartDialog.showToast('请先在设置里填写竞争对手昵称包含');
      return;
    }
    if (_textPool.isEmpty) {
      SmartDialog.showToast('请先在设置里填写发评文本');
      return;
    }

    running.value = true;
    round.value = 0;
    _activeMode = mode;
    modeLabel.value = switch (mode) {
      1 => '定时',
      2 => '循环',
      3 => '补评',
      _ => '竞评',
    };

    switch (mode) {
      case 1:
        final delay = _nextDailyDelay();
        _log('每天定时 ${Pref.autoSendTime} 已启动');
        SmartDialog.showToast('每天定时已启动：${Pref.autoSendTime}');
        _schedule(delay, mode: 1);
        break;
      case 2:
        _log('循环间隔已启动');
        SmartDialog.showToast('循环发送已启动');
        _schedule(const Duration(seconds: 1), mode: 2);
        break;
      case 3:
        _log('补评已启动');
        SmartDialog.showToast('补评已启动：评论区前3无我时补发');
        _schedule(const Duration(seconds: 1), mode: 3);
        break;
      default:
        _log('竞评触发已启动');
        SmartDialog.showToast('刷置顶自动已启动');
        _schedule(const Duration(seconds: 1), mode: 0);
    }
  }

  void stop() {
    _generation++;
    _timer?.cancel();
    _timer = null;
    // 清空在途标记，使「停止后立即重启」不会被 start() 的前置检查挡住
    _inflight = null;
    running.value = false;
    _activeMode = null;
    modeLabel.value = '已停止';
    _log('已停止');
    SmartDialog.showToast('刷置顶自动已停止');
  }

  /// 用户改了模式：立即停止一切运行，不保留任何模式的调度残留
  void _stopByModeChange() {
    _generation++;
    _timer?.cancel();
    _timer = null;
    _inflight = null;
    running.value = false;
    _activeMode = null;
    modeLabel.value = '已停止';
    _log('发送模式已改变，已停止全部运行');
    SmartDialog.showToast('发送模式已改变，已停止全部运行');
  }

  void _stopByLimit(int maxRounds) {
    _generation++;
    _timer?.cancel();
    _timer = null;
    _inflight = null;
    running.value = false;
    _activeMode = null;
    modeLabel.value = '已停止';
    _log('已达到总轮数上限 $maxRounds，自动停止');
    SmartDialog.showToast('已达到总轮数上限 $maxRounds，自动停止');
  }

  void _schedule(Duration delay, {required int mode}) {
    // 捕获本轮代际：期间若发生停止/改模式，旧回调一律作废，
    // 不得清掉新轮的 _inflight，也不得续排（否则会双重调度）
    final gen = _generation;
    _timer = Timer(delay, () {
      _timer = null;
      final future = _runOnce(mode).whenComplete(() {
        if (gen != _generation) return;
        _inflight = null;
        if (isClosed || !running.value) return;
        // 每次续排都复核模式，防止运行期被改而不自知
        if (_prefMode != mode) {
          _stopByModeChange();
          return;
        }
        _schedule(_nextDelay(mode), mode: mode);
      });
      // 仅当代际未变时才登记在途标记。
      // _runOnce 开头可能同步触发 _stopByLimit/_stopByModeChange（代际已变、
      // _inflight 已清空），此时若无条件覆盖，会残留一个已完成 Future，
      // 使 start() 的前置检查永久挡住重启。
      if (gen == _generation) _inflight = future;
    });
  }

  /// 各模式自己的续排间隔，互不相干
  Duration _nextDelay(int mode) {
    switch (mode) {
      case 1:
        return _nextDailyDelay();
      case 3:
        // 补评沿用原有的检查间隔配置
        final sec = Pref.autoReportCheckSec;
        return Duration(seconds: sec < 30 ? 30 : sec);
      default:
        final sec = Pref.autoTopIntervalSec;
        return Duration(seconds: sec < 5 ? 5 : sec);
    }
  }

  /// 总调度只做分派与公共护栏，不含任何模式业务
  Future<void> _runOnce(int mode) async {
    if (_prefMode != mode) {
      _stopByModeChange();
      return;
    }
    final r = round.value + 1;
    // 竞评、循环受轮数上限；定时、补评不受
    final maxRounds = Pref.autoTopLoopCount;
    if ((mode == 0 || mode == 2) && maxRounds > 0 && r > maxRounds) {
      _stopByLimit(maxRounds);
      return;
    }
    round.value = r;
    try {
      switch (mode) {
        case 0:
          await _runCompetitionOnce(r);
          break;
        case 1:
          await _runDailyOnce(r);
          break;
        case 2:
          await _runLoopOnce(r);
          break;
        case 3:
          await _runReportOnce(r);
          break;
      }
    } catch (e) {
      _log('第$r轮异常：$e');
      SmartDialog.showToast('第$r轮异常：$e');
    }
  }

  // ==================== 模式 0：竞评触发（独立） ====================
  Future<void> _runCompetitionOnce(int r) async {
    final res = await ReplyGrpc.mainList(
      oid: oid,
      type: replyType,
      mode: Mode.MAIN_LIST_TIME,
      offset: null,
    );
    if (res case Success(:final response)) {
      final replies = response.replies;
      final probeN = Pref.autoTopProbeCount;
      final probeTop = replies.take(probeN).toList();
      final mineInProbe = probeTop.indexWhere((e) => e.mid.toInt() == _myMid);
      _log('第$r轮：前$probeN里${mineInProbe >= 0 ? "有我(第${mineInProbe + 1})" : "无我"}');

      final latestN = Pref.autoTopRivalTopN;
      final scanN = latestN > probeN ? latestN : probeN;
      final topN = replies.take(scanN).toList();

      final triggerLatest =
          Pref.autoTopByLatest && _shouldByLatest(topN, latestN);
      final int? hitOldRpid = Pref.autoTopBySubReply
          ? _hitOldRpidBySubReply(topN)
          : null;
      final triggerSub = hitOldRpid != null;
      if (!triggerLatest && !triggerSub) {
        _log('第$r轮：未触发，刷新监控');
        return;
      }

      final why = triggerLatest
          ? '对手优先'
          : (hitOldRpid != null ? '旧评论命中' : '新子回复');
      _log('第$r轮：命中[$why]，发布评论');

      // req1 命中：先单独删掉那条被折叠/被回的旧评论，再发新评论。
      // 删除(_deleteOneRpid)与发送(_post)各自独立调用，删旧失败也继续发。
      if (hitOldRpid != null) {
        final deleted = await _deleteOneRpid(hitOldRpid);
        // 只有删除成功才移出台账：失败则保留，后续轮次仍可重试删除
        if (deleted) _competitionRpids.remove(hitOldRpid);
      }

      final rpid = await _post(_makeText());
      if (rpid != null) {
        _competitionRpids.insert(0, rpid);
        if (Pref.autoTopDeleteOld) {
          await _deleteOldRpids(_competitionRpids);
        }
      }
    } else {
      _log('第$r轮：读取评论失败');
    }
  }

  // ==================== 模式 1：每天定时（独立） ====================
  Future<void> _runDailyOnce(int r) async {
    _log('第$r轮：每天定时 按计划发送');
    final rpid = await _post(_makeText());
    if (rpid != null) {
      _dailyRpids.insert(0, rpid);
      if (Pref.autoTopDeleteOld) await _deleteOldRpids(_dailyRpids);
    }
  }

  // ==================== 模式 2：循环间隔（独立） ====================
  Future<void> _runLoopOnce(int r) async {
    _log('第$r轮：循环间隔 按计划发送');
    final rpid = await _post(_makeText());
    if (rpid != null) {
      _loopRpids.insert(0, rpid);
      if (Pref.autoTopDeleteOld) await _deleteOldRpids(_loopRpids);
    }
  }

  // ==================== 模式 3：补评（独立，只发不删） ====================
  Future<void> _runReportOnce(int r) async {
    final res = await ReplyGrpc.mainList(
      oid: oid,
      type: replyType,
      mode: Mode.MAIN_LIST_TIME,
      offset: null,
    );
    if (res case Success(:final response)) {
      final top3 = response.replies.take(3).toList();
      final hasMine = top3.any((e) => e.mid.toInt() == _myMid);
      if (hasMine) {
        _log('第$r轮：补评 前3有我，不补发');
        return;
      }
      _log('第$r轮：补评 前3无我，补发');
      // 补评只发评论，不登记台账、不删旧
      await _post(_makeText());
    } else {
      _log('第$r轮：补评 读取评论区失败');
    }
  }

  // ==================== 纯发送：只返回 rpid，绝不登记删除台账 ====================
  Future<int?> _post(String text) async {
    if (text.isEmpty) {
      _log('未配置评论文本，跳过发布');
      return null;
    }

    List<Map<String, dynamic>>? pictures;
    if (Pref.autoTopAttachImage) {
      final imgPath = Pref.autoTopImagePath;
      if (imgPath.isNotEmpty) {
        final up = await MsgHttp.uploadBfs(
          path: imgPath,
          category: 'daily',
          biz: 'new_dyn',
        );
        if (up case Success(:final response)) {
          final data = response;
          pictures = [
            {
              'img_width': data.imageWidth,
              'img_height': data.imageHeight,
              'img_size': data.imgSize,
              'img_src': data.imageUrl,
            }
          ];
        } else {
          _log('图片上传失败，改为纯文本发布');
        }
      }
    }

    final res = await VideoHttp.replyAdd(
      type: replyType,
      oid: oid,
      message: text,
      pictures: pictures,
    );
    if (res case Success(:final response)) {
      _log('发布成功');
      // 只返回发送产物；是否登记删除台账由各模式自己决定
      return response?.id.toInt();
    } else {
      _log('发送失败：$res');
      SmartDialog.showToast('评论发送失败：$res');
      return null;
    }
  }

  // ==================== 纯删除：只删除，绝不发送 ====================
  Future<void> _deleteOldRpids(List<int> rpids) async {
    if (rpids.length < 2) return;
    final old = rpids.sublist(1);
    var deleted = 0;
    for (final rpid in old) {
      try {
        final res = await VideoHttp.replyDel(
          type: replyType,
          oid: oid,
          rpid: rpid,
        );
        if (res.isSuccess) {
          deleted++;
          rpids.remove(rpid);
        }
      } catch (e) {
        // 删除失败不能吞掉发送成功状态，两者已彻底分离
        _log('删除旧评论异常：$e');
        break;
      }
      if (!isClosed) {
        final ms = Pref.autoTopDeleteIntervalMs;
        await Future<void>.delayed(
          Duration(milliseconds: ms < 300 ? 300 : ms),
        );
      }
    }
    _log('已删除 $deleted 条旧评论');
  }

  /// 只删除指定的一条旧评论（竞评 req1 命中：被折叠 / 楼下超长回复）。
  /// 与 _post 完全分离：本函数绝不发送，_post 也绝不删除。
  /// 返回是否删除成功：成功才由调用方移出台账，失败保留以便后续重试。
  Future<bool> _deleteOneRpid(int rpid) async {
    try {
      final res = await VideoHttp.replyDel(
        type: replyType,
        oid: oid,
        rpid: rpid,
      );
      if (res.isSuccess) {
        _log('已删除命中的旧评论 $rpid');
        return true;
      }
      _log('删除命中的旧评论失败：$res');
    } catch (e) {
      // 删除失败不能阻断后续发新评论，失败原因只记日志
      _log('删除命中的旧评论异常：$e');
    }
    return false;
  }

  // ==================== 仅模式 0 使用的触发判断 ====================
  bool _shouldByLatest(List<ReplyInfo> topN, int n) {
    final rival = Pref.autoTopRivalName.trim();
    if (rival.isEmpty) return false;
    int rivalIdx = -1;
    int myIdx = -1;
    final limit = n < topN.length ? n : topN.length;
    for (var i = 0; i < limit; i++) {
      final name = topN[i].member.name;
      if (TextMatch.contains(name, rival) && rivalIdx == -1) rivalIdx = i;
      if (topN[i].mid.toInt() == _myMid && myIdx == -1) myIdx = i;
    }
    if (rivalIdx == -1) return false;
    if (myIdx == -1) return true;
    return rivalIdx < myIdx;
  }

  /// req1：我的旧评论被折叠(isFoldedReply) 或 楼下有别人的子回复（或关系）。
  /// 返回命中的那条旧评论 rpid，供调用方单独删除；无命中返回 null。
  int? _hitOldRpidBySubReply(List<ReplyInfo> topN) {
    final minLen = Pref.autoTopSubMinLen;
    for (final item in topN) {
      if (item.mid.toInt() != _myMid) continue;
      if (item.replyControl.isFoldedReply) return item.id.toInt();
      for (final sub in item.replies) {
        if (sub.mid.toInt() == _myMid) continue;
        final text = _stripAtPrefix(sub.content.message);
        if (text.length > minLen) return item.id.toInt();
      }
    }
    return null;
  }

  String _stripAtPrefix(String text) {
    var t = text.trimLeft();
    final replyPrefix = RegExp(r'^回复\s*');
    if (replyPrefix.hasMatch(t)) t = t.replaceFirst(replyPrefix, '');
    final atPrefix = RegExp(r'^@\S+\s*');
    if (atPrefix.hasMatch(t)) t = t.replaceFirst(atPrefix, '');
    final colon = RegExp(r'^[:：]\s*');
    if (colon.hasMatch(t)) t = t.replaceFirst(colon, '');
    return t.trim();
  }

  // ==================== 各模式共用的文本组件 ====================
  String _makeText() {
    final pool = _textPool;
    if (pool.isEmpty) return '';
    final rnd = Random();
    var text = pool[rnd.nextInt(pool.length)];
    if (Pref.autoTopAddEmoji) {
      final emojis = _emojis;
      if (emojis.isNotEmpty) {
        var min = Pref.autoTopEmojiMin < 0 ? 0 : Pref.autoTopEmojiMin;
        var max = Pref.autoTopEmojiMax;
        if (min > 20) min = 20;
        if (max < min) max = min;
        if (max > 20) max = 20;
        final n = min + rnd.nextInt(max - min + 1);
        final sb = StringBuffer(text);
        for (var i = 0; i < n; i++) {
          sb.write(emojis[rnd.nextInt(emojis.length)]);
        }
        text = sb.toString();
      }
    }
    return text;
  }

  @override
  void onClose() {
    _generation++;
    _timer?.cancel();
    _timer = null;
    _inflight = null;
    _instances.remove(this);
    running.value = false;
    super.onClose();
  }
}
