import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// [Backend.getArtistInfo] response.
class GetArtistInfoResponse {
  /// Artist image url.
  final String? imageUrl;

  GetArtistInfoResponse({required this.imageUrl});

  factory GetArtistInfoResponse.fromMap(Map map) {
    return GetArtistInfoResponse(imageUrl: map['imageUrl']);
  }
}

/// A namespace for connection methods with the backend.
///
/// Backend source code is available at https://github.com/nt4f04uNd/sweyer-backend.
class Backend {
  static Backend instance = Backend.offline();

  Backend.offline() : _artistInfoService = null;

  Backend({required Future<Map?> Function(String name) fetchArtistInfo})
    : _artistInfoService = _ArtistInfoFileService(fetchArtistInfo);

  final _ArtistInfoFileService? _artistInfoService;

  // Open the cache only on the first online lookup. Offline builds never read cached URLs.
  late final _cacheManager = _artistInfoService == null
      ? null
      : CacheManager(Config('backend', maxNrOfCacheObjects: 500, fileService: _artistInfoService));

  /// Calls to the backend to find the info about artist.
  Future<GetArtistInfoResponse> getArtistInfo(String name) async {
    final file = await _cacheManager?.getSingleFile(name);
    if (file == null || !file.existsSync()) {
      return GetArtistInfoResponse(imageUrl: null);
    }
    return GetArtistInfoResponse.fromMap(jsonDecode(await file.readAsString()));
  }
}

class _ArtistInfoFileService extends FileService {
  _ArtistInfoFileService(this._fetchArtistInfo);

  final Future<Map?> Function(String name) _fetchArtistInfo;

  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) async {
    return _ArtistInfoServiceResponse(await _fetchArtistInfo(url));
  }
}

class _ArtistInfoServiceResponse extends FileServiceResponse {
  _ArtistInfoServiceResponse(this.data);
  final Map? data;

  final DateTime _receivedTime = clock.now();

  @override
  Stream<List<int>> get content => Stream.value(utf8.encode(jsonEncode(data)));

  @override
  int? get contentLength => null;

  @override
  String? get eTag => null;

  @override
  String get fileExtension => '';

  @override
  int get statusCode => data == null ? 404 : 200;

  @override
  DateTime get validTill => _receivedTime.add(const Duration(days: 3));
}
