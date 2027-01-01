import '../../test.dart';

void main() {
  test('artist lookup defaults to local artwork without initializing plugins', () async {
    final info = await Backend.instance.getArtistInfo('Artist');
    expect(info.imageUrl, isNull);
  });
}
