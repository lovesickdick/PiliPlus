import 'dart:io';

import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/painting.dart';

/// 评论区「指定用户头像框」工具。
///
/// 用户名用空格分隔，任意单词命中即视为匹配（子串匹配、大小写不敏感）。
/// 头像框为带透明抠图圆的正方形 PNG，抠图圆直径占图片宽度 [holeRatio]。
abstract final class AvatarFrameUtils {
  /// 内置头像框 asset 路径
  static const String builtinAsset = 'assets/images/avatar_frame_default.png';

  /// 抠图圆直径 / 图片宽度（实测内置图为 558/1010）
  static const double holeRatio = 0.552;

  static bool enabled = Pref.enableAvatarFrame;
  static String names = Pref.avatarFrameNames;
  static String customPath = Pref.avatarFramePath;
  static double scale = Pref.avatarFrameScale;
  static double borderWidth = Pref.avatarFrameBorderWidth;
  static String medalText = Pref.avatarFrameMedalText;
  static bool grayscale = Pref.enableAvatarGrayscale;

  static RegExp? _namesRegExp;
  static ImageProvider? _frameProvider;
  static String? _frameProviderKey;

  /// 设置变更后调用，重新读取偏好并清空缓存
  static void init() {
    enabled = Pref.enableAvatarFrame;
    names = Pref.avatarFrameNames;
    customPath = Pref.avatarFramePath;
    scale = Pref.avatarFrameScale;
    borderWidth = Pref.avatarFrameBorderWidth;
    medalText = Pref.avatarFrameMedalText;
    grayscale = Pref.enableAvatarGrayscale;
    _namesRegExp = null;
    _frameProvider = null;
    _frameProviderKey = null;
  }

  /// 用户名是否命中任一指定关键词
  static bool matches(String? name) {
    if (!enabled || name == null || name.isEmpty) return false;
    final regExp = _namesRegExp ??= _buildRegExp(names);
    if (regExp.pattern.isEmpty) return false;
    return regExp.hasMatch(name);
  }

  static RegExp _buildRegExp(String input) {
    final words = input
        .split(RegExp(r'[\s|]+'))
        .where((word) => word.isNotEmpty)
        .map(RegExp.escape);
    return RegExp(words.join('|'), caseSensitive: false);
  }

  /// 当前头像框图片源：优先自定义文件（存在时），否则内置 asset
  static ImageProvider? get frameProvider {
    final path = customPath;
    if (path.isNotEmpty) {
      final file = File(path);
      if (file.existsSync()) {
        if (_frameProviderKey == path) return _frameProvider;
        _frameProviderKey = path;
        return _frameProvider = FileImage(file);
      }
    }
    if (_frameProviderKey == builtinAsset) return _frameProvider;
    _frameProviderKey = builtinAsset;
    return _frameProvider = const AssetImage(builtinAsset);
  }

  /// 头像框显示尺寸：让抠图圆恰好套住头像
  static double frameSize(double avatarSize) =>
      avatarSize / holeRatio * scale;
}
