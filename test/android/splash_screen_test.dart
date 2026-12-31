import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

void main() {
  const res = 'android/app/src/main/res';

  test('The splash icon morphs continuously and all layers finish together', () {
    final styles = XmlDocument.parse(File('$res/values-v31/styles.xml').readAsStringSync());
    final theme = styles.findAllElements('style').singleWhere((style) => style.getAttribute('name') == 'LaunchTheme');
    final items = {for (final item in theme.findElements('item')) item.getAttribute('name'): item.innerText};
    final icon = items['android:windowSplashScreenAnimatedIcon']!.split('/').last;
    final duration = int.parse(items['android:windowSplashScreenAnimationDuration']!);
    final drawable = XmlDocument.parse(File('$res/drawable-v31/$icon.xml').readAsStringSync());
    final vector = drawable.findAllElements('vector').single;
    final targets = drawable.findAllElements('target');
    expect(targets, isNotEmpty);

    for (final target in targets) {
      final name = target.getAttribute('android:name')!;
      final layer = vector.descendantElements.singleWhere((element) => element.getAttribute('android:name') == name);
      final steps = target.findAllElements('objectAnimator');
      final total = steps.fold<int>(0, (sum, step) => sum + int.parse(step.getAttribute('android:duration')!));
      expect(total, duration, reason: name);

      // Android can only morph paths with matching commands and parameter counts.
      var path = layer.getAttribute('android:pathData');
      for (final step in steps.where((step) => step.getAttribute('android:propertyName') == 'pathData')) {
        expect(step.getAttribute('android:valueFrom'), path, reason: name);
        final next = step.getAttribute('android:valueTo')!;
        expect(_pathStructure(next), _pathStructure(path!), reason: name);
        path = next;
      }
    }
  });
}

String _pathStructure(String path) => path.replaceAll(RegExp(r'-?\d+(?:\.\d+)?'), '#').replaceAll(RegExp(r'[ ,]'), '');
