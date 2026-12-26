/// Stands in for libtorrent in a browser, which can't connect to the people sharing a torrent.
/// Nothing gets this far there: the app says so first.
library;

enum TorrentState { error }

Never _no() => throw UnsupportedError('libtorrent');

class LibtorrentFlutter {
  static LibtorrentFlutter get instance => _no();
  static Future<void> init({bool fetchTrackers = true}) async => _no();
  int addMagnet(String src, String dir, bool stream) => _no();
  int addTorrentFile(String path, String dir, bool stream) => _no();
  void removeTorrent(int id, {bool deleteFiles = false}) => _no();
  List<({int index, String path, int size})> getFiles(int id) => _no();
  ({int id, String url}) startStream(int id, {int fileIndex = 0, int maxCacheBytes = 0}) => _no();
  void stopStream(int id) => _no();
  void setFilePriorities(int id, List<int> x) => _no();
  Map<int, ({TorrentState state, String errorMsg, int totalDone, int numPeers, bool isFinished})> get torrents => _no();
}
