// 评论批量举报·HTTP 响应解析工具
// 把举报/删除接口响应（Map 或 JSON 字符串）解析为带 code/message 的结果。

import 'dart:convert';

import 'package:PiliPlus/models/comment_report/comment_report_models.dart';

CommentReportApiResult parseCommentReportApiResult(dynamic data) {
  dynamic map = data;
  if (map is String && map.isNotEmpty) {
    try {
      map = jsonDecode(map);
    } catch (_) {
      // 非 JSON 文本，原样作为 message 返回
    }
  }
  if (map is Map) {
    final rawCode = map['code'];
    int? code;
    if (rawCode is int) {
      code = rawCode;
    } else if (rawCode is num) {
      code = rawCode.toInt();
    } else if (rawCode is String) {
      code = int.tryParse(rawCode);
    }
    final message = map['message']?.toString() ?? '';
    return CommentReportApiResult(code: code, message: message);
  }
  return CommentReportApiResult(message: data?.toString() ?? '');
}
