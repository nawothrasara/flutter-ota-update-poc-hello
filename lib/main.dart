import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

import 'apk_updater.dart';
import 'camera_page.dart';
import 'windows_updater.dart';

void main() => runApp(const MainApp());

class MainApp extends StatelessWidget {
  const MainApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(home: HomePage());
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _updater = ShorebirdUpdater();
  String _version = '';

  @override
  void initState() {
    super.initState();
    _loadVersion();
    _checkUpdate();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) setState(() => _version = info.version);
    } catch (e) {
      debugPrint('Version read failed: $e');
    }
  }

  Future<void> _checkUpdate() async {
    if (!_updater.isAvailable) return; // flutter run walin wada na

    // 1. Aluth APK ekak thiyenawada (native wenaskam)
    if (await checkApkUpdate(context)) return;
    if (!mounted || await checkWindowsUpdate(context)) return;

    // 2. Nathnam Shorebird patch ekak thiyenawada (Dart wenaskam)
    try {
      var status = await _updater.checkForUpdate();
      if (status == UpdateStatus.outdated) {
        await _updater.update();
        status = await _updater.checkForUpdate();
      }
      if (status == UpdateStatus.restartRequired && mounted) _showMessage();
    } catch (e) {
      debugPrint('Update check failed: $e');
    }
  }

  void _showMessage() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Aluth update ekak thiyenawa'),
        content: const Text('App eka wahala aye open karanna.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Passe'),
          ),
          FilledButton(
            onPressed: () => exit(0),
            child: const Text('Dan wahanna'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (Platform.isWindows) return CameraPage(version: _version);

    return Scaffold(
      backgroundColor: Colors.green,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.check_circle, size: 120, color: Colors.white),
            const Text(
              'Hello Rasara',
              style: TextStyle(fontSize: 28, color: Colors.white),
            ),
            Text(
              _version.isEmpty ? '' : 'Version $_version',
              style: const TextStyle(fontSize: 20, color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}
