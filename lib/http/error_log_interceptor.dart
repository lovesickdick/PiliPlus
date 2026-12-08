import 'package:PiliPlus/utils/utils.dart';
import 'package:dio/dio.dart';

/// 全局异常返回日志拦截器。
/// 记录所有"业务错误"与"网络异常"的完整返回内容，供 PC 端与安卓端共用。
/// 只记录异常，正常响应零开销。
class ErrorLogInterceptor extends Interceptor {
  // 高频/无意义接口，避免日志爆炸；用户交互类接口（投币/点赞/评论/消息）不在此列
  static const _skipFragments = [
    'heartbeat',
    'history/report',
    'roomEntryAction',
    'seg.so',
    'online/total',
    '/x/frontend/finger/spi',
    '/x/v2/view/add/hs',
  ];

  static bool _shouldSkip(String url) =>
      _skipFragments.any((f) => url.contains(f));

  static String _safeBody(Object? data) {
    if (data == null) return 'null';
    if (data is String) return data.length > 2000 ? '${data.substring(0, 2000)}…(len=${data.length})' : data;
    final s = data.toString();
    return s.length > 2000 ? '${s.substring(0, 2000)}…(len=${s.length})' : s;
  }

  void _log({
    required String url,
    required String method,
    required int? statusCode,
    required Object? body,
    Object? requestData,
    Map<String, String>? requestHeaders,
    String? reason,
  }) {
    final buf = StringBuffer()
      ..writeln('[HttpError] $method $url')
      ..writeln('statusCode: $statusCode')
      ..writeln('reason: ${reason ?? '-'}')
      ..writeln('requestData: ${_safeBody(requestData)}')
      ..writeln('requestHeaders: $requestHeaders')
      ..writeln('responseBody: ${_safeBody(body)}');
    Utils.reportError(buf.toString(), StackTrace.current);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    final url = response.requestOptions.uri.toString();
    if (!_shouldSkip(url)) {
      final data = response.data;
      final statusCode = response.statusCode;
      final bool httpError = statusCode == null || statusCode < 200 || statusCode >= 300;
      bool bizError = false;
      String? codeStr;
      if (data is Map) {
        final code = data['code'];
        if (code is int && code != 0) {
          bizError = true;
          codeStr = code.toString();
        }
      }
      if (httpError || bizError) {
        _log(
          url: url,
          method: response.requestOptions.method,
          statusCode: statusCode,
          body: data,
          requestData: response.requestOptions.data,
          requestHeaders: response.requestOptions.headers.map(
            (k, v) => MapEntry(k, v.toString()),
          ),
          reason: bizError ? 'bizCode=$codeStr' : null,
        );
      }
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final url = err.requestOptions.uri.toString();
    if (!_shouldSkip(url)) {
      _log(
        url: url,
        method: err.requestOptions.method,
        statusCode: err.response?.statusCode,
        body: err.response?.data ?? err.error,
        requestData: err.requestOptions.data,
        requestHeaders: err.requestOptions.headers.map(
          (k, v) => MapEntry(k, v.toString()),
        ),
        reason: 'dioException type=${err.type} message=${err.message}',
      );
    }
    handler.next(err);
  }
}
