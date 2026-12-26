import 'package:PiliPlus/models/dynamics/result.dart' show OpusPicModel;
import 'package:get/get.dart';

/// 评论区图片「一键添加到回复」的持久附件状态。
///
/// 单一槽位：点击其他图片的「一键添加到回复」时直接替换当前地址，
/// 直到再次替换前一直有效；评论框内通过「有图」复选框决定发送时
/// 是否携带该图片（协议直传图片地址，不重新上传）。
class ReplyPicAttachment {
  ReplyPicAttachment._();

  static final Rxn<OpusPicModel> current = Rxn<OpusPicModel>();

  static OpusPicModel? get value => current.value;

  static void set(OpusPicModel pic) => current.value = pic;

  static void clear() => current.value = null;
}
