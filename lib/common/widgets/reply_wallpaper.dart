import 'dart:io';
import 'dart:ui' as ui;

import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/widgets.dart';

/// 评论区底层壁纸，必须放在 Stack 内使用（Positioned.fill）。
/// 仅移动端生效；按容器宽度等比缩放后沿纵向循环平铺，保持比例、不拉伸。
/// 未设置自定义壁纸时使用内置默认壁纸（assets/images/bg.jpg）。
class ReplyWallpaper extends StatelessWidget {
  const ReplyWallpaper({super.key});

  static const _defaultAsset = 'assets/images/bg.jpg';

  /// 统一的壁纸 provider 解析：自定义壁纸存在则用之，否则回退内置默认壁纸。
  static ImageProvider resolveProvider() {
    final path = Pref.commentWallpaper;
    if (path.isNotEmpty) {
      final file = File(path);
      if (file.existsSync()) return FileImage(file);
    }
    return const AssetImage(_defaultAsset);
  }

  @override
  Widget build(BuildContext context) {
    if (!PlatformUtils.isMobile) return const SizedBox.shrink();

    return Positioned.fill(
      child: TileWallpaper(provider: resolveProvider()),
    );
  }
}

/// 按容器宽度等比缩放、沿纵向循环平铺的壁纸（铺满父级 tight 约束）。
/// 与 [ReplyWallpaper] 共用 provider，供评论页与保存预览页复用。
class TileWallpaper extends StatefulWidget {
  const TileWallpaper({
    super.key,
    required this.provider,
  });

  final ImageProvider provider;

  @override
  State<TileWallpaper> createState() => _TileWallpaperState();
}

class _TileWallpaperState extends State<TileWallpaper> {
  ui.Image? _image;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 在 didChangeDependencies 中解析，才能通过 createLocalImageConfiguration
    // 拿到设备 DPR/方向等环境配置（initState 阶段 inherited widget 尚未就绪）。
    _attach();
  }

  @override
  void didUpdateWidget(TileWallpaper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.provider != widget.provider) {
      _detach();
      _attach();
    }
  }

  void _attach() {
    // didChangeDependencies 可能多次触发，先解绑避免重复注册监听器。
    _detach();
    _stream = widget.provider.resolve(
      createLocalImageConfiguration(context),
    );
    _listener = ImageStreamListener(
      (info, _) {
        if (!mounted) return;
        setState(() => _image = info.image);
      },
      onError: (_, __) {
        if (!mounted) return;
        // 与原 Image(errorBuilder: (_) => const SizedBox.shrink()) 一致，静默降级。
        setState(() => _image = null);
      },
      reportErrors: false,
    );
    _stream!.addListener(_listener!);
  }

  void _detach() {
    if (_stream != null && _listener != null) {
      _stream!.removeListener(_listener!);
    }
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) return const SizedBox.shrink();
    return CustomPaint(
      painter: _TileWallpaperPainter(image),
      size: Size.infinite,
    );
  }
}

class _TileWallpaperPainter extends CustomPainter {
  _TileWallpaperPainter(this.image);

  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final tileWidth = size.width;
    final tileHeight = tileWidth * image.height / image.width;
    if (tileHeight <= 0) return;
    final paint = Paint()..filterQuality = ui.FilterQuality.low;
    for (var y = 0.0; y < size.height; y += tileHeight) {
      canvas.drawImageRect(
        image,
        src,
        Rect.fromLTWH(0, y, tileWidth, tileHeight),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TileWallpaperPainter oldDelegate) =>
      oldDelegate.image != image;
}
