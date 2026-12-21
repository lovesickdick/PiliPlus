// 评论批量举报·数据映射工具
// 把工程评论数据 ReplyInfo 转为举报队列项（rpid/oid/type/mid/内容快照），
// oid/type 直接取评论数据真实值，禁止用当前页 OID 套用全部 rpid。

import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo;
import 'package:PiliPlus/models/comment_report/comment_report_models.dart';

CommentReportItem commentReportItemFromReply(ReplyInfo item) {
  final type = item.type.toInt();
  final oid = item.oid.toInt();
  return CommentReportItem(
    rpid: item.id.toInt(),
    oid: oid,
    type: type,
    mid: item.mid.toInt(),
    content: item.content.message,
    sourceUrl: type == 1 ? 'https://www.bilibili.com/video/av$oid' : '',
  );
}
