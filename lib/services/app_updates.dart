import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'hyper_island.dart';

class AndroidRelease {
  final int code;
  final String name;
  final bool manual;
  final Uri? apk;
  const AndroidRelease(this.code, this.name, this.manual, this.apk);

  // Publish version_code and manual_migration_needed in the GitHub release notes.
  static AndroidRelease? parse(Map row) {
    if (row['draft'] == true || row['prerelease'] == true) return null;
    final body = row['body']?.toString() ?? '';
    final tag = row['tag_name']?.toString() ?? '';
    final code = int.tryParse(
      RegExp(r'version_code\s*[:=]\s*(\d+)').firstMatch(body)?.group(1) ??
          tag.split('+').last,
    );
    if (code == null) return null;
    final manual = RegExp(
      r'manual_migration_needed\s*[:=]\s*true',
      caseSensitive: false,
    ).hasMatch(body);
    Uri? apk;
    for (final asset in row['assets'] ?? []) {
      final uri = Uri.tryParse('${asset['browser_download_url']}');
      if (uri != null &&
          uri.scheme == 'https' &&
          uri.host == 'github.com' &&
          uri.path.startsWith(
            '/samuele-brusegan/bussola-flutter/releases/download/',
          ) &&
          uri.path.endsWith('.apk')) {
        apk = uri;
        if (uri.path.endsWith('/bussola.apk')) break;
      }
    }
    return AndroidRelease(code, tag, manual, apk);
  }
}

class AndroidUpdatePlan {
  final int code;
  final String version;
  final bool manual;
  final Uri? apk;
  const AndroidUpdatePlan(this.code, this.version, this.manual, this.apk);

  static AndroidUpdatePlan? select(
    List<AndroidRelease> releases,
    int installed,
    int? play,
  ) {
    final candidates =
        releases
            .where(
              (r) => r.code > installed && (play == null || r.code <= play),
            )
            .toList()
          ..sort((a, b) => b.code.compareTo(a.code));
    if (play == null && candidates.isEmpty) return null;
    if (play != null && play <= installed) return null;
    final target = play ?? candidates.first.code;
    final latest = candidates.firstOrNull;
    return AndroidUpdatePlan(
      target,
      latest?.code == target ? latest!.name : 'build $target',
      candidates.any((r) => r.manual),
      latest?.apk,
    );
  }
}

class AppUpdates {
  static bool busy = false;
  static const repo = 'samuele-brusegan/bussola-flutter';
  static Future<void> check(
    BuildContext context, {
    bool explicit = false,
  }) async {
    if (busy || !HyperIsland.android) return;
    busy = true;
    final it = Localizations.localeOf(context).languageCode == 'it';
    void message(String text) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(text)));
      }
    }

    try {
      final info = await PackageInfo.fromPlatform();
      final installed = int.parse(info.buildNumber);
      final play = await HyperIsland.channel
          .invokeMethod<int>('playCheck')
          .timeout(const Duration(seconds: 10));
      if (play == 0) {
        if (explicit) message(it ? 'App aggiornata' : 'Up to date');
        return;
      }
      final response = await http
          .get(Uri.https('api.github.com', '/repos/$repo/releases'))
          .timeout(const Duration(seconds: 10));
      final releases = response.statusCode == 200
          ? (jsonDecode(response.body) as List)
                .whereType<Map>()
                .map(AndroidRelease.parse)
                .whereType<AndroidRelease>()
                .toList()
          : <AndroidRelease>[];
      final plan = AndroidUpdatePlan.select(
        releases,
        installed,
        play == 0 ? null : play,
      );
      if (plan == null) {
        if (response.statusCode != 200) throw StateError('release feed');
        if (explicit) {
          message(
            it ? 'Nessun aggiornamento disponibile' : 'No updates available',
          );
        }
        return;
      }
      final manual = plan.manual;
      final version = plan.version;
      if (!context.mounted) return;
      final accept = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(it ? 'Aggiornamento disponibile' : 'Update available'),
          content: Text(
            'Bussolà $version\n\n${manual
                ? (it ? "Questa versione richiede una migrazione manuale. Scarica l’APK e segui le istruzioni della release." : "Manual migration required. Download the APK and follow the release instructions.")
                : play != null
                ? (it ? "Vuoi aggiornare con Google Play?" : "Update with Google Play?")
                : (it ? "Scarica l’APK e conferma l’installazione su Android." : "Download the APK and confirm installation on Android.")}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(it ? 'Più tardi' : 'Later'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(
                manual || play == null
                    ? (it ? 'Scarica APK' : 'Download APK')
                    : (it ? 'Aggiorna' : 'Update'),
              ),
            ),
          ],
        ),
      );
      if (accept != true) return;
      if (play != null &&
          !manual &&
          response.statusCode == 200 &&
          await HyperIsland.channel.invokeMethod<bool>('playInstall', {
                'code': plan.code,
              }) ==
              true) {
        return;
      }
      final url = play != null && !manual
          ? Uri.https('play.google.com', '/store/apps/details', {
              'id': info.packageName,
            })
          : plan.apk ?? Uri.https('github.com', '/$repo/releases');
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw StateError('open');
      }
    } catch (_) {
      if (explicit) {
        message(
          it
              ? 'Verifica non riuscita. Riprova.'
              : 'Update check failed. Try again.',
        );
      }
    } finally {
      busy = false;
    }
  }
}
