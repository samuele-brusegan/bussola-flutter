import 'package:flutter/material.dart';

import '../l10n/l10n_ext.dart';

import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_theme.dart';

/// Green circular FAB (52px) that opens a dialog with a QR code for the
/// given URL — equivalent of the web app's `.qr-fab` + qrcode-generator.
class QrFab extends StatelessWidget {
  /// Page path on the web app (e.g. `/aut/stops/stop?id=1&name=X`).
  /// Defaults to `/`.
  final String url;

  const QrFab({super.key, this.url = '/'});

  @override
  Widget build(BuildContext context) {
    return FloatingActionButton(
      heroTag: 'qr-fab-$url',
      onPressed: () => showQrDialog(context, url),
      backgroundColor: context.greenDark,
      shape: const CircleBorder(),
      child: const Icon(Icons.share_outlined, color: Colors.white),
    );
  }
}

/// Public links are independent of the configured API server.
String webUrlFor(String path) {
  const base = 'https://bussola.brusegan.it';
  if (path.startsWith('http')) return path;
  return '$base${path.startsWith('/') ? path : '/$path'}';
}

void showQrDialog(BuildContext context, String url) {
  final fullUrl = webUrlFor(url);
  showDialog(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: ctx.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                ctx.l10n.qrOpenOnWeb,
                style: TextStyle(
                  color: ctx.ink,
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 16),
              Container(
                color: Colors.white,
                padding: const EdgeInsets.all(12),
                child: QrImageView(data: fullUrl, size: 200),
              ),
              const SizedBox(height: 12),
              SelectableText(
                fullUrl,
                textAlign: TextAlign.center,
                style: TextStyle(color: ctx.muted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () {
                  final box = ctx.findRenderObject()! as RenderBox;
                  SharePlus.instance.share(
                    ShareParams(
                      text: fullUrl,
                      sharePositionOrigin:
                          box.localToGlobal(Offset.zero) & box.size,
                    ),
                  );
                },
                icon: const Icon(Icons.share_outlined),
                label: Text(ctx.l10n.shareApp),
              ),
              TextButton.icon(
                onPressed: () => launchUrl(
                  Uri.parse(fullUrl),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.open_in_browser),
                label: Text(ctx.l10n.browserOpen),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: fullUrl));
                  ScaffoldMessenger.of(
                    ctx,
                  ).showSnackBar(SnackBar(content: Text(ctx.l10n.linkCopied)));
                },
                icon: const Icon(Icons.copy, size: 18),
                label: Text(ctx.l10n.copyLink),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
