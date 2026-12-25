import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';

const _base =
    'https://github.com/nawothrasara/hello-updates/releases/latest/download';

Future<Map<String, dynamic>> _fetchLatest() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final request = await client.getUrl(Uri.parse('$_base/version.json'));
    final response = await request.close();
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}');
    }
    final body = await response.transform(utf8.decoder).join();
    return jsonDecode(body) as Map<String, dynamic>;
  } finally {
    client.close();
  }
}

/// Aluth APK ekak thiyenawa nam message eka pennala true denawa.
Future<bool> checkApkUpdate(BuildContext context) async {
  if (!Platform.isAndroid) return false;
  try {
    final info = await PackageInfo.fromPlatform();
    final latest = await _fetchLatest();
    if ((latest['build'] as int) <= int.parse(info.buildNumber)) return false;
    if (!context.mounted) return false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ApkDialog(
        version: latest['version'] as String,
        sha256: latest['sha256'] as String,
      ),
    );
    return true;
  } catch (e) {
    debugPrint('APK check failed: $e');
    return false;
  }
}

class _ApkDialog extends StatefulWidget {
  const _ApkDialog({required this.version, required this.sha256});

  final String version;
  final String sha256;

  @override
  State<_ApkDialog> createState() => _ApkDialogState();
}

class _ApkDialogState extends State<_ApkDialog> {
  bool _busy = false;
  String _text = 'Aluth version eka install karannada?';

  void _finish(String text) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _text = text;
    });
  }

  void _start() {
    setState(() {
      _busy = true;
      _text = 'Download wenawa...';
    });
    OtaUpdate()
        .execute(
          '$_base/app-release.apk',
          destinationFilename: 'update.apk',
          sha256checksum: widget.sha256,
        )
        .listen((event) {
          if (!mounted) return;
          if (event.status == OtaStatus.DOWNLOADING) {
            setState(() => _text = 'Download wenawa... ${event.value}%');
          } else if (event.status == OtaStatus.INSTALLING) {
            _finish('Android screen eke Update obanna.');
          } else {
            _finish('Update eka bari una (${event.status.name}).');
          }
        }, onError: (Object _) => _finish('Update eka bari una.'));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text('Version ${widget.version}'),
        content: Text(_text),
        actions: _busy
            ? null
            : [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Passe'),
                ),
                FilledButton(onPressed: _start, child: const Text('Update')),
              ],
      ),
    );
  }
}
