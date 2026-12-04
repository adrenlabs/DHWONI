// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Dhwoni — mobile audio post-production workstation.
import 'package:flutter/material.dart';

import 'screens/boot_gate.dart';
import 'theme/adaptive.dart';
import 'state/session_controller.dart';
import 'theme/tokens.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DhwoniApp());
}

class DhwoniApp extends StatefulWidget {
  const DhwoniApp({super.key, this.controller});

  final SessionController? controller;

  @override
  State<DhwoniApp> createState() => _DhwoniAppState();
}

class _DhwoniAppState extends State<DhwoniApp> {
  late final SessionController _controller =
      widget.controller ?? SessionController();

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _controller.boot();
    }
  }

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Dhwoni',
      debugShowCheckedModeBanner: false,
      theme: buildDhwoniTheme(),
      // R-DS-10: a user who sets a large font is telling us something real, so
      // the scale is honoured — but past 1.3 the console readouts collide with
      // their own bezels. The clamp was written and then never applied, so the
      // whole app scaled without limit; this is the one place it belongs, around
      // everything below it.
      builder: (context, child) =>
          DwhTextScaleClamp(child: child ?? const SizedBox.shrink()),
      home: BootGate(controller: _controller),
    );
  }
}
