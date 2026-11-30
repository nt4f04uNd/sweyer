import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../test.dart';

class FakePlayerInterfaceColorStyleArtColorBuilder extends PlayerInterfaceColorStyleArtColorBuilder {
  @override
  Future<ColorScheme?> buildColorScheme(ui.Image image) async {
    return ColorScheme.fromSeed(seedColor: kBlueSquareColor);
  }
}
