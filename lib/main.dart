import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

import 'apk_updater.dart';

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

  @override
  void initState() {
    super.initState();
    _checkUpdate();
  }

  Future<void> _checkUpdate() async {
    if (!_updater.isAvailable) return; // flutter run walin wada na

    // 1. Aluth APK ekak thiyenawada (native wenaskam)
    if (await checkApkUpdate(context)) return;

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
    return const Scaffold(
      backgroundColor: Colors.green,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle, size: 120, color: Colors.white),
            Text(
              'APK update eka weda!',
              style: TextStyle(fontSize: 28, color: Colors.white),
            ),
            Text(
              'Version 0.1.2',
              style: TextStyle(fontSize: 20, color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}
