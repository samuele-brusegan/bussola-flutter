import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'line_browser.dart';

class MapHistory extends StatefulWidget {
  const MapHistory({super.key, required this.scope, required this.select});
  final String scope;
  final ValueChanged<String> select;
  static Future<void> remember(
    String scope,
    String value, {
    String service = 'bus',
  }) async {
    final q = value.trim();
    if (q.isEmpty || q.length > 90) return;
    final p = await SharedPreferences.getInstance();
    final key = 'map_recent_$scope';
    final items = p.getStringList(key) ?? [];
    items.removeWhere(
      (s) => s.split('|').last.toLowerCase() == q.toLowerCase(),
    );
    await p.setStringList(key, ['$service|$q', ...items.take(7)]);
  }

  @override
  State<MapHistory> createState() => _MapHistoryState();
}

class _MapHistoryState extends State<MapHistory> {
  final prefs = SharedPreferences.getInstance();
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: prefs,
    builder: (context, snapshot) {
      final items =
          snapshot.data?.getStringList('map_recent_${widget.scope}') ?? [];
      if (items.isEmpty) return const SizedBox.shrink();
      return SizedBox(
        height: 52,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (_, i) {
            final parts = items[i].split('|'), q = parts.skip(1).join('|');
            return ActionChip(
              avatar: const Icon(Icons.history, size: 16),
              label: serviceBadge(parts.first, q),
              onPressed: () => widget.select(q),
            );
          },
        ),
      );
    },
  );
}
