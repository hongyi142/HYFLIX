/// What trailer_device.dart does, in a browser.
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:flutter/widgets.dart';
import 'package:web/web.dart';

class TrailerView extends StatefulWidget {
  const TrailerView(this.query, this.say, {super.key});
  final String query;
  final void Function(String) say;
  @override
  State<TrailerView> createState() => _TrailerViewState();
}

class _TrailerViewState extends State<TrailerView> {
  HTMLIFrameElement? _frame;
  late final JSFunction _hear = ((MessageEvent e) {
    if (e.source != _frame?.contentWindow || !e.data.isA<JSObject>()) return;
    final x = (e.data as JSObject).getProperty<JSAny?>('trailer'.toJS);
    if (mounted && x.isA<JSString>()) widget.say((x as JSString).toDart);
  }).toJS;

  @override
  void initState() {
    super.initState();
    window.addEventListener('message', _hear);
  }

  @override
  void dispose() {
    window.removeEventListener('message', _hear);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    tagName: 'iframe',
    onElementCreated: (x) {
      _frame = (x as HTMLIFrameElement)
        ..src = Uri.parse(document.baseURI).resolve('trailer.html?${widget.query}').toString()
        ..allow = 'autoplay; fullscreen; encrypted-media; picture-in-picture'
        ..allowFullscreen = true;
      // The page leaves presses on other views to the app, see index.html.
      _frame!.style
        ..border = '0'
        ..width = '100%'
        ..height = '100%'
        ..setProperty('pointer-events', 'auto', 'important');
    },
  );
}
