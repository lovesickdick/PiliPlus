import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:PiliPlus/grpc/bilibili/pagination.pb.dart';
import 'package:PiliPlus/grpc/grpc_req.dart';
import 'package:PiliPlus/grpc/url.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/reply.dart';
import 'package:PiliPlus/models_new/reply/reply.dart' show ReplyItemModel;
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/ban_word.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:fixnum/fixnum.dart';

abstract final class ReplyGrpc {
  static bool antiGoodsReply = Pref.antiGoodsReply;
  static var blockAtOnlyReply = Pref.blockAtOnlyReply;
  static var blockReplyAtCount = Pref.blockReplyAtCount;
  static RegExp replyRegExp = BanWord.build(Pref.banWordForReply);
  static bool enableFilter = replyRegExp.pattern.isNotEmpty;

  // static Future replyInfo({required int rpid}) {
  //   return _request(
  //     GrpcUrl.replyInfo,
  //     ReplyInfoReq(rpid: Int64(rpid)),
  //     ReplyInfoReply.fromBuffer,
  //     onSuccess: (response) => response.reply,
  //   );
  // }

  static bool _hasGoods(Url url) =>
      url.hasExtra() &&
      (url.extra.goodsCmControl == Int64.ONE ||
          url.extra.hasGoodsItemId() ||
          url.extra.hasGoodsPrefetchedCache());

  // ref BiliRoamingX
  @pragma('vm:prefer-inline')
  static bool _needRemoveGoodGrpc(ReplyInfo reply) {
    return (reply.content.urls.isNotEmpty &&
            reply.content.urls.values.any(_hasGoods)) ||
        reply.content.message.contains(Constants.goodsUrlPrefix);
  }

  static bool _blockAtOnlyReply(ReplyInfo reply) {
    if (!blockAtOnlyReply) return false;

    final content = reply.content;
    final atNameToMid = content.atNameToMid;
    if (atNameToMid.isEmpty) return false;
    if (content.emotes.isNotEmpty || content.pictures.isNotEmpty) return false;

    final message = content.message;
    final length = message.length;

    int i = 0;

    if (reply.root != reply.parent) {
      i = message.indexOf(':') + 1;
      if (i <= 0) return false;
    }

    var hasAt = false;
    while (i < length) {
      var c = message.codeUnitAt(i);

      if (c case 0x20 /* ` ` */ || 0x0A /* `\n` */ ) {
        i++;
        continue;
      }

      if (c != 0x40 /* `@` */ ) return false;

      i++;
      final nameStart = i;

      while (i < length) {
        c = message.codeUnitAt(i);
        if (c case 0x20 || 0x40 || 0x0A) {
          break;
        }
        i++;
      }

      if (i == nameStart) return false;
      final name = message.substring(nameStart, i);
      if (!atNameToMid.containsKey(name)) return false;

      hasAt = true;
    }

    return hasAt;
  }

  static bool _blockReplyAtCount(ReplyInfo reply) {
    return blockReplyAtCount != null &&
        reply.content.atNameToMid.length >= blockReplyAtCount!;
  }

  static bool needRemoveGrpc(ReplyInfo reply) {
    return GlobalData().blackMids.contains(reply.mid.toInt()) ||
        _blockReplyAtCount(reply) ||
        _blockAtOnlyReply(reply) ||
        (antiGoodsReply && _needRemoveGoodGrpc(reply)) ||
        (enableFilter && BanWord.matches(replyRegExp, reply.content.message));
  }

  // gRPC 主链路不返回 reply_control.location，这里用 web 接口按 rpid 回填。
  // web 补充失败时静默降级，不影响评论列表本身。
  static void _collectLocations(
    List<ReplyItemModel>? replies,
    Map<int, String> locations,
  ) {
    if (replies == null) return;
    for (final item in replies) {
      final location = item.replyControl?.location;
      final rpid = item.rpid;
      if (rpid != null && location != null && location.isNotEmpty) {
        locations[rpid] = location;
      }
      _collectLocations(item.replies, locations);
    }
  }

  static void _applyLocations(
    List<ReplyInfo> replies,
    Map<int, String> locations,
  ) {
    if (locations.isEmpty) return;
    for (final reply in replies) {
      final location = locations[reply.id.toInt()];
      if (location != null) {
        if (reply.hasReplyControl()) {
          reply.replyControl.location = location;
        } else {
          reply.replyControl = ReplyControl(location: location);
        }
      }
      if (reply.replies.isNotEmpty) {
        _applyLocations(reply.replies, locations);
      }
    }
  }

  static Future<Map<int, String>> _fetchMainLocations({
    required int oid,
    required int type,
    required int sort,
    required int page,
    String? offset,
  }) async {
    try {
      final res = await ReplyHttp.replyList(
        isLogin: Accounts.main.isLogin,
        oid: oid,
        nextOffset: offset ?? '',
        type: type,
        page: page,
        sort: sort,
      );
      if (res case Success(:final response)) {
        final locations = <int, String>{};
        _collectLocations(response.replies, locations);
        _collectLocations(response.topReplies, locations);
        return locations;
      }
    } catch (_) {}
    return const {};
  }

  static Future<Map<int, String>> _fetchDetailLocations({
    required int oid,
    required int type,
    required int root,
    required int page,
  }) async {
    try {
      final res = await ReplyHttp.replyReplyList(
        isLogin: Accounts.main.isLogin,
        oid: oid,
        root: root,
        pageNum: page,
        type: type,
      );
      if (res case Success(:final response)) {
        final locations = <int, String>{};
        _collectLocations(response.replies, locations);
        return locations;
      }
    } catch (_) {}
    return const {};
  }

  static Future<LoadingState<MainListReply>> mainList({
    required int type,
    required int oid,
    Int64? rpid,
    required Mode mode,
    required String? offset,
    int page = 1,
    // Int64? cursorNext,
  }) async {
    final res = await GrpcReq.request(
      GrpcUrl.mainList,
      MainListReq(
        oid: Int64(oid),
        type: Int64(type),
        rpid: rpid,
        // cursor: CursorReq(
        //   mode: mode,
        //   next: cursorNext,
        // ),
        mode: mode,
        pagination: offset == null ? null : FeedPagination(offset: offset),
      ),
      MainListReply.fromBuffer,
    );
    if (res case Success(:final response)) {
      // keyword filter
      if (response.hasUpTop()) {
        final topReply = response.upTop;
        if (needRemoveGrpc(topReply)) {
          response.clearUpTop();
        } else {
          topReply.replies.removeWhere(needRemoveGrpc);
        }
      }

      if (response.replies.isNotEmpty) {
        response.replies.removeWhere((item) {
          final hasMatch = needRemoveGrpc(item);
          if (!hasMatch && item.replies.isNotEmpty) {
            item.replies.removeWhere(needRemoveGrpc);
          }
          return hasMatch;
        });
      }

      // web 补充 IP 属地，主线程 gRPC 列表本身保持不变
      final locations = await _fetchMainLocations(
        oid: oid,
        type: type,
        sort: mode == Mode.MAIN_LIST_TIME ? 0 : 1,
        page: page,
        offset: offset,
      );
      _applyLocations(response.replies, locations);
      if (response.hasUpTop()) {
        _applyLocations(response.upTop.replies, locations);
      }

      if (response.replies.isEmpty && !response.hasUpTop()) {
        final offset = response.paginationReply.nextOffset;
        if (offset.isNotEmpty && !response.cursor.isEnd) {
          return mainList(
            type: type,
            oid: oid,
            rpid: rpid,
            mode: mode,
            offset: offset,
          );
        }
      }
    }
    return res;
  }

  static Future<LoadingState<DetailListReply>> detailList({
    required int type,
    required int oid,
    required int root,
    required int rpid,
    required Mode mode,
    required String? offset,
    Map<Int64, ReplyInfo>? removed,
    int page = 1,
  }) async {
    final res = await GrpcReq.request(
      GrpcUrl.detailList,
      DetailListReq(
        oid: Int64(oid),
        type: Int64(type),
        root: Int64(root),
        rpid: Int64(rpid),
        scene: DetailListScene.REPLY,
        mode: mode,
        pagination: offset == null ? null : FeedPagination(offset: offset),
      ),
      DetailListReply.fromBuffer,
    );
    res..dataOrNull?.root.replies.removeWhere(
      removed == null
          ? needRemoveGrpc
          : (i) {
              final flag = needRemoveGrpc(i);
              if (flag) removed[i.id] = i;
              return flag;
            },
    );

    if (res case Success(:final response)) {
      final locations = await _fetchDetailLocations(
        oid: oid,
        type: type,
        root: response.root.id.toInt(),
        page: page,
      );
      _applyLocations(response.root.replies, locations);
    }
    return res;
  }

  static Future<LoadingState<FoldListResp>> foldList({
    required int type,
    required int oid,
    required FeedPagination pagination,
  }) async {
    final res = await GrpcReq.request(
      GrpcUrl.foldList,
      FoldListReq(
        oid: Int64(oid),
        type: Int64(type),
        pagination: pagination,
      ),
      FoldListResp.fromBuffer,
    );
    return res..dataOrNull?.replies.removeWhere(needRemoveGrpc);
  }

  static Future<LoadingState<DialogListReply>> dialogList({
    required int type,
    required int oid,
    required int root,
    required int dialog,
    required String? offset,
  }) async {
    final res = await GrpcReq.request(
      GrpcUrl.dialogList,
      DialogListReq(
        oid: Int64(oid),
        type: Int64(type),
        root: Int64(root),
        dialog: Int64(dialog),
        pagination: offset == null ? null : FeedPagination(offset: offset),
      ),
      DialogListReply.fromBuffer,
    );
    return res..dataOrNull?.replies.removeWhere(needRemoveGrpc);
  }

  static Future<LoadingState<SearchItemReply>> searchItem({
    required int page,
    required SearchItemType itemType,
    required int oid,
    required int type,
    String? keyword,
  }) {
    return GrpcReq.request(
      GrpcUrl.searchItem,
      SearchItemReq(
        cursor: SearchItemCursorReq(
          next: Int64(page),
          itemType: itemType,
        ),
        oid: Int64(oid),
        type: Int64(type),
        keyword: keyword,
      ),
      SearchItemReply.fromBuffer,
    );
  }

  static Future<LoadingState<TranslateReplyResp>> translateReply({
    required Int64 type,
    required Int64 oid,
    required Int64 rpid,
  }) {
    return GrpcReq.request(
      GrpcUrl.translateReply,
      TranslateReplyReq(
        type: type,
        oid: oid,
        rpids: [rpid],
      ),
      TranslateReplyResp.fromBuffer,
    );
  }
}
