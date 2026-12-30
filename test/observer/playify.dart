import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playify/playify.dart';

/// Simulates Apple Music playback and records commands that modify the system player.
class PlayifyChannelObserver {
  bool playing = false;
  int? songId;
  double position = 0;
  MockStreamHandlerEventSink? _events;
  bool get listening => _events != null;
  void notifyTrackChanged() => _events!.success(PlayifyStatus.playing.index);

  bool failSetQueue = false;
  final commands = <MethodCall>[];
  Iterable<String> get methods => commands.map((call) => call.method);

  PlayifyChannelObserver(TestDefaultBinaryMessenger messenger) {
    messenger.setMockStreamHandler(
      const EventChannel('com.kaya.playify/playify_status'),
      MockStreamHandler.inline(
        onListen: (_, events) {
          _events = events;
        },
        onCancel: (_) {
          _events = null;
        },
      ),
    );
    messenger.setMockMethodCallHandler(Playify.playerChannel, (call) async {
      switch (call.method) {
        case 'getPlaybackSnapshot':
          return {'playing': playing, if (songId != null) 'songID': songId.toString(), 'position': position};
        case 'getRepeatMode':
          return 'none';
        default:
          commands.add(call);
          if (failSetQueue && call.method == 'setQueue') {
            throw PlatformException(code: 'songError');
          }
          return null;
      }
    });
  }
}
