import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

const _base =
    'https://github.com/nawothrasara/hello-updates-windows/releases/latest/download';
const _setupName = 'hello-setup.exe';
const _timeout = Duration(seconds: 30);

typedef _Release = ({int build, String version, String sha256});

Future<HttpClientResponse> _get(HttpClient client, String file) async {
  final request = await client.getUrl(Uri.parse('$_base/$file'));
  final response = await request.close().timeout(_timeout);
  if (response.statusCode != HttpStatus.ok) {
    throw HttpException('HTTP ${response.statusCode}');
  }
  return response;
}

Future<_Release> _fetchLatest() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final response = await _get(client, 'version.json');
    final body = await response
        .transform(utf8.decoder)
        .join()
        .timeout(_timeout);
    final json = jsonDecode(body) as Map<String, dynamic>;
    return (
      build: json['build'] as int,
      version: json['version'] as String,
      sha256: json['sha256'] as String,
    );
  } finally {
    client.close(force: true);
  }
}

/// Aluth Windows version ekak thiyenawa nam message eka pennala true denawa.
Future<bool> checkWindowsUpdate(BuildContext context) async {
  if (!Platform.isWindows) return false;
  var shown = false;
  try {
    final info = await PackageInfo.fromPlatform();
    final latest = await _fetchLatest();
    if (latest.build <= int.parse(info.buildNumber)) return false;
    if (!context.mounted) return false;
    shown = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _WindowsUpdateDialog(release: latest),
    );
  } catch (e) {
    debugPrint('Windows update check failed: $e');
  }
  return shown;
}

class _WindowsUpdateDialog extends StatefulWidget {
  const _WindowsUpdateDialog({required this.release});

  final _Release release;

  @override
  State<_WindowsUpdateDialog> createState() => _WindowsUpdateDialogState();
}

class _WindowsUpdateDialogState extends State<_WindowsUpdateDialog> {
  bool _busy = false;
  int? _percent;
  String _text = 'Aluth version eka install karannada?';

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _percent = null;
      _text = 'Download wenawa...';
    });

    Directory? folder;
    try {
      folder = await Directory.systemTemp.createTemp('hello_update_');
      final setup = File('${folder.path}\\$_setupName');
      await _download(setup);

      final hash = await sha256.bind(setup.openRead()).first;
      if (hash.toString() != widget.release.sha256.trim().toLowerCase()) {
        throw const FormatException('SHA-256 does not match');
      }

      await Process.start(setup.path, const [
        '/SILENT',
      ], mode: ProcessStartMode.detached);
      exit(0); // Installer eka files maru karala app eka aye open karanawa.
    } catch (e) {
      debugPrint('Windows update failed: $e');
      try {
        await folder?.delete(recursive: true);
      } catch (_) {
        // Temp folder ekak witharai, delete nowunata awulak na.
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _text = 'Update eka bari una. Internet eka balala aye try karanna.';
      });
    }
  }

  Future<void> _download(File target) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final response = await _get(client, _setupName);
      final total = response.contentLength;
      var received = 0;
      // The timeout only fires when no data arrives, not on slow downloads.
      final chunks = response.timeout(_timeout).map((chunk) {
        received += chunk.length;
        if (total > 0) _showPercent(received * 100 ~/ total);
        return chunk;
      });
      await chunks.pipe(target.openWrite());
    } finally {
      client.close(force: true);
    }
  }

  void _showPercent(int percent) {
    if (!mounted || percent == _percent) return;
    setState(() {
      _percent = percent;
      _text = 'Download wenawa... $percent%';
    });
  }

  @override
  Widget build(BuildContext context) {
    final percent = _percent;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text('Version ${widget.release.version}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_text),
            if (_busy) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(
                value: percent == null ? null : percent / 100,
              ),
            ],
          ],
        ),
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
