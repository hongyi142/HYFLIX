import 'dart:async';
import 'dart:ui' show AppExitResponse;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';
import 'account.dart';
import 'save.dart';
import 'screens/auth.dart';
import 'screens/player.dart';
import 'screens/title.dart';
import 'screens/update.dart';
import 'shell.dart';
import 'splash.dart';
import 'state.dart';
import 'remote.dart';
import 'playback_resources.dart';
import 'ui.dart';
import 'update.dart';
import 'web/device.dart' if (dart.library.js_interop) 'web/browser.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await findTv();
  await configurePlayback(desktop: isDesktopOs, tv: isTv);
  if (isDesktopOs && !kIsWeb) {
    await windowManager.ensureInitialized();
    await windowManager.setMinimumSize(const Size(400, 640));
    await windowManager.setTitle('HYFLIX');
  }
  // Before anyone signs in, start in the device's language.
  if (WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'zh') app.language = '简体中文';
  // Other devices may have changed something while this one was away.
  AppLifecycleListener(
    onResume: () {
      saver.sync().then((_) => app.tidy()).ignore();
      updater.look();
    },
    onHide: () {
      app.keepPlace?.call();
      saver.now().ignore();
    },
    onExitRequested: () async {
      app.keepPlace?.call();
      // It is on this device already, so a slow connection doesn't hold up closing.
      await saver.now().timeout(const Duration(seconds: 2), onTimeout: () {});
      return AppExitResponse.exit;
    },
  );
  Timer.periodic(const Duration(hours: 1), (_) => app.tidy());
  runApp(Hyflix(start: account.start()));
  onRedraw(WidgetsBinding.instance.scheduleForcedFrame);
  updater.show = showUpdate;
  updater.look();
}

class Hyflix extends StatelessWidget {
  const Hyflix({super.key, this.start});

  /// Shows the logo until this is done. Without it the app is there at once.
  final Future<void>? start;

  @override
  Widget build(BuildContext context) {
    openTitle = (c, k) => Navigator.of(c).push(pageRoute(TitlePage(k)));
    openPlayer = showPlayer;
    return ValueListenableBuilder(
      valueListenable: chinese,
      builder: (_, cn, _) => MaterialApp(
      locale: cn ? const Locale('zh', 'CN') : const Locale('en'),
      supportedLocales: const [Locale('en'), Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      title: 'HYFLIX',
      navigatorKey: nav,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        fontFamily: 'Inter',
        scaffoldBackgroundColor: bg,
        colorScheme: const ColorScheme.dark(primary: white, surface: panel),
        splashFactory: NoSplash.splashFactory,
        textSelectionTheme: const TextSelectionThemeData(cursorColor: white, selectionColor: Color(0x66ffffff), selectionHandleColor: white),
        tooltipTheme: TooltipThemeData(
          waitDuration: const Duration(milliseconds: 350),
          textStyle: ts(14, w: 600),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(color: const Color(0xf01a1a1f), borderRadius: BorderRadius.circular(12), border: Border.all(color: wash(.12))),
        ),
      ),
      scrollBehavior: const _Quiet(),
      builder: (context, child) {
        final page = MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.35, // shortcut: rows and buttons have fixed heights beyond this, revisit with a large-text pass
        child: DefaultTextStyle(
          style: ts(15),
          child: ListenableBuilder(
            listenable: app,
            // The sign-in page has its own smaller sizes.
            builder: (_, inside) => Zoom(app.signedIn ? zoom : isTv ? .9 : 1, child: inside!),
            child: Remote(child: Stack(children: [child!, const ToastHost()])),
          ),
        ),
      );
        return start == null ? page : Splash(start!, child: page);
      },
      home: ListenableBuilder(listenable: app, builder: (_, _) => app.signedIn ? const Shell() : const Auth()),
      ),
    );
  }
}

/// No scrollbars over artwork.
class _Quiet extends MaterialScrollBehavior {
  const _Quiet();
  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) => child;
}

/// One short notice at a time, with Undo when there is something to undo.
class ToastHost extends StatefulWidget {
  const ToastHost({super.key});
  @override
  State<ToastHost> createState() => _ToastHostState();
}

class _ToastHostState extends State<ToastHost> with SingleTickerProviderStateMixin {
  /// Runs for as long as the notice stays up.
  late final AnimationController life;
  Toast? last;

  @override
  void initState() {
    super.initState();
    life = AnimationController(vsync: this)..addStatusListener((s) => s == AnimationStatus.completed ? app.toast.value = null : null);
    app.toast.addListener(changed);
  }

  void changed() {
    final t = app.toast.value;
    if (t != null) {
      last = t;
      life
        ..duration = Duration(milliseconds: t.file != null ? 10000 : t.undo == null ? 2600 : 8000)
        ..forward(from: 0);
    } else {
      life.stop();
    }
    setState(() {});
  }

  @override
  void dispose() {
    app.toast.removeListener(changed);
    life.dispose();
    super.dispose();
  }

  /// The folders a new title can go into. It is in My List already, so this can be ignored.
  Widget _folders(Toast t, Fit f) {
    final text = T(t.text, z: 16, w: 600);
    final row = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 8,
        children: [
          for (final d in app.folders) Btn(d.name, icon: 'folder', h: 44, onTap: () => app.addToFolder(app.folder(d.id) ?? d, [t.file!])),
          Btn(
            'New folder',
            icon: 'plus',
            h: 44,
            onTap: () {
              app.toast.value = null;
              goTo(nav.currentContext!, Section.library);
              app.newFolder.value = t.file;
            },
          ),
        ],
      ),
    );
    // Stays while the mouse is on it.
    return MouseRegion(
      onEnter: (_) => life.stop(),
      onExit: (_) => app.toast.value == t ? life.forward() : null,
      child: f.phone
          ? Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [text, row]),
            )
          : ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: Row(mainAxisSize: MainAxisSize.min, spacing: 16, children: [text, Flexible(child: row)]),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final on = app.toast.value != null, t = last, f = Fit(context);
    return Positioned(
      left: 16,
      right: 16,
      bottom: (f.desk ? 32 : 100 + f.pads.bottom) + (app.party == null ? 0 : 80),
      child: IgnorePointer(
        ignoring: !on,
        // The notice waits while a remote is in it.
        child: FocusScope(node: toastScope, canRequestFocus: on, onFocusChange: (v) => v ? life.stop() : app.toast.value != null ? life.forward() : null, child: AnimatedOpacity(
          opacity: on ? 1 : 0,
          duration: ms(context, 200),
          child: AnimatedSlide(
            offset: Offset(0, on ? 0 : .3),
            duration: ms(context, 300),
            curve: settle,
            child: Center(
              child: t == null
                  ? const SizedBox()
                  : Material(
                      type: MaterialType.transparency,
                      child: Semantics(
                        liveRegion: true,
                        child: Glass(
                          r: 27,
                          heavy: true,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 52),
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(22, 4, t.undo == null && t.file == null ? 22 : 5, 4),
                              child: t.file != null ? _folders(t, f) : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(child: T(t.text, z: 16, w: 600)),
                                  if (t.undo != null) ...[
                                    const SizedBox(width: 16),
                                    Btn(
                                      t.does,
                                      look: Look.white,
                                      h: 44,
                                      onTap: () {
                                        t.undo!();
                                        app.toast.value = null;
                                      },
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        )),
      ),
    );
  }
}
