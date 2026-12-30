/// The page a trailer plays in, in the apps. See trailer_browser.dart for the same in a browser.
library;

import 'dart:io' show Platform;
import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

const _page = String.fromEnvironment('TRAILER_PAGE', defaultValue: 'https://hyflix.netlify.app/trailer.html');

/// Windows otherwise waits for a second press before it plays with sound, and keeps its files beside the app.
final Future<WebViewEnvironment?> _windows = !Platform.isWindows
    ? Future.value()
    : () async {
        final dir = await getApplicationSupportDirectory();
        return WebViewEnvironment.create(settings: WebViewEnvironmentSettings(userDataFolder: '${dir.path}/trailers', additionalBrowserArguments: '--autoplay-policy=no-user-gesture-required'));
      }();

class TrailerView extends StatelessWidget {
  const TrailerView(this.query, this.say, {super.key});
  final String query;
  final void Function(String) say;
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _windows,
    builder: (_, x) => x.connectionState != ConnectionState.done ? const SizedBox() : _view(x.data),
  );

  Widget _view(WebViewEnvironment? env) => InAppWebView(
    webViewEnvironment: env,
    initialUrlRequest: URLRequest(url: WebUri('$_page?$query')),
    initialSettings: InAppWebViewSettings(
      mediaPlaybackRequiresUserGesture: false,
      allowsInlineMediaPlayback: true,
      transparentBackground: true,
      supportZoom: false,
      disableContextMenu: true,
      useShouldOverrideUrlLoading: true,
    ),
    onWebViewCreated: (c) => c.addJavaScriptHandler(handlerName: 'say', callback: (x) => say('${x.firstOrNull}')),
    // Links in the player, such as YouTube's own, never take over the page.
    shouldOverrideUrlLoading: (_, a) async => a.isForMainFrame && !'${a.request.url}'.startsWith(_page) ? NavigationActionPolicy.CANCEL : NavigationActionPolicy.ALLOW,
    onReceivedError: (_, r, _) => r.isForMainFrame ?? true ? say('failed') : null,
    onReceivedHttpError: (_, r, _) => r.isForMainFrame ?? true ? say('failed') : null,
  );
}
