import 'package:flutter/material.dart';

// Offline fallback from Bussolà /api/line-colors. Live colours take priority.
const _catalog = {
  'bus|11': (Color(0xff5B5B5B), Color(0xffFFFFFF)),
  'bus|A': (Color(0xffEF7F1A), Color(0xffFFFFFF)),
  'bus|B': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|C': (Color(0xff00A0E3), Color(0xffFFFFFF)),
  'bus|N': (Color(0xff000000), Color(0xffFFFFFF)),
  'bus|V': (Color(0xff4D897C), Color(0xffFFFFFF)),
  'bus|10E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|11E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|12E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|14E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|16E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|17E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|2E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|3E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|4E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|5E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|6E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|7E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|8E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|8AE': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|9E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|53E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|54E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|55E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|55SE': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|56E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|57E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|58E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|58RE': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|59E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|60E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|66E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|67E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|67RE': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|72E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|73E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|81E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|82E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|83E': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|10': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|12L': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|13': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|15': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|19': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|2': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|20': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|21': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|24': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|3': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|31': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|32': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|4': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|44': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|5': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|53': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|6': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|66': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|7': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|7L': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|8/': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|80': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|81F': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|84': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|86': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|N1': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|N2': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|GSB': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|GSG': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|4L': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|T1': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|45': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|16': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|45H': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|6L': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|24H': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|34H': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|33H': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|4DE': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|7DE': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|T2': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|47H': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|43': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|54RE': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|31H': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|32H': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|HE': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|48H': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|10S': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|18': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|OMN1': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|OMN2': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|OMN3': (Color(0xff393185), Color(0xffFFFFFF)),
  'bus|PK1': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|PM': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|9S': (Color(0xffE31E24), Color(0xffFFFFFF)),
  'bus|15E': (Color(0xff393185), Color(0xffFFFFFF)),
  'navigation|1': (Color(0xffFFFFFF), Color(0xff000000)),
  'navigation|11': (Color(0xffF7ACBC), Color(0xff000000)),
  'navigation|13': (Color(0xff57419A), Color(0xffFFFFFF)),
  'navigation|15': (Color(0xffDD7127), Color(0xffD9D535)),
  'navigation|17': (Color(0xff82868C), Color(0xffFFFFFF)),
  'navigation|20': (Color(0xffC7AAD1), Color(0xff000000)),
  'navigation|4.1': (Color(0xffB43B96), Color(0xffFFFFFF)),
  'navigation|4.2': (Color(0xffB43B96), Color(0xffFFFFFF)),
  'navigation|5.1': (Color(0xff8FD2BF), Color(0xff000000)),
  'navigation|5.2': (Color(0xff8FD2BF), Color(0xff000000)),
  'navigation|6': (Color(0xff006BB7), Color(0xffFFFFFF)),
  'navigation|3': (Color(0xffF9A262), Color(0xff000000)),
  'navigation|N': (Color(0xff25408D), Color(0xffFFFFFF)),
  'navigation|NLN': (Color(0xff25408D), Color(0xffFFFFFF)),
  'navigation|NMU': (Color(0xff25408D), Color(0xffFFFFFF)),
  'navigation|9': (Color(0xff948F03), Color(0xffFFFFFF)),
  'navigation|22': (Color(0xffC4C130), Color(0xff00646A)),
  'navigation|14': (Color(0xffF37736), Color(0xff000000)),
  'navigation|2': (Color(0xffFF0000), Color(0xffFFFFFF)),
  'navigation|10': (Color(0xff4DC8E9), Color(0xff000000)),
  'navigation|12': (Color(0xffDAD635), Color(0xff000000)),
  'navigation|2/': (Color(0xffFF0000), Color(0xffFFFFFF)),
};

String lineKey(String service, String line) {
  final mode = service == 'navigation' || service == 'water'
      ? 'navigation'
      : 'bus';
  final name = line.trim().replaceFirst(
    RegExp(r'_(UN|EN|US|UM|UL|ES)$', caseSensitive: false),
    '',
  );
  return '$mode|$name';
}

(Color, Color)? catalogBadge(String service, String line) =>
    _catalog[lineKey(service, line)];

/// Same palette and UTF-16 hash as liveBusMap.js getColor.
Color busMapColor(String name) {
  const palette = [
    0x009E61,
    0x0152BB,
    0xE30613,
    0xFF9800,
    0x800080,
    0x00838F,
    0xC62828,
    0x1565C0,
    0x2E7D32,
    0xEF6C00,
    0x6A1B9A,
    0x00695C,
    0xAD1457,
    0x283593,
  ];
  var h = 0;
  for (final unit in name.codeUnits) {
    h = unit + (h << 5).toSigned(32) - h;
  }
  return Color(0xff000000 | palette[h.abs() % palette.length]);
}

Color lineInk(Color color) {
  final l = color.computeLuminance() + 0.05;
  return 1.05 / l >= l / 0.05 ? Colors.white : Colors.black;
}
