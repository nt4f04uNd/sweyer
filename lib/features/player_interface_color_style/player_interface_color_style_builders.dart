import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sweyer/sweyer.dart';

final playerInterfaceColorStyleArtColorBuilderProvider = Provider(
  (ref) => PlayerInterfaceColorStyleArtColorBuilder(),
);

abstract class PlayerInterfaceColorStyleBuilder {
  ContentArtOnLoadCallback buildOnLoad(BuildContext context);
}

class PlayerInterfaceColorStyleArtColorBuilder implements PlayerInterfaceColorStyleBuilder {
  @visibleForTesting
  Future<ColorScheme?> buildColorScheme(ui.Image image) async {
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) {
      return null;
    }
    return await ColorScheme.fromImageProvider(provider: MemoryImage(byteData.buffer.asUint8List()));
  }

  @override
  ContentArtOnLoadCallback buildOnLoad(BuildContext context) {
    final theme = Theme.of(context);
    return (image) async {
      final colorScheme = await buildColorScheme(image);
      PlayerInterfaceColorStyleControl.instance.updateColorScheme(
        theme,
        colorScheme,
      );
    };
  }
}
