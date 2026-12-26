import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'notifications_service.dart';
import 'storage_service.dart';

class HyperIsland {
  static const channel = MethodChannel('it.brusegan.bussola/island');
  static bool get android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> tripSupported() async {
    if (!android) return false;
    try {
      return await channel.invokeMethod<bool>('tripSupported') == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> enabled() =>
      Storage.getString('island_enabled').then((v) => v != 'off');
  static Future<void> prepare() async {
    if (!await enabled()) return;
    if (!android) return;
    try {
      if (await channel.invokeMethod<bool>('supported') == true) {
        await NotificationsService.requestNotificationPermission();
      }
    } on PlatformException catch (_) {
    } on MissingPluginException catch (_) {}
  }

  static String payload(
    String title,
    String body,
    String compact,
    int sequence,
  ) {
    const pic = {'type': 1, 'pic': 'miui.focus.pic_transit'};
    return jsonEncode({
      'param_v2': {
        'protocol': 1,
        'business': 'bus',
        'updatable': true,
        'sequence': sequence,
        'filterWhenNoPermission': false,
        'enableFloat': false,
        'islandFirstFloat': false,
        'ticker': compact,
        'tickerPic': pic['pic'],
        'baseInfo': {
          'type': 2,
          'picFunction': pic['pic'],
          'title': title,
          'content': body,
        },
        'param_island': {
          'islandProperty': 2,
          'bigIslandArea': {
            'imageTextInfoLeft': {
              'type': 1,
              'picInfo': {'type': 1, 'pic': 'miui.focus.pic_line'},
              'textInfo': {'title': ''},
            },
            'imageTextInfoRight': {
              'type': 2,
              'textInfo': {'title': compact.split(' · ').last},
            },
          },
          'smallIslandArea': {'picInfo': pic},
        },
      },
    });
  }

  static Future<void> send([Map<String, Object>? state]) async {
    if (!android) return;
    try {
      if (state != null && !await enabled()) return;
      await channel.invokeMethod<void>(
        state == null ? 'cancel' : 'show',
        state,
      );
    } on PlatformException catch (_) {
    } on MissingPluginException catch (_) {}
  }
}
