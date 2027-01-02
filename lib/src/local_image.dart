import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'ui.dart';

class LocalImage extends StatelessWidget {
  const LocalImage(
    this.path, {
    super.key,
    required this.error,
    this.thumbnail = false,
  });
  final String path;
  final Widget error;
  final bool thumbnail;

  @override
  Widget build(BuildContext context) {
    final file = File(path);
    if (path.toLowerCase().endsWith('.svg')) {
      return SvgPicture.file(
        file,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => error,
      );
    }
    return Image.file(
      file,
      fit: BoxFit.contain,
      cacheWidth: thumbnail ? 132 : null,
      errorBuilder: (_, _, _) => error,
    );
  }
}

class ZoomableImage extends StatelessWidget {
  const ZoomableImage(this.child, {super.key, this.expanded});
  final Widget child;
  final Widget? expanded;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '放大图表',
      child: MouseRegion(
        cursor: SystemMouseCursors.zoomIn,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => showDialog<void>(
            context: context,
            builder: (context) => Dialog(
              insetPadding: const EdgeInsets.all(20),
              backgroundColor: context.tone.card,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  InteractiveViewer(maxScale: 8, child: expanded ?? child),
                  Positioned(
                    right: 6,
                    top: 6,
                    child: IconButton(
                      tooltip: '关闭图表',
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}
