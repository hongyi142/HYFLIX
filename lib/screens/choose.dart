import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Title;
import '../data.dart';
import '../fetch.dart';
import '../state.dart';
import '../ui.dart';

/// Asks for the file, link or torrent behind a movie or episode.
class ChooseVideo extends StatefulWidget {
  const ChooseVideo(this.ep, this.onPick, {super.key, this.small = false, this.download = false, this.many = 1, this.first = ''});

  /// How many episodes need a video, and the name of the first.
  final int ep, many;
  final String first;
  final ValueChanged<String> onPick;

  /// Files already on this device need no download, so then it only takes links and torrents.
  final bool small, download;
  @override
  State<ChooseVideo> createState() => _ChooseVideoState();
}

class _ChooseVideoState extends State<ChooseVideo> {
  final link = TextEditingController();
  String linkErr = '', fileErr = '';

  @override
  void dispose() {
    link.dispose();
    super.dispose();
  }

  Future<void> pickFile() async {
    final f = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(label: tr('Videos'), extensions: [if (!widget.download) ...videoEnds, if (!kIsWeb) 'torrent'], mimeTypes: [if (!widget.download) 'video/*', if (!kIsWeb) 'application/x-bittorrent'], uniformTypeIdentifiers: [if (!widget.download) 'public.movie', 'org.bittorrent.torrent']),
      ],
    );
    if (f == null || !mounted) return;
    if (isTorrent(f.path) && app.torrents == 'Off') return setState(() => fileErr = torrentsOff);
    widget.onPick(f.path);
  }

  void openLink() {
    final x = link.text.trim(), wrong = wrongWith(x);
    wrong == null ? widget.onPick(x) : setState(() => linkErr = wrong);
  }

  @override
  Widget build(BuildContext context) => Over(
    small: widget.small,
    children: [
      Semantics(header: true, child: T(widget.many > 1 ? tx('Choose a video for ${widget.many} episodes', '为 ${widget.many} 集选择视频') : 'Choose a video for this ${widget.ep == 0 ? 'movie' : 'episode'}', z: widget.small ? 22 : 28, w: 700, ls: -.02, h: 1.2, a: TextAlign.center)),
      const SizedBox(height: 10),
      T(kIsWeb ? (app.torrents != 'Off' ? 'Play a file on this device, a direct link or a magnet link.' : 'Play a file on this device or a direct link.') : widget.many > 1 ? tx('One torrent can bring them all. A direct link brings only ${widget.first}.', '一个种子可以包含全部剧集。直接链接只能下载${widget.first}。') : widget.download ? 'Download from a direct link, a magnet link or a torrent file.' : 'Play a file on this device, a direct link, a magnet link or a torrent file.', z: 16, c: const Color(0xffd9dae0), h: 1.5, a: TextAlign.center),
      const SizedBox(height: 22),
      SizedBox(width: double.infinity, child: Btn(widget.download ? 'Choose a torrent file' : 'Choose a file', look: Look.white, onTap: pickFile)),
      if (fileErr.isNotEmpty) errorLine(fileErr),
      const SizedBox(height: 20),
      Field('Link', ctrl: link, hint: kIsWeb && app.torrents == 'Off' ? 'https://' : 'https:// / magnet:', error: linkErr.isEmpty ? null : linkErr, type: TextInputType.url, h: 48, r: 14, fs: 16, onChange: (_) => linkErr.isEmpty ? null : setState(() => linkErr = ''), onSubmit: (_) => openLink()),
      const SizedBox(height: 12),
      SizedBox(width: double.infinity, child: Btn(widget.download ? 'Download link' : 'Play link', onTap: openLink)),
    ],
  );
}

/// Asks which file in a torrent is meant.
class WhichFile extends StatelessWidget {
  const WhichFile(this.ep, this.files, this.onPick, {super.key, this.small = false});
  final int ep;
  final List<Part> files;
  final ValueChanged<String> onPick;
  final bool small;

  @override
  Widget build(BuildContext context) => Over(
    small: small,
    wide: 620,
    children: [
      Semantics(header: true, child: T(ep == 0 ? 'Which file is this movie?' : 'Which file is this episode?', z: small ? 22 : 28, w: 700, ls: -.02, h: 1.2, a: TextAlign.center)),
      const SizedBox(height: 18),
      for (final x in files)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Tap(
            r: 14,
            label: x.name,
            onTap: () => onPick(x.name),
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: BoxDecoration(color: wash(.1), borderRadius: BorderRadius.circular(14)),
              child: Row(children: [Expanded(child: T(x.name, raw: true, z: 15, w: 600, lines: 2, h: 1.35)), const SizedBox(width: 14), T('${(x.size / 1e6).round()} MB', raw: true, z: 14, c: mute)]),
            ),
          ),
        ),
    ],
  );
}

/// Dark cover with something to answer in the middle.
class Over extends StatelessWidget {
  const Over({super.key, required this.children, this.small = false, this.wide = 400});
  final List<Widget> children;
  final bool small;
  final double wide;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xcc050609),
    child: Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, small ? 70 : 20, 20, 20),
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: wide), child: Column(mainAxisSize: MainAxisSize.min, children: children)),
      ),
    ),
  );
}

/// Full page that asks what to download.
class ChooseDownload extends StatelessWidget {
  const ChooseDownload(this.k, this.ep, this.onPick, {super.key, this.many = 1});
  final String k;
  final int ep, many;
  final ValueChanged<String> onPick;
  @override
  Widget build(BuildContext context) => Screen(
    child: Stack(
      fit: StackFit.expand,
      children: [
        Art(k, still: ep == 0 ? null : episodesOf(k).elementAtOrNull(ep - 1)?.still, big: true),
        ChooseVideo(ep, download: true, many: many, first: epShort(k, ep), small: Fit(context).phone, (x) {
          Navigator.pop(context);
          onPick(x);
        }),
        Positioned(left: 20, top: Fit(context).top + 6, child: Round('back', 'Back', () => Navigator.pop(context))),
      ],
    ),
  );
}
