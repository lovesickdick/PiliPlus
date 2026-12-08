import 'dart:convert';

import 'package:PiliPlus/grpc/bilibili/app/im/v1.pb.dart'
    show
        MsgSummary,
        Offset,
        PaginationParams,
        PrivateId,
        Session,
        SessionId,
        SessionInfo,
        SessionMainReply,
        Unread;
import 'package:PiliPlus/grpc/bilibili/app/im/v1.pbenum.dart' show UnreadStyle;
import 'package:PiliPlus/grpc/bilibili/dagw/component/avatar/common.pb.dart'
    show RemoteRes, ResourceSource;
import 'package:PiliPlus/grpc/bilibili/dagw/component/avatar/v1.pb.dart'
    show AvatarItem, BasicLayerResource, Layer, LayerGroup, ResImage;
import 'package:PiliPlus/grpc/bilibili/im/interfaces/v1.pb.dart'
    show EmotionInfo, RspSessionMsg;
import 'package:PiliPlus/grpc/bilibili/im/type.pb.dart' show Msg;
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/msg.dart';
import 'package:PiliPlus/models_new/msg/im_user_infos/datum.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/wbi_sign.dart';
import 'package:dio/dio.dart';
import 'package:fixnum/fixnum.dart';
import 'package:uuid/v4.dart';

/// Cookie 登录（无 accessKey）下的 web 私信接口。
///
/// web 返回 JSON，这里转换成项目现有的 protobuf 模型，
/// 因此 whisper / whisper_detail 的 UI 层无需改动。
abstract final class WebImHttp {
  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  static Layer _avatarLayer(String url) {
    return Layer(
      resource: BasicLayerResource(
        resImage: ResImage(
          imageSrc: url.isEmpty
              ? ResourceSource()
              : ResourceSource(remote: RemoteRes(url: url)),
        ),
      ),
    );
  }

  static String _summary(Map lastMsg) {
    final content = lastMsg['content'];
    if (content is! String || content.isEmpty) return '';
    try {
      final decoded = jsonDecode(content);
      if (decoded is Map) {
        final text = decoded['content'] ?? decoded['text'];
        if (text != null) return text.toString();
      }
    } catch (_) {}
    return content;
  }

  static Session? _toSession(Map e, Map<int, ImUserInfosData> infos) {
    final talkerId = _asInt(e['talker_id']);
    final info = infos[talkerId];
    final name = info?.name ?? e['group_name']?.toString() ?? '';
    final face = info?.face ?? '';
    final timestamp = _asInt(e['session_ts']);
    final unread = _asInt(e['unread_count']);
    final vip = info?.vip;

    final avatar = AvatarItem(
      mid: talkerId > 0 ? Int64(talkerId) : null,
      fallbackLayers: LayerGroup(
        layers: [
          _avatarLayer(face),
          _avatarLayer(info?.pendant?.image ?? ''),
          _avatarLayer(''),
        ],
      ),
    );

    final lastMsg = e['last_msg'];

    return Session(
      id: talkerId > 0
          ? SessionId(privateId: PrivateId(talkerUid: Int64(talkerId)))
          : null,
      sessionInfo: SessionInfo(
        sessionName: name,
        avatar: avatar,
        vipInfo: vip == null
            ? null
            : jsonEncode({'status': vip.status, 'type': vip.type ?? 0}),
        isLive: _asInt(e['live_status']) == 1,
      ),
      unread: unread > 0
          ? Unread(
              style: UnreadStyle.UNREAD_STYLE_NUMBER,
              number: Int64(unread),
              numberShow: unread.toString(),
            )
          : null,
      msgSummary: MsgSummary(
        rawMsg: lastMsg is Map ? _summary(lastMsg) : '',
      ),
      timestamp: timestamp > 0 ? Int64(timestamp) : null,
      isPinned: _asInt(e['top_ts']) > 0,
      isMuted: _asInt(e['is_dnd']) == 1,
    );
  }

  /// 会话列表（web get_sessions）
  static Future<LoadingState<SessionMainReply>> sessionMain({
    int? endTs,
    int size = 20,
  }) async {
    final res = await Request().get(
      Api.sessionList,
      queryParameters: {
        'session_type': 1,
        'sort_rule': 1,
        'size': size,
        'mobi_app': 'web',
        'build': 0,
        'end_ts': ?endTs,
      },
    );
    if (res.data['code'] != 0) {
      return Error(res.data['message'] ?? res.data['msg']);
    }
    final data = res.data['data'] as Map? ?? const {};
    final list = (data['session_list'] as List?) ?? const [];

    final uids = <int>[];
    for (final e in list) {
      if (e is! Map) continue;
      final id = _asInt(e['talker_id']);
      if (id > 0) uids.add(id);
    }
    final infos = <int, ImUserInfosData>{};
    if (uids.isNotEmpty) {
      final infoRes = await MsgHttp.imUserInfos(uids: uids.join(','));
      if (infoRes case Success(:final response)) {
        for (final e in response ?? const <ImUserInfosData>[]) {
          if (e.mid != null) infos[e.mid!] = e;
        }
      }
    }

    final sessions = <Session>[];
    var nextEndTs = 0;
    for (final e in list) {
      if (e is! Map) continue;
      final session = _toSession(e, infos);
      if (session != null) sessions.add(session);
      final ts = _asInt(e['session_ts']);
      if (ts > 0 && (nextEndTs == 0 || ts < nextEndTs)) nextEndTs = ts;
    }
    final hasMore = data['has_more'] == 1 && nextEndTs > 0 && nextEndTs != endTs;

    return Success(
      SessionMainReply(
        paginationParams: PaginationParams(
          hasMore: hasMore,
          offsets: hasMore
              ? {0: Offset(normalOffset: Int64(nextEndTs))}.entries
              : null,
        ),
        sessions: sessions,
      ),
    );
  }

  /// 聊天记录（web fetch_session_msgs）
  static Future<LoadingState<RspSessionMsg>> syncFetchSessionMsgs({
    required int talkerId,
  }) async {
    final res = await Request().get(
      Api.sessionMsg,
      queryParameters: {
        'talker_id': talkerId,
        'session_type': 1,
        'size': 50,
        'sender_device_id': 1,
        'build': 0,
        'mobi_app': 'web',
      },
    );
    if (res.data['code'] != 0) {
      return Error(res.data['message'] ?? res.data['msg']);
    }
    final data = res.data['data'] as Map? ?? const {};
    final messages = <Msg>[];
    for (final e in (data['messages'] as List?) ?? const []) {
      if (e is! Map) continue;
      messages.add(
        Msg(
          senderUid: Int64(_asInt(e['sender_uid'])),
          receiverType: _asInt(e['receiver_type']),
          receiverId: Int64(_asInt(e['receiver_id'])),
          msgType: _asInt(e['msg_type']),
          content: e['content']?.toString() ?? '',
          msgSeqno: Int64(_asInt(e['msg_seqno'])),
          timestamp: Int64(_asInt(e['timestamp'])),
          msgKey: Int64(_asInt(e['msg_key'])),
          msgStatus: _asInt(e['msg_status']),
          msgSource: _asInt(e['msg_source']),
          notifyCode: e['notify_code']?.toString(),
          newFaceVersion: _asInt(e['new_face_version']),
        ),
      );
    }
    final eInfos = <EmotionInfo>[];
    for (final e in (data['e_infos'] as List?) ?? const []) {
      if (e is! Map) continue;
      eInfos.add(
        EmotionInfo(
          text: e['text']?.toString(),
          url: e['url']?.toString(),
          size: _asInt(e['size']),
        ),
      );
    }
    return Success(
      RspSessionMsg(
        messages: messages,
        hasMore: 0,
        minSeqno: Int64(_asInt(data['min_seqno'])),
        maxSeqno: Int64(_asInt(data['max_seqno'])),
        eInfos: eInfos,
      ),
    );
  }

  /// 发送私信（web send_msg）
  static Future<LoadingState<void>> sendMsg({
    required int senderUid,
    required int receiverId,
    required int msgType,
    required String content,
  }) async {
    final csrf = Accounts.main.csrf;
    final devId = const UuidV4().generate();
    // WbiSign.makSign 接收 Map<String, Object>，值均非 null
    final data = <String, Object>{
      'msg[sender_uid]': senderUid,
      'msg[receiver_id]': receiverId,
      'msg[receiver_type]': 1,
      'msg[msg_type]': msgType,
      'msg[msg_status]': 0,
      'msg[dev_id]': devId,
      'msg[timestamp]': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'msg[new_face_version]': 1,
      'msg[content]': content,
      'from_firework': 0,
      'build': 0,
      'mobi_app': 'web',
      'csrf_token': csrf,
      'csrf': csrf,
    };
    // WbiSign.makSign 会原地写入 wts / w_rid，返回同一 map
    final params = await WbiSign.makSign(data);
    final res = await Request().post(
      Api.sendMsg,
      queryParameters: {
        'w_sender_uid': senderUid,
        'w_receiver_id': receiverId,
        'w_dev_id': devId,
        'w_rid': params['w_rid'],
        'wts': params['wts'],
      },
      data: data,
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    if (res.data['code'] == 0) return const Success(null);
    return Error(res.data['message'] ?? res.data['msg']);
  }
}
