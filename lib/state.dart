import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'api.dart';
import 'data.dart';
import 'fetch.dart';
import 'room.dart';
import 'words.dart';

enum Section { home, movies, shows, anime, library, party, search, settings }

/// A part of My List with a name. A title can be in several.
class Folder {
  const Folder(this.id, this.name, this.keys, this.at);

  /// Made from the time it was created, so sorting by it gives that order.
  final String id, name;

  /// May still mention titles that left My List, so putting one back also puts it back here.
  final List<String> keys;

  /// When it last changed, in milliseconds.
  final int at;
}

class Watch {
  Watch(this.k, this.ep, this.p, this.at);
  final String k;
  final int ep; // 0 for a movie
  final double p; // 0 to 100
  final DateTime at;
  String get when => dayOf(at);
  /// The rest is credits.
  bool get done => p >= 95;
}

enum Dl { downloading, checking, waiting, paused, failed, ready }

class Download {
  Download(this.k, this.ep, this.mb, this.p, this.st, {this.src = '', this.part, this.path = '', this.note = '', this.root, this.subs = false, this.keep = false});

  /// Places are kept from the video folder, which can move between app updates on phones.
  /// A folder the person chose stays where it is.
  Download.from(Json j, String folder) : this(j['k'], j['ep'], j['mb'], j['p'], Dl.values.byName(j['st']), src: j['src'], part: j['part'], path: j['path'] == '' ? '' : '${j['root'] ?? folder}/${j['path']}', note: j['note'], root: j['root'], subs: j['subs'] == true, keep: j['keep'] == true);
  Json json(String folder) => {'k': k, 'ep': ep, 'mb': mb, 'p': p, 'st': (st == Dl.checking ? Dl.waiting : st).name, 'src': src, 'part': part, 'path': path.isEmpty ? '' : path.substring((root ?? folder).length + 1), 'note': note, 'root': root, 'subs': subs, 'keep': keep};

  final String k;
  final int ep;

  /// The link or torrent it comes from, and which of the torrent's files.
  final String src;
  String? part;

  /// The chosen folder it is in, null for the usual one.
  final String? root;

  /// Whether its subtitles have been looked for.
  bool subs;

  /// The person brought it back after it was removed for being watched.
  bool keep;

  /// Megabytes in all, 0 until known. [path] is the file to play once it's ready.
  double mb, p;
  String path;

  /// What is going on, or why it stopped.
  String note;
  Dl st;
  bool get active => st == Dl.downloading || st == Dl.waiting || st == Dl.checking;
}

/// Something said in a party. Without [who] it is a notice.
class Line {
  const Line(this.who, this.text, {this.me = false});
  final String who, text;
  final bool me;
}

class Party {
  Party(this.k, this.ep, {required this.host, required this.code, this.hostName = ''});
  final String k, code, hostName;
  int ep;
  final bool host;

  /// Everyone else who is there, the host first, and whether playback has started.
  List<String> people = [];
  bool live = false;
  final said = <Line>[];
}

/// Black box over subtitles that are part of the picture. Percent of the video,
/// so it lands in the same place at any window size.
class CoverBox {
  CoverBox({this.on = false});
  bool on;
  double w = 52, h = 13, y = 6, dark = 100;

  /// Differs from what a show starts with when boxes are [usual]ly on or off.
  bool changed(bool usual) => on != usual || w != 52 || h != 13 || y != 6 || dark != 100;
}

class Toast {
  Toast(this.text, [this.undo, this.file, this.does = 'Undo']);
  final String text;

  /// What the button does, and what it says.
  final VoidCallback? undo;
  final String does;

  /// A title just put in My List, that can go straight into a folder from here.
  final String? file;
}

/// Download queue: one at a time, the rest wait their turn. Kept in a file, so it survives closing the app.
class Downloads extends ChangeNotifier {
  List<Download> items = [];

  /// The one running, and the end of the last one, so two never write the same files.
  (Download, Stop)? _job;
  Future<void> _last = Future.value();

  /// Null in tests and when signed out: nothing is written to disk.
  Directory? _home;
  final _bin = <String>{};
  Timer? _save;
  int _turn = 0;

  /// The usual place for videos, empty until known.
  String get _usual => _home?.path ?? '';

  /// Where new videos go when the person chose a folder. Kept on this device only.
  String? _to;
  String get folder => _to ?? _usual;

  /// Saves new videos in [picked] from now on. The ones already here stay where they are.
  Future<void> moveTo(String picked) async {
    var at = picked.replaceAll('\\', '/').replaceFirst(RegExp(r'/+$'), '');
    // A folder of its own, so nothing of the person's gets mixed in.
    if (at.split('/').last != 'HYFLIX') at = '$at/HYFLIX';
    final probe = File('$at/.hyflix');
    try {
      await probe.create(recursive: true);
      await probe.delete();
    } on FileSystemException {
      throw const Trouble('HYFLIX can’t save there. Choose another folder.');
    }
    if (_home == null) return;
    _to = at.toLowerCase() == _usual.replaceAll('\\', '/').toLowerCase() ? null : at;
    _keep();
    notifyListeners();
    _space().ignore();
  }

  /// Megabytes left on this device. Null when it can't be told.
  double? free;

  void _next() {
    final j = _job;
    if (j != null && (j.$1.st != Dl.downloading && j.$1.st != Dl.checking || !items.contains(j.$1))) {
      j.$2();
      _job = null;
    }
    if (_job == null) {
      final x = items.where((x) => x.st == Dl.downloading).firstOrNull ?? items.where((x) => x.st == Dl.waiting).firstOrNull;
      if (x != null) {
        x.st = Dl.downloading;
        final stop = Stop();
        _job = (x, stop);
        _last = _last.then((_) => _run(x, stop));
      }
    }
    _keep();
    notifyListeners();
  }

  String _dir(Download d) => '${d.root ?? _usual}/${d.k}-${d.ep}';

  Future<void> _run(Download d, Stop stop) async {
    if (stop.on) return;
    try {
      // Removed a moment ago and asked for again: the old piece may be of another video.
      if (_home != null && _bin.contains(_dir(d))) {
        final old = dirOf(d);
        if (await old.exists()) await old.delete(recursive: true);
        _bin.remove(_dir(d));
      }
      final path = await fetch(d, Directory(_dir(d)), () => stop.on ? null : notifyListeners(), stop);
      if (stop.on) return;
      d.st = Dl.checking;
      notifyListeners();
      if (_home != null && !await File(path).exists()) throw const Trouble('The file is missing. Try again.');
      d
        ..path = path
        ..p = 100
        ..note = ''
        ..st = Dl.ready;
      _space().ignore();
      _subs().ignore();
    } catch (e) {
      // Paused or deleted, which already shows.
      if (stop.on) return;
      d
        ..st = Dl.failed
        ..note = e is Trouble ? e.text : e is Which ? 'Choose the right file in the player first.' : 'Something went wrong. Try again.';
    } finally {
      stop.client.close(force: true);
      if (_job?.$2 == stop) {
        _job = null;
        _next();
      }
    }
  }

  bool _asking = false;

  /// Gets the subtitles for finished downloads, so they also show without a connection.
  /// What fails now is tried again with the next download or start.
  Future<void> _subs() async {
    if (_home == null || _asking) return;
    _asking = true;
    final tried = <Download>{};
    try {
      while (true) {
        final d = items.where((x) => x.st == Dl.ready && !x.subs && !tried.contains(x)).firstOrNull;
        if (d == null) return;
        tried.add(d);
        try {
          for (final lang in const ['en', 'zh']) {
            if (await savedSubs(dirOf(d), lang) == null) await saveSubs(d.k, d.ep, lang, dirOf(d), 'hyflix-$lang');
          }
          d.subs = true;
          _keep();
        } catch (_) {} // No connection, or deleted meanwhile.
      }
    } finally {
      _asking = false;
    }
  }

  Directory dirOf(Download d) => Directory(_dir(d));

  void set(List<Download> v) {
    items = v;
    _next();
  }

  Download? of(String k, int ep) => items.where((x) => x.k == k && x.ep == ep).firstOrNull;
  /// Whether other episodes come from the same place.
  bool shared(Download d) => items.any((x) => x != d && x.k == d.k && x.src == d.src);
  Download? ready(String k, int ep) => items.where((x) => x.k == k && x.ep == ep && x.st == Dl.ready && x.path.isNotEmpty).firstOrNull;

  void add(String k, int ep, String src, [String? part]) {
    if (of(k, ep) != null) return;
    items = [...items, Download(k, ep, 0, 0, Dl.waiting, src: src, part: part, root: _to)];
    _next();
  }

  /// Pauses the given downloads if any is running, otherwise resumes them.
  void press(List<Download> mine) {
    final run = mine.any((x) => x.st == Dl.downloading || x.st == Dl.waiting);
    for (final x in mine) {
      if (run && (x.st == Dl.downloading || x.st == Dl.waiting)) x.st = Dl.paused;
      if (!run && (x.st == Dl.paused || x.st == Dl.failed)) {
        x
          ..st = Dl.waiting
          ..note = '';
      }
    }
    _next();
  }

  /// Takes [gone] away. The files go once Undo has passed, or at the next start.
  void remove(List<Download> gone) {
    _bin.addAll(gone.map(_dir));
    set([for (final x in items) if (!gone.contains(x)) x]);
    if (_home != null) Timer(const Duration(seconds: 10), _empty);
  }

  Future<void> _empty() async {
    // Not while something is still letting go of its files.
    await _last;
    for (final path in [..._bin]) {
      // Asked for again: [_run] clears it before it starts.
      if (items.any((x) => _dir(x) == path)) continue;
      try {
        final d = Directory(path);
        if (await d.exists()) await d.delete(recursive: true);
        _bin.remove(path);
      } on FileSystemException {
        // Still open in the player, so the next start tries again.
      }
    }
    _keep();
    _space().ignore();
  }

  /// Puts removed items back where they were. A second one can have started
  /// meanwhile, so only one keeps running.
  void restore(List<(int, Download)> gone) {
    final l = [...items];
    for (final (i, x) in gone) {
      l.insert(i.clamp(0, l.length), x);
      _bin.remove(_dir(x));
    }
    var running = _job != null;
    for (final x in l.where((x) => x != _job?.$1 && (x.st == Dl.downloading || x.st == Dl.checking))) {
      if (running) x.st = Dl.waiting;
      running = true;
    }
    set(l);
  }

  // ---------- On disk

  File _list(Directory at, String who) => File('${at.path}/downloads-$who.json');
  File? _file;

  /// Brings back what [who] had downloaded on this device.
  Future<void> load(String who) async {
    final turn = ++_turn;
    final at = await getApplicationSupportDirectory();
    final home = Platform.environment['USERPROFILE'];
    final dir = Directory(Platform.isWindows && home != null ? '$home/Videos/HYFLIX' : '${at.path}/videos');
    var old = <Download>[];
    String? to;
    try {
      final f = _list(at, who);
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString());
        learn(j['titles']);
        old = [for (final x in j['items']) Download.from(x, dir.path)];
        to = j['to'];
        _bin.addAll([for (final String x in j['bin']) x.contains('/') ? x : '${dir.path}/$x']);
      }
      for (final x in old) {
        // Its drive is back.
        if (x.st == Dl.failed && x.p == 100 && x.path.isNotEmpty && await File(x.path).exists()) {
          x
            ..st = Dl.ready
            ..note = '';
        } else if (x.st == Dl.ready && x.root != null && !await Directory(x.root!).exists()) {
          x
            ..st = Dl.failed
            ..note = 'The folder is missing. Connect its drive, then open HYFLIX again.';
        } else if (x.st == Dl.ready && !await File(x.path).exists()) {
          x
            ..st = Dl.failed
            ..p = 0
            ..note = 'The file is missing. Try again.';
        }
      }
    } catch (_) {
      // A damaged list shouldn't stop the app from opening. The videos stay on disk.
    }
    // Someone signed out while this was reading.
    if (turn != _turn) return;
    _file = _list(at, who);
    _home = dir;
    _to = to;
    set([...old, ...items]);
    _empty().ignore();
    _subs().ignore();
    app.tidy();
    api.need();
  }

  /// Deletes every download and the list itself, for a deleted account.
  Future<void> wipe() async {
    final f = _file, dirs = [for (final x in items) _dir(x), ..._bin], on = _home != null;
    close();
    if (!on) return;
    await _last;
    for (final x in [for (final d in dirs) Directory(d), ?f]) {
      try {
        if (await x.exists()) await x.delete(recursive: true);
      } on FileSystemException {
        // Open somewhere else. Nothing more to do for an account that is gone.
      }
    }
  }

  /// Stops without forgetting anything on disk.
  void close() {
    _turn++;
    _write();
    _file = null;
    _home = null;
    _to = null;
    _bin.clear();
    set([]);
    stop();
  }

  void stop() {
    _save?.cancel();
    _save = null;
    _job?.$2();
    _job = null;
  }

  /// Writes the list soon, however many changes come at once.
  void _keep() {
    if (_file == null) return;
    _save ??= Timer(const Duration(seconds: 1), () {
      _save = null;
      _write();
    });
  }

  void _write() {
    final f = _file;
    if (f == null) return;
    try {
      f.parent.createSync(recursive: true);
      // Swapped in whole, so a crash halfway can't damage the list.
      File('${f.path}.new')
        ..writeAsStringSync(jsonEncode({
          'items': [for (final x in items) x.json(_usual)],
          'to': _to,
          'bin': [for (final x in _bin) x.startsWith('$_usual/') ? x.substring(_usual.length + 1) : x],
          // Names and episodes, so downloads also open without a connection.
          'titles': [for (final k in {for (final x in items) x.k}) if (titleOf(k).known) {...titleOf(k).j}..remove('similar')],
        }))
        ..renameSync(f.path);
    } on FileSystemException {
      // Tried again with the next change.
    }
  }

  Future<void> _space() async {
    if (_home == null || Platform.isIOS) return;
    try {
      final r = Platform.isWindows ? await Process.run('powershell', ['-NoProfile', '-Command', '(Get-PSDrive ${folder[0]}).Free']) : await Process.run('df', ['-Pk', _to ?? _home!.parent.path]);
      final out = '${r.stdout}'.trim();
      final n = Platform.isWindows ? double.tryParse(out) : double.parse(out.split('\n').last.split(RegExp(r'\s+'))[3]) * 1024;
      free = n == null ? null : n / 1e6;
      notifyListeners();
    } catch (_) {} // Only a number on screen.
  }
}

class AppState extends ChangeNotifier {
  final dl = Downloads();
  final toast = ValueNotifier<Toast?>(null);

  AppState() {
    // Before anyone's own settings come in.
    _fresh;
  }

  bool signedIn = false;
  String name = 'Hana Lin', email = 'hana@example.com';

  Section section = Section.home;
  bool hideTabs = false;

  /// Bumped to open the Library straight on Downloads.
  final showDownloads = ValueNotifier(0);

  /// Opens a new folder in the library, with this title in it.
  final newFolder = ValueNotifier<String?>(null);

  /// Lets a section step back inside itself first. Returns false when it is
  /// already at its top level.
  final stepBack = <Section, bool Function()>{};

  List<String> list = [];
  List<Watch> hist = [];
  Party? party;

  /// Searches that led somewhere, newest first.
  List<String> recent = [];

  // Settings
  String quality = 'Auto', audio = 'Original', sub = 'Both', subSize = 'Medium', subColour = 'White';
  String dlQuality = '1080p', torrents = 'Off', speed = '1x';

  /// Where playback looks first: 'Automatic', 'Torrents' or 'Video sites'.
  String sourceOrder = 'Automatic';

  /// The video site to ask first; empty means no preference.
  String vodFirst = '';

  /// Built-in video sites turned off, by id.
  List<String> vodOff = [];
  bool vodEnabled(String id) => !vodOff.contains(id);
  String get language => zh ? '简体中文' : 'English';
  set language(String v) => chinese.value = v == '简体中文';
  bool autoNext = true, skipIntros = false, subShade = false, cover = false, advancedFilters = false, wifiOnly = true, cleanUp = false;

  /// Add-ons. Off until someone wants them.
  bool bangumi = false, danmu = false;
  String danmuSize = 'Medium', danmuOpacity = '75%';


  /// Kept with the account, see [Account.saveTorbox].
  String torboxKey = '';

  /// Cover boxes the viewer has changed, by title. Others start from [cover].
  final covers = <String, CoverBox>{};
  CoverBox coverFor(String k) => covers.putIfAbsent(k, () => CoverBox(on: cover));

  /// Where the intro is in a show's episodes, in seconds, marked by the viewer.
  /// [sure] once the start was looked at too: until then it is only taken to be 0.
  final intros = <String, ({double from, double to, bool sure})>{};

  /// The file or link chosen for a movie or episode.
  final videos = <(String, int), String>{};

  /// Every file and link the person added for a movie or episode, oldest first.
  final mine = <(String, int), List<String>>{};
  List<String> sourcesFor(String k, int ep) {
    final now = videos[(k, ep)], all = mine[(k, ep)] ?? const <String>[];
    return [...all, if (now != null && !all.contains(now)) now];
  }

  /// Plays [v] here from now on, and keeps the ones before it.
  void addSource(String k, int ep, String v) {
    final all = {...sourcesFor(k, ep), v}.toList();
    // An account's entry has a largest size.
    mine[(k, ep)] = all.length > 8 ? [for (final x in all) if (x == v || all.indexOf(x) >= all.length - 8) x] : all;
    videos[(k, ep)] = v;
  }

  void dropSource(String k, int ep, String v) => update(() {
    mine[(k, ep)]?.remove(v);
    if (videos[(k, ep)] == v) videos.remove((k, ep));
  });

  /// The file picked inside a torrent, by name.
  final parts = <(String, int), String>{};

  /// Links found by the built-in sources. Kept for this session only, as they can expire.
  final found = <(String, int), String>{};

  /// A finished download comes first, so it also plays without a connection.
  String? videoFor(String k, int ep) => dl.ready(k, ep)?.path ?? videos[(k, ep)] ?? found[(k, ep)];

  void update(VoidCallback f) {
    f();
    notifyListeners();
  }

  /// Counts what changed, apart from the section on screen. See [Live].
  int version = 0;

  @override
  void notifyListeners() {
    version++;
    super.notifyListeners();
  }

  void go(Section s) {
    section = s;
    hideTabs = false;
    // The pages show the same as before, so they needn't be built again.
    super.notifyListeners();
  }

  /// [fresh] is a brand new account with nothing watched or saved.
  void signIn({bool fresh = false, String? name, String? email}) {
    this.name = name ?? 'Hana Lin';
    this.email = email ?? 'hana@example.com';
    signedIn = true;
    // The made-up library is only for tests. [saver] fills in the real one.
    section = Section.home;
    final now = DateTime.now();
    DateTime ago(int days) => now.subtract(Duration(days: days));
    hist = fresh ? [] : [Watch('t90761', 12, 72, ago(0)), Watch('t225008', 2, 15, ago(0)), Watch('m157336', 0, 38, ago(1)), Watch('t106449', 31, 60, ago(1)), Watch('t90761', 11, 100, ago(1)), Watch('t95480', 4, 46, ago(3)), Watch('m682110', 0, 24, ago(3)), Watch('t95396', 5, 100, ago(4)), Watch('m396535', 0, 100, ago(4))];
    recent = [];
    _listed.clear();
    folders = [];
    list = fresh ? [] : ['t90761', 'm157336', 't106449', 't225008', 'm666277', 't95396', 't94796', 'm693134', 't95480', 'm396535', 'm682110', 'm293670'];
    dl.set(
      fresh
          ? []
          : [
              for (final (k, e, mb, p, st) in [('t90761', 11, 800.0, 100.0, Dl.ready), ('t90761', 12, 820.0, 100.0, Dl.ready), ('t90761', 13, 820.0, 62.0, Dl.downloading), ('t90761', 14, 790.0, 0.0, Dl.waiting), ('m157336', 0, 2400.0, 38.0, Dl.paused), ('t95480', 5, 910.0, 71.0, Dl.failed), ('m682110', 0, 2100.0, 100.0, Dl.ready), ('t106449', 29, 620.0, 100.0, Dl.ready), ('t106449', 30, 640.0, 100.0, Dl.ready), ('t106449', 31, 630.0, 100.0, Dl.ready), ('t225008', 1, 810.0, 100.0, Dl.ready), ('t225008', 2, 820.0, 100.0, Dl.ready), ('t225008', 3, 800.0, 100.0, Dl.ready), ('t225008', 4, 830.0, 100.0, Dl.ready), ('m396535', 0, 2240.0, 100.0, Dl.ready)])
                Download(k, e, mb, p, st),
            ],
    );
    notifyListeners();
    api.need();
  }

  void signOut() {
    leaveParty();
    api.halt();
    dl.close();
    videos.clear();
    mine.clear();
    parts.clear();
    found.clear();
    torboxKey = '';
    toast.value = null;
    // The next person here starts with their own.
    restore({'set': _fresh});
    update(() => signedIn = false);
  }

  /// Where to go on in each title, latest first. After a finished episode that is
  /// the next one, once it is out.
  List<Watch> get continuing {
    final seen = <String>{};
    return hist.where((w) => seen.add(w.k)).map((w) {
      if (!w.done) return w;
      if (w.ep == 0 || titleOf(w.k).full && w.ep >= episodesOf(w.k).length) return null;
      final then = watched(w.k, w.ep + 1);
      return Watch(w.k, w.ep + 1, then == null || then.done ? 0 : then.p, w.at);
    }).nonNulls.toList();
  }

  Watch? resume(String k) => continuing.where((w) => w.k == k).firstOrNull;
  Watch? watched(String k, int ep) => hist.where((w) => w.k == k && w.ep == ep).firstOrNull;

  /// Removes downloads a day after they were finished, when that is switched on.
  void tidy() {
    // Not while something is playing: it may be one of them.
    if (!cleanUp || keepPlace != null) return;
    final day = DateTime.now().subtract(const Duration(days: 1));
    bool old(Download d) {
      final w = watched(d.k, d.ep);
      if (d.st != Dl.ready || d.keep || w == null || !w.done || w.at.isAfter(day)) return false;
      try {
        // Downloaded again after it was watched, so it is wanted.
        return File(d.path).lastModifiedSync().isBefore(w.at);
      } on FileSystemException {
        return false;
      }
    }

    final gone = [for (final (i, d) in dl.items.indexed) if (old(d)) (i, d)], n = gone.length;
    if (n == 0) return;
    dl.remove([for (final (_, d) in gone) d]);
    say(tx('Removed $n watched ${n == 1 ? 'download' : 'downloads'}', '已移除 $n 个看完的下载'), () {
      for (final (_, d) in gone) {
        d.keep = true;
      }
      dl.restore(gone.where((g) => dl.of(g.$2.k, g.$2.ep) == null).toList());
    });
  }

  /// Set by an open player: saves the place right now, before the app closes or is put away.
  void Function()? keepPlace;

  void saveProgress(String k, int ep, double p) => update(() {
    hist = [Watch(k, ep, p, DateTime.now()), ...hist.where((w) => w.k != k || w.ep != ep)];
  });

  // ---------- What is kept. One entry per thing, so devices can be merged.

  static const kinds = {'list', 'folder', 'hist', 'video', 'mine', 'cover', 'intro', 'set'};

  /// When each title was put in My List, in milliseconds.
  final _listed = <String, int>{};
  late final _fresh = _settings();

  /// Settings from a newer version. Sent back as they came, or this device would erase them for the others.
  Json _newer = {};

  Json _settings() => {
    ..._newer,
    'quality': quality, 'audio': audio, 'sub': sub, 'subSize': subSize, 'subColour': subColour, 'dlQuality': dlQuality, 'torrents': torrents, 'speed': speed, //
    'sourceOrder': sourceOrder, 'vodFirst': vodFirst, 'vodOff': [...vodOff], //
    'autoNext': autoNext, 'skipIntros': skipIntros, 'subShade': subShade, 'cover': cover, 'advancedFilters': advancedFilters, 'wifiOnly': wifiOnly, 'cleanUp': cleanUp, 'bangumi': bangumi, 'danmu': danmu, 'danmuSize': danmuSize, 'danmuOpacity': danmuOpacity, 'recent': [...recent],
  };

  Map<String, Json> keep() {
    // Older ones get earlier times, so the order stays.
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final (i, k) in list.indexed) {
      _listed.putIfAbsent(k, () => now - i);
    }
    return {
      for (final k in list) 'list/$k': {'at': _listed[k]},
      for (final d in folders) 'folder/${d.id}': {'name': d.name, 'keys': d.keys, 'at': d.at},
      for (final w in hist) 'hist/${w.k}/${w.ep}': {'p': (w.p * 100).round() / 100, 'at': w.at.millisecondsSinceEpoch},
      for (final MapEntry(key: (k, ep), value: src) in videos.entries)
        if (_shared(src)) 'video/$k/$ep': {'src': src, 'part': parts[(k, ep)]},
      for (final MapEntry(key: (k, ep), value: all) in mine.entries)
        if (all.any(_shared)) 'mine/$k/$ep': {'all': [...all.where(_shared)]},
      for (final MapEntry(key: k, value: b) in covers.entries)
        if (b.changed(cover)) 'cover/$k': {'on': b.on, 'w': b.w, 'h': b.h, 'y': b.y, 'dark': b.dark},
      for (final MapEntry(key: k, value: x) in intros.entries) 'intro/$k': {'from': x.from, 'to': x.to, 'sure': x.sure},
      'set': _settings(),
    };
  }

  /// Files on this device mean nothing on another one.
  Json keepHere() => {
    for (final MapEntry(key: (k, ep), value: src) in videos.entries)
      // A browser forgets a picked file when the page closes.
      if (_kept(src)) '$k/$ep': {'src': src, 'part': parts[(k, ep)]},
    for (final MapEntry(key: (k, ep), value: all) in mine.entries)
      if (all.any(_kept)) 'mine/$k/$ep': {'all': [...all.where(_kept)]},
  };
  static bool _kept(String src) => !_shared(src) && !src.startsWith('blob:');
  static bool _shared(String src) => RegExp('^(https?:|magnet:)').hasMatch(src);

  /// Puts back what [keep] gave. [here] is only passed when starting up.
  void restore(Map<String, Json> x, [Json? here]) => update(() {
    Iterable<(List<String>, Json)> of(String kind) => x.entries.where((e) => e.key.startsWith('$kind/')).map((e) => (e.key.split('/').skip(1).toList(), e.value));
    final l = of('list').toList()..sort((a, b) => (b.$2['at'] as int) - (a.$2['at'] as int));
    list = [for (final (id, _) in l) id[0]];
    _listed.addAll({for (final (id, v) in l) id[0]: v['at']});
    folders = [for (final (id, v) in of('folder')) Folder(id[0], v['name'], [...v['keys'] as List], v['at'])]..sort((a, b) => a.id.compareTo(b.id));
    hist = [for (final (id, v) in of('hist')) Watch(id[0], int.parse(id[1]), (v['p'] as num).toDouble(), DateTime.fromMillisecondsSinceEpoch(v['at']))]..sort((a, b) => b.at.compareTo(a.at));
    final local = here ?? keepHere();
    videos.clear();
    parts.clear();
    for (final (id, v) in [...of('video'), for (final e in local.entries) if (!e.key.startsWith('mine/')) (e.key.split('/'), e.value as Json)]) {
      videos[(id[0], int.parse(id[1]))] = v['src'];
      if (v['part'] != null) parts[(id[0], int.parse(id[1]))] = v['part'];
    }
    mine.clear();
    for (final (id, v) in [...of('mine'), for (final e in local.entries) if (e.key.startsWith('mine/')) (e.key.split('/').skip(1).toList(), e.value as Json)]) {
      (mine[(id[0], int.parse(id[1]))] ??= []).addAll([...v['all'] as List]);
    }
    intros.clear();
    for (final (id, v) in of('intro')) {
      intros[id[0]] = (from: (v['from'] as num).toDouble(), to: (v['to'] as num).toDouble(), sure: v['sure'] == true);
    }
    // Changed in place, as an open player holds on to its box.
    final boxes = {for (final (id, v) in of('cover')) id[0]: v};
    covers.removeWhere((k, b) => !boxes.containsKey(k) && b.changed(cover));
    boxes.forEach((k, v) {
      double n(String s) => (v[s] as num).toDouble();
      covers.putIfAbsent(k, CoverBox.new)
        ..on = v['on']
        ..w = n('w')
        ..h = n('h')
        ..y = n('y')
        ..dark = n('dark');
    });
    final s = x['set'];
    if (s == null) return;
    _newer = {...s}..removeWhere((k, _) => _fresh.containsKey(k));
    T get<T>(String k, T now) => s[k] is T ? s[k] as T : now;
    quality = get('quality', quality);
    audio = get('audio', audio);
    sub = get('sub', sub);
    subSize = get('subSize', subSize);
    subColour = get('subColour', subColour);
    dlQuality = get('dlQuality', dlQuality);
    torrents = get('torrents', torrents);
    speed = get('speed', speed);
    final so = get('sourceOrder', sourceOrder);
    sourceOrder = const {'Automatic', 'Torrents', 'Video sites'}.contains(so) ? so : 'Automatic';
    vodFirst = get('vodFirst', vodFirst);
    vodOff = [for (final x in (s['vodOff'] is List ? s['vodOff'] as List : const [])) '$x'];
    autoNext = get('autoNext', autoNext);
    skipIntros = get('skipIntros', skipIntros);
    subShade = get('subShade', subShade);
    cover = get('cover', cover);
    advancedFilters = get('advancedFilters', advancedFilters);
    wifiOnly = get('wifiOnly', wifiOnly);
    cleanUp = get('cleanUp', cleanUp);
    bangumi = get('bangumi', bangumi);
    danmu = get('danmu', danmu);
    danmuSize = get('danmuSize', danmuSize);
    danmuOpacity = get('danmuOpacity', danmuOpacity);
    recent = [...?s['recent'] as List?];
  });

  /// My List in parts, oldest first.
  List<Folder> folders = [];
  Folder? folder(String id) => folders.where((d) => d.id == id).firstOrNull;
  List<String> inFolder(Folder d) => [for (final k in list) if (d.keys.contains(k)) k];

  /// Changes the folder with this [id], or makes one when there is none. Returns its id.
  /// shortcut: when two devices change one folder while offline, the later one wins as a whole.
  String putFolder(String? id, String name, Iterable<String> keys) {
    final now = DateTime.now().millisecondsSinceEpoch, d = Folder(id ?? '$now', name, [...keys], now);
    update(() => folders = [...folders.where((x) => x.id != d.id), d]..sort((a, b) => a.id.compareTo(b.id)));
    return d.id;
  }

  void dropFolder(String id) => update(() => folders = folders.where((d) => d.id != id).toList());

  bool saved(String k) => list.contains(k);
  void toggleSaved(String k) {
    final add = !saved(k);
    update(() {
      if (add) _listed[k] = DateTime.now().millisecondsSinceEpoch;
      list = add ? [k, ...list] : list.where((x) => x != k).toList();
    });
    // Taken out and put back: it returns to the folder it was in.
    final was = folders.where((d) => d.keys.contains(k)).firstOrNull;
    if (add) {
      toast.value = was == null ? Toast('Added to My List. Choose a folder?', null, k) : Toast(tx('Added to ${was.name}', '已加入 ${was.name}'));
    } else if (toast.value?.file == k) {
      toast.value = null;
    }
  }

  bool inAnyFolder(String k) => folders.any((d) => d.keys.contains(k));

  /// Adds to a folder, and says so with a way back.
  void addToFolder(Folder d, Iterable<String> keys) {
    final add = [for (final x in keys) if (!d.keys.contains(x)) x];
    if (add.isEmpty) return say(tx('Already in ${d.name}', '已在 ${d.name} 中'));
    putFolder(d.id, d.name, [...d.keys, ...add]);
    say(add.length == 1 ? tx('Added to ${d.name}', '已加入 ${d.name}') : tx('Added ${add.length} to ${d.name}', '已将 ${add.length} 项加入 ${d.name}'), () {
      final now = folder(d.id);
      if (now != null) putFolder(now.id, now.name, now.keys.where((x) => !add.contains(x)));
    });
  }

  void say(String text, [VoidCallback? undo, String does = 'Undo']) => toast.value = Toast(text, undo, null, does);

  void leaveParty() {
    room.close();
    if (party != null) update(() => party = null);
  }

  /// Stops every running timer.
  void halt() {
    room.close();
    api.halt();
    dl.stop();
  }
}

final app = AppState();
