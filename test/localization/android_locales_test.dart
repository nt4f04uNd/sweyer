import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sweyer/constants/config.dart';
import 'package:xml/xml.dart';

void main() {
  test('Android app language settings list all languages supported by Sweyer', () {
    const android = 'android/app/src/main';
    final manifest = XmlDocument.parse(File('$android/AndroidManifest.xml').readAsStringSync());
    final application = manifest.rootElement.getElement('application')!;
    expect(application.getAttribute('android:localeConfig'), '@xml/locale_config');

    final config = XmlDocument.parse(File('$android/res/xml/locale_config.xml').readAsStringSync());
    expect(config.rootElement.name.local, 'locale-config');
    final languages = config.rootElement.findElements('locale').map((locale) => locale.getAttribute('android:name'));
    expect(languages, unorderedEquals(Config.supportedLocales.map((locale) => locale.languageCode)));
  });
}
