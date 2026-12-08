import 'dart:io';

import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/widgets.dart';

/// 评论区底层壁纸，必须放在 Stack 内使用。
/// 仅移动端生效；按屏幕宽度等比缩放，保持比例、不拉伸。
class ReplyWallpaper extends StatelessWidget {
  const ReplyWallpaper({super.key});

  @override
  Widget build(BuildContext context) {
    final path = Pref.commentWallpaper;
    if (!PlatformUtils.isMobile || path.isEmpty) {
      return const SizedBox.shrink();
    }
    final file = File(path);
    if (!file.existsSync()) return const SizedBox.shrink();

    return Positioned.fill(
      child: Image.file(
        file,
        width: MediaQuery.sizeOf(context).width,
        fit: BoxFit.fitWidth,
        alignment: Alignment.topCenter,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      ),
    );
  }
}
