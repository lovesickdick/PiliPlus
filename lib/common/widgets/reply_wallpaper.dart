import 'dart:io';

import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/widgets.dart';

/// 评论区底层壁纸，必须放在 Stack 内使用。
/// 仅移动端生效；按屏幕宽度等比缩放，保持比例、不拉伸。
/// 未设置自定义壁纸时使用内置默认壁纸（assets/images/bg.jpg）。
class ReplyWallpaper extends StatelessWidget {
  const ReplyWallpaper({super.key});

  static const _defaultAsset = 'assets/images/bg.jpg';

  @override
  Widget build(BuildContext context) {
    if (!PlatformUtils.isMobile) return const SizedBox.shrink();

    ImageProvider provider;
    final path = Pref.commentWallpaper;
    if (path.isEmpty) {
      provider = const AssetImage(_defaultAsset);
    } else {
      final file = File(path);
      provider = file.existsSync()
          ? FileImage(file)
          : const AssetImage(_defaultAsset);
    }

    return Positioned.fill(
      child: Image(
        image: provider,
        width: MediaQuery.sizeOf(context).width,
        fit: BoxFit.fitWidth,
        alignment: Alignment.topCenter,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      ),
    );
  }
}
