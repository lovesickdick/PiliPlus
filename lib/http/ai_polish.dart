import 'package:dio/dio.dart';
import 'package:PiliPlus/utils/storage_pref.dart';

/// AI 文案润色服务（评论区一键过和谐）。
/// 走 OpenAI Chat Completions 兼容接口，配置来自设置中的 URL/KEY/model/提示词。
abstract final class AiPolish {
  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 60),
      headers: {
        'Content-Type': 'application/json',
      },
    ),
  );

  /// 用设置中的提示词改写 [text]，返回可直接发送的正文。
  /// 失败时抛出 [AiPolishException]，由调用方 toast 提示。
  static Future<String> polish(String text) async {
    final prompt = Pref.aiPolishPrompt.replaceAll('{input}', text);
    final response = await _dio.post<Map<String, dynamic>>(
      Pref.aiApiUrl,
      data: {
        'model': Pref.aiModel,
        'messages': [
          {'role': 'user', 'content': prompt},
        ],
        // Xing4.1-Preview 默认开启深度思考，关闭后 content 只含正文
        'chat_template_kwargs': {'enable_thinking': false},
        'temperature': 0.8,
        'stream': false,
      },
      options: Options(
        headers: {
          'Authorization': 'Bearer ${Pref.aiApiKey}',
        },
        // 接受所有状态码，统一在下方解析 error 结构给出可读提示
        validateStatus: (_) => true,
      ),
    );

    final data = response.data;
    if (data == null) {
      throw AiPolishException('请求失败（HTTP ${response.statusCode}）');
    }
    // 非 2xx：解析官方 error 结构（鉴权失败/限流等），避免抛出英文 DioException
    if (response.statusCode != null &&
        (response.statusCode! < 200 || response.statusCode! >= 300)) {
      throw AiPolishException(_readableError(data, response.statusCode!));
    }
    final choices = data['choices'];
    if (choices is! List || choices.isEmpty) {
      throw AiPolishException(_readableError(data, response.statusCode));
    }
    final first = choices.first;
    if (first is! Map) throw const AiPolishException('响应格式异常');
    final message = first['message'];
    final content = message is Map ? message['content'] : null;
    if (content is! String || content.trim().isEmpty) {
      throw const AiPolishException('改写内容为空');
    }
    return content.trim();
  }

  /// 从官方错误响应中提取可读信息，按 code 给出中文提示。
  static String _readableError(Map<String, dynamic> data, int? status) {
    final error = data['error'];
    final code = error is Map ? error['code'] : data['code'];
    final message = error is Map ? error['message'] : data['message'];
    final suffix = status == null ? '' : '（HTTP $status）';
    final codeText = code?.toString() ?? '';
    final msgText = message?.toString() ?? '';
    if (codeText.contains('401') ||
        codeText.toLowerCase().contains('auth') ||
        codeText.toLowerCase().contains('token') ||
        codeText.toLowerCase().contains('key')) {
      return 'API Key 无效或未开通该模型$suffix';
    }
    if (codeText.contains('429') ||
        codeText.toLowerCase().contains('rate') ||
        codeText.toLowerCase().contains('limit')) {
      return '请求过于频繁，请稍后再试$suffix';
    }
    final detail = msgText.isNotEmpty
        ? msgText
        : (codeText.isNotEmpty ? codeText : '未知错误');
    return 'AI 返回错误：$detail$suffix';
  }
}

class AiPolishException implements Exception {
  final String message;
  const AiPolishException(this.message);

  @override
  String toString() => message;
}
