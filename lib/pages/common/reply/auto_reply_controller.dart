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
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart'
    show SmartDialog;
import 'package:get/get.dart';

/// 刷置顶自动：在 App 内复用评论区现成能力，定时循环
/// 刷新最新 → 读前 N 昵称判断（req2 对手优先 / req1 新子回复）→
/// 命中则发评（可选附加图片）→ 可选删除自己的旧评论 → 等待下一轮。
///
/// 生命周期：在评论区页面 Get.put，离开页面 onClose 取消定时器。
class AutoReplyController extends GetxController {
  AutoReplyController({required this.oid, required this.replyType});

  final int oid;
  final int replyType;

  Timer? _timer;
  Future<void>? _inflight;

  /// 「竞评显示」开关的响应式镜像：设置页切换时更新，评论区 Obx 监听即时显隐
  static final showStatusBar = Pref.autoTopShowBar.obs;

  /// 是否正在运行
  final running = false.obs;
  /// 已跑轮次
  final round = 0.obs;
  /// 最近一次状态描述
  final status = ''.obs;

  /// 本控制器实例内发出的评论 rpid（用于精选删旧），新的在前
  final List<int> _myRpids = [];

  /// 文本池解析结果（启动/每轮现取，支持设置改动即时生效）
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

  /// 表情候选解析（空格分隔）
  List<String> get _emojis => Pref.autoTopEmojis
      .split(RegExp(r'\s+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  int get _myMid => Accounts.main.mid;

  bool get isRunning => running.value;

  void _log(String msg) {
    status.value = msg;
  }

  /// 对外：启动/停止切换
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
    final rival = Pref.autoTopRivalName.trim();
    if (rival.isEmpty) {
      SmartDialog.showToast('请先在设置里填写竞争对手昵称包含');
      return;
    }
    if (_textPool.isEmpty) {
      SmartDialog.showToast('请先在设置里填写发评文本');
      return;
    }
    running.value = true;
    round.value = 0;
    _log('已启动');
    SmartDialog.showToast('刷置顶自动已启动');
    _schedule(const Duration(seconds: 1));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    running.value = false;
    _log('已停止');
    SmartDialog.showToast('刷置顶自动已停止');
  }

  void _schedule(Duration delay) {
    _timer = Timer(delay, () {
      _timer = null;
      _inflight = _runOnce().whenComplete(() {
        _inflight = null;
        if (!isClosed && isRunning) {
          final sec = Pref.autoTopIntervalSec;
          _schedule(Duration(seconds: sec < 5 ? 5 : sec));
        }
      });
    });
  }

  /// 单轮流水线
  Future<void> _runOnce() async {
    final r = round.value + 1;
    final maxRounds = Pref.autoTopLoopCount;
    if (maxRounds > 0 && r > maxRounds) {
      _timer?.cancel();
      _timer = null;
      running.value = false;
      _log('已达到总轮数上限 $maxRounds，自动停止');
      SmartDialog.showToast('已达到总轮数上限 $maxRounds，自动停止');
      return;
    }
    round.value = r;
    try {
      // ① 读最新排序第一页（mode=MAIN_LIST_TIME 即时间倒序，等价于点"最新"）
      final res = await ReplyGrpc.mainList(
        oid: oid,
        type: replyType,
        mode: Mode.MAIN_LIST_TIME,
        offset: null,
      );
      if (res case Success(:final response)) {
        final replies = response.replies;
        // ③ 探针：读前 N 昵称，检查自己是否在前 N（只读，不发送）
        final probeN = Pref.autoTopProbeCount;
        final probeTop = replies.take(probeN).toList();
        final mineInProbe = probeTop.indexWhere((e) => e.mid.toInt() == _myMid);
        _log('第$r轮：前$probeN里${mineInProbe >= 0 ? "有我(第${mineInProbe + 1})" : "无我"}');

        // ②③ 触发扫描范围：取 req2/req1 所需上限
        final latestN = Pref.autoTopRivalTopN;
        final scanN = latestN > probeN ? latestN : probeN;
        final topN = replies.take(scanN).toList();

        // req2 对手优先：前 N 昵称里，对手在我之前，或只有对手没我
        final triggerLatest =
            Pref.autoTopByLatest && _shouldByLatest(topN, latestN);

        // req1 新子回复：我的评论楼下有别人的子回复（去 @前缀后 > 阈值）
        final triggerSub = Pref.autoTopBySubReply && _shouldBySubReply(topN);

        if (!triggerLatest && !triggerSub) {
          // 都不满足 → 不发，刷新监控（下一轮重新拉最新即可）
          _log('第$r轮：未触发，刷新监控');
          return;
        }

        final why = triggerLatest ? '对手优先' : '新子回复';
        _log('第$r轮：命中[$why]，发布评论');
        await _postAndClean();
      } else {
        _log('第$r轮：读取评论失败');
      }
    } catch (e) {
      _log('第$r轮异常：$e');
    }
  }

  /// req2：前 N 昵称里，对手（昵称包含配置串）在我之前，或只有对手没我
  bool _shouldByLatest(List<ReplyInfo> topN, int n) {
    final rival = Pref.autoTopRivalName.trim();
    if (rival.isEmpty) return false;
    int rivalIdx = -1;
    int myIdx = -1;
    final limit = n < topN.length ? n : topN.length;
    for (var i = 0; i < limit; i++) {
      final name = topN[i].member.name;
      if (name.contains(rival) && rivalIdx == -1) rivalIdx = i;
      if (topN[i].mid.toInt() == _myMid && myIdx == -1) myIdx = i;
    }
    if (rivalIdx == -1) return false;
    if (myIdx == -1) return true;
    return rivalIdx < myIdx;
  }

  /// req1：我的评论楼下有别人的子回复（去 @前缀后文本 > 阈值）
  bool _shouldBySubReply(List<ReplyInfo> topN) {
    final minLen = Pref.autoTopSubMinLen;
    for (final item in topN) {
      if (item.mid.toInt() != _myMid) continue;
      for (final sub in item.replies) {
        if (sub.mid.toInt() == _myMid) continue;
        final text = _stripAtPrefix(sub.content.message);
        if (text.length > minLen) return true;
      }
    }
    return false;
  }

  /// 去掉回复文本里的 @昵称 前缀：形如 "回复 @xxx :" 或 "@xxx "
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

  /// 生成评论文本：从文本池随机一条 + 可配随机表情后缀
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

  /// 发评 + 可选删除旧评论
  Future<void> _postAndClean() async {
    final text = _makeText();
    if (text.isEmpty) {
      _log('未配置评论文本，跳过发布');
      SmartDialog.showToast('请先设置发评文本');
      return;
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
      final newRpid = response?.id.toInt();
      if (newRpid != null) _myRpids.insert(0, newRpid);
      _log('发布成功');
      if (Pref.autoTopDeleteOld) {
        await _deleteOld();
      }
    } else {
      _log('发布失败：$res');
    }
  }

  /// 删除自己发的旧评论，仅保留最新一条（_myRpids 第一个）
  Future<void> _deleteOld() async {
    if (_myRpids.length < 2) return;
    final old = _myRpids.sublist(1);
    var deleted = 0;
    for (final rpid in old) {
      final res = await VideoHttp.replyDel(
        type: replyType,
        oid: oid,
        rpid: rpid,
      );
      if (res.isSuccess) {
        deleted++;
        _myRpids.remove(rpid);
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

  @override
  void onClose() {
    _timer?.cancel();
    _timer = null;
    running.value = false;
    super.onClose();
  }
}
