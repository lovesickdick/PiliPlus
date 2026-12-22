// 评论批量举报·持久化仓库
// 存储位置：GStorage.setting（Hive Box<dynamic>），JSON 编解码；缺失或损坏时回退默认值。

import 'dart:convert';

import 'package:PiliPlus/models/comment_report/comment_report_models.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';

abstract final class CommentReportRepository {
  static const int defaultReasonType = 7;

  static List<CommentReportItem> loadQueue() {
    try {
      final raw = GStorage.setting.get(SettingBoxKey.commentReportQueue);
      if (raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          return decoded
              .whereType<Map<dynamic, dynamic>>()
              .map(
                (e) => CommentReportItem.fromJson(Map<String, dynamic>.from(e)),
              )
              .toList();
        }
      }
    } catch (_) {
      // 存档损坏，回退空队列
    }
    return <CommentReportItem>[];
  }

  static Future<void> saveQueue(List<CommentReportItem> queue) =>
      GStorage.setting.put(
        SettingBoxKey.commentReportQueue,
        jsonEncode(queue.map((e) => e.toJson()).toList()),
      );

  static CommentReportLimitState loadLimitState() {
    try {
      final raw = GStorage.setting.get(SettingBoxKey.commentReportLimitState);
      if (raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return CommentReportLimitState.fromJson(
            Map<String, dynamic>.from(decoded),
          );
        }
      }
    } catch (_) {
      // 存档损坏，回退默认限流状态
    }
    return CommentReportLimitState();
  }

  static Future<void> saveLimitState(CommentReportLimitState state) =>
      GStorage.setting.put(
        SettingBoxKey.commentReportLimitState,
        jsonEncode(state.toJson()),
      );

  static CommentReportDeleteState loadDeleteState() {
    try {
      final raw = GStorage.setting.get(SettingBoxKey.commentReportDeleteState);
      if (raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return CommentReportDeleteState.fromJson(
            Map<String, dynamic>.from(decoded),
          );
        }
      }
    } catch (_) {
      // 存档损坏，回退默认删除状态
    }
    return CommentReportDeleteState();
  }

  static Future<void> saveDeleteState(CommentReportDeleteState state) =>
      GStorage.setting.put(
        SettingBoxKey.commentReportDeleteState,
        jsonEncode(state.toJson()),
      );

  static bool loadEnabled() =>
      GStorage.setting.get(SettingBoxKey.commentReportEnabled) == true;

  static Future<void> saveEnabled(bool value) =>
      GStorage.setting.put(SettingBoxKey.commentReportEnabled, value);

  static int loadReasonType() {
    final value = GStorage.setting.get(SettingBoxKey.commentReportReasonType);
    if (value is int) return value;
    if (value is num) return value.toInt();
    return defaultReasonType;
  }

  static Future<void> saveReasonType(int value) =>
      GStorage.setting.put(SettingBoxKey.commentReportReasonType, value);

  static String loadReasonDesc() =>
      GStorage.setting.get(SettingBoxKey.commentReportReasonDesc)?.toString() ??
      '';

  static Future<void> saveReasonDesc(String value) =>
      GStorage.setting.put(SettingBoxKey.commentReportReasonDesc, value);

  /// 一键举报黑名单（独立存储，与本地屏蔽 Pref.blackMids 完全分离）
  static List<int> loadBlackMids() {
    try {
      final raw = GStorage.setting.get(SettingBoxKey.commentReportBlackMids);
      if (raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          return decoded
              .map((e) {
                if (e is int) return e;
                if (e is num) return e.toInt();
                return int.tryParse(e.toString()) ?? 0;
              })
              .where((e) => e > 0)
              .toSet()
              .toList();
        }
      }
    } catch (_) {
      // 存档损坏，回退空名单
    }
    return <int>[];
  }

  static Future<void> saveBlackMids(List<int> mids) => GStorage.setting.put(
    SettingBoxKey.commentReportBlackMids,
    jsonEncode(mids),
  );

  /// 限流配置（缺失或损坏时回退默认配置）
  static CommentReportConfig loadConfig() {
    try {
      final raw = GStorage.setting.get(SettingBoxKey.commentReportConfig);
      if (raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return CommentReportConfig.fromJson(
            Map<String, dynamic>.from(decoded),
          );
        }
      }
    } catch (_) {
      // 存档损坏，回退默认配置
    }
    return const CommentReportConfig();
  }

  static Future<void> saveConfig(CommentReportConfig config) =>
      GStorage.setting.put(
        SettingBoxKey.commentReportConfig,
        jsonEncode(config.toJson()),
      );

  static int loadProgressTotal() {
    final raw = GStorage.setting.get(SettingBoxKey.commentReportProgressTotal);
    if (raw is int) return raw < 0 ? 0 : raw;
    if (raw is num) {
      final value = raw.toInt();
      return value < 0 ? 0 : value;
    }
    return 0;
  }

  static int loadProgressDone() {
    final raw = GStorage.setting.get(SettingBoxKey.commentReportProgressDone);
    if (raw is int) return raw < 0 ? 0 : raw;
    if (raw is num) {
      final value = raw.toInt();
      return value < 0 ? 0 : value;
    }
    return 0;
  }

  static Future<void> saveProgress(int total, int done) async {
    await GStorage.setting.put(
      SettingBoxKey.commentReportProgressTotal,
      total < 0 ? 0 : total,
    );
    await GStorage.setting.put(
      SettingBoxKey.commentReportProgressDone,
      done < 0 ? 0 : done,
    );
  }
}
