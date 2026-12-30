import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Line icons from the design canvas, on a 24 px grid.
const _paths = <String, String>{
  'play':
      '<path d="M7 4.5v15l12-7.5z" fill="currentColor" stroke="none"/>',
  'plus':
      '<path d="M12 5v14M5 12h14"/>',
  'check':
      '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
  'search':
      '<circle cx="11" cy="11" r="6.5"/><path d="M16 16l4.5 4.5"/>',
  'home':
      '<path d="M4 11l8-7 8 7v9h-5.5v-6h-5v6H4z"/>',
  'film':
      '<rect x="3.5" y="5" width="17" height="14" rx="2.5"/><path d="M8 5v14M16 5v14M3.5 12h17"/>',
  'tv':
      '<rect x="3" y="5" width="18" height="12" rx="2.5"/><path d="M8 20.5h8"/>',
  'star':
      '<path d="M12 4l2.4 5.2 5.6.7-4.1 3.9 1 5.6L12 16.700l-4.900 2.700 1-5.600L4 9.900l5.600-.7z"/>',
  'list':
      '<path d="M5 6h14M5 12h14M5 18h9"/>',
  'folder':
      '<path d="M3.500 7.500a2 2 0 012-2h4l2 2.500h7a2 2 0 012 2v7a2 2 0 01-2 2h-13a2 2 0 01-2-2z"/>',
  'down':
      '<path d="M12 4v11M7.500 11l4.500 4.500 4.500-4.500M5 20h14"/>',
  'clock':
      '<circle cx="12" cy="12" r="8"/><path d="M12 7.500V12l3 2"/>',
  'people':
      '<circle cx="9" cy="8.500" r="3.500"/><path d="M2.500 19.500c.5-4 3-6 6.500-6s6 2 6.500 6M16 5.500a3.300 3.300 0 010 6.200M18 14c2 .8 3.200 2.600 3.500 5.500"/>',
  'chev':
      '<path d="M7 10l5 5 5-5"/>',
  'back':
      '<path d="M14.500 5.500L8 12l6.500 6.500"/>',
  'next':
      '<path d="M9.500 5.500L16 12l-6.500 6.500"/>',
  'lib':
      '<rect x="4" y="4" width="7" height="16" rx="1.500"/><path d="M14.500 5l4.500 14.500"/>',
  'more':
      '<circle cx="5" cy="12" r="1.600" fill="currentColor"/><circle cx="12" cy="12" r="1.600" fill="currentColor"/><circle cx="19" cy="12" r="1.600" fill="currentColor"/>',
  'eps':
      '<rect x="3.500" y="9" width="17" height="11.500" rx="2.500"/><path d="M6 5.800h12M8.500 2.800h7"/><path d="M10.300 12.200v5l4.200-2.500z" fill="currentColor" stroke="none"/>',
  'pause':
      '<path d="M7 5h3.600v14H7zM13.400 5H17v14h-3.600z" fill="currentColor" stroke="none"/>',
  'b10':
      '<path d="M5.200 7.500A8.500 8.500 0 1 1 3.500 12.600M5 3.500v4.200h4.200"/><text x="12.200" y="15.300" text-anchor="middle" font-size="7.400" font-weight="700" fill="currentColor" stroke="none">10</text>',
  'f10':
      '<path d="M18.800 7.500A8.500 8.500 0 1 0 20.500 12.600M19 3.500v4.200h-4.200"/><text x="11.800" y="15.300" text-anchor="middle" font-size="7.400" font-weight="700" fill="currentColor" stroke="none">10</text>',
  'vol':
      '<path d="M4 9.500v5h3.500L12 18.500v-13L7.500 9.500zM15.500 9.200a4 4 0 010 5.600M18 6.500a7.800 7.800 0 010 11"/>',
  'mute':
      '<path d="M4 9.500v5h3.500L12 18.500v-13L7.500 9.500zM16 9.800l4.500 4.500M20.500 9.800L16 14.300"/>',
  'cc':
      '<rect x="3" y="5" width="18" height="14" rx="3"/><path d="M6.500 12h4M13.500 12h4M6.500 15.500h7M16.500 15.500h1"/>',
  'tune':
      '<path d="M4 8h8M18 8h2M4 16h2M12 16h8"/><circle cx="15" cy="8" r="2.500"/><circle cx="9" cy="16" r="2.500"/>',
  'src':
      '<path d="M12 3.800l8.500 4.400-8.500 4.400-8.500-4.400zM3.500 12.200l8.500 4.400 8.500-4.400M3.500 16.200l8.500 4.400 8.500-4.400"/>',
  'full':
      '<path d="M4 9V4.500h4.500M20 9V4.500h-4.500M4 15v4.500h4.500M20 15v4.500h-4.500"/>',
  'trailer':
      '<rect x="3" y="5" width="18" height="14" rx="3"/><path d="M10.500 9.200v5.600l4.500-2.800z" fill="currentColor"/>',
  'skip':
      '<path d="M6 5v14l10-7z" fill="currentColor"/><path d="M18.500 5v14"/>',
  'out':
      '<path d="M18 5v14M4 12h10M10 8l4 4-4 4"/>',
  'trim':
      '<path d="M8 4H5v16h3M16 4h3v16h-3M12 8v8"/>',
  'send':
      '<path d="M12 19V5M6 11l6-6 6 6"/>',
  'x':
      '<path d="M6 6l12 12M18 6L6 18"/>',
  'minus':
      '<path d="M5 12h14"/>',
  'alert':
      '<circle cx="12" cy="12" r="8.500"/><path d="M12 7.500v5M12 16v.2"/>',
  'trash':
      '<path d="M5 7h14M9.500 7V4.500h5V7M7 7l.8 12.500h8.400L17 7M10.500 10.500v5.500M13.500 10.500v5.500"/>',
  'redo':
      '<path d="M19 12a7 7 0 11-2.200-5.100M19 3.500V8h-4.500"/>',
  'rows':
      '<path d="M9.500 6h10.500M9.500 12h10.500M9.500 18h10.500M4.500 6h.01M4.500 12h.01M4.500 18h.01"/>',
  'tiles':
      '<rect x="4" y="4" width="6.500" height="6.500" rx="1.500"/><rect x="13.500" y="4" width="6.500" height="6.500" rx="1.500"/><rect x="4" y="13.500" width="6.500" height="6.500" rx="1.500"/><rect x="13.500" y="13.500" width="6.500" height="6.500" rx="1.500"/>',
  'tick':
      '<path d="M6 12.500l4 4 8-9"/>',
  'link':
      '<path d="M10 14a4 4 0 005.700 0l3-3a4 4 0 00-5.700-5.700l-1 1M14 10a4 4 0 00-5.700 0l-3 3a4 4 0 005.700 5.700l1-1"/>',
  'warn':
      '<circle cx="12" cy="12" r="8.500"/><path d="M12 7.800v5M12 16.200h.01"/>',
  'mail':
      '<rect x="3.500" y="5.500" width="17" height="13" rx="2.500"/><path d="M4.500 7.500l7.500 6 7.500-6"/>',
};

class Ic extends StatelessWidget {
  const Ic(this.name, {super.key, this.size = 20, this.stroke = 1.8, this.color});
  final String name;
  final double size, stroke;
  final Color? color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SvgPicture.string(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" '
      'stroke-width="$stroke" stroke-linecap="round" stroke-linejoin="round">${_paths[name]!}</svg>',
      width: size,
      height: size,
      theme: SvgTheme(currentColor: color ?? DefaultTextStyle.of(context).style.color ?? const Color(0xffffffff)),
    ),
  );
}

/// Google's own mark, in its own colours.
Widget googleMark() => SvgPicture.string(
  '''<svg width="19" height="19" viewBox="0 0 18 18"><path fill="#4285F4" d="M17.640 9.200c0-.637-.057-1.251-.164-1.840H9v3.481h4.844c-.209 1.125-.843 2.078-1.796 2.717v2.258h2.908c1.702-1.567 2.684-3.874 2.684-6.615z"/><path fill="#34A853" d="M9 18c2.430 0 4.467-.806 5.956-2.180l-2.908-2.259c-.806.54-1.837.86-3.048.86-2.344 0-4.328-1.584-5.036-3.711H.957v2.332A8.997 8.997 0 009 18z"/><path fill="#FBBC05" d="M3.964 10.710A5.410 5.410 0 013.682 9c0-.593.102-1.170.282-1.710V4.958H.957A8.996 8.996 0 000 9c0 1.452.348 2.827.957 4.042z"/><path fill="#EA4335" d="M9 3.580c1.321 0 2.508.454 3.440 1.345l2.582-2.580C13.463.891 11.426 0 9 0A8.997 8.997 0 00.957 4.958L3.964 7.290C4.672 5.163 6.656 3.580 9 3.580z"/></svg>''',
  width: 19,
  height: 19,
);
