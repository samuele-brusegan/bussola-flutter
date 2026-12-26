import 'package:flutter/material.dart';

import '../models/line_palette.dart';
import 'line_badge.dart';

int compareLines(String a, String b) {
  final parts = RegExp(r'\d+|\D+');
  final x = parts.allMatches(a.toUpperCase()).map((m) => m[0]!).toList();
  final y = parts.allMatches(b.toUpperCase()).map((m) => m[0]!).toList();
  for (var i = 0; i < x.length && i < y.length; i++) {
    final n = int.tryParse(x[i]), m = int.tryParse(y[i]);
    final order = n == null
        ? (m == null ? x[i].compareTo(y[i]) : 1)
        : (m == null ? -1 : n.compareTo(m));
    if (order != 0) return order;
  }
  return x.length.compareTo(y.length);
}

Widget serviceBadge(String service, String line) {
  final colors = catalogBadge(service, line);
  return LineBadge(
    label: line,
    color: colors?.$1,
    textColor: colors?.$2,
    large: true,
  );
}
