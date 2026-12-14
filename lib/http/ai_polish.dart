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
      ),
    );

    final data = response.data;
    if (data == null) throw const AiPolishException('空响应');
    final choices = data['choices'];
    if (choices is! List || choices.isEmpty) {
      throw AiPolishException(data['error']?.toString() ?? '无改写结果');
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
}

class AiPolishException implements Exception {
  final String message;
  const AiPolishException(this.message);

  @override
  String toString() => message;
}
