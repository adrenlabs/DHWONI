// Copyright (c) 2026 Adren Labs. All rights reserved.
import 'package:flutter/material.dart';

import '../state/session_controller.dart';
import '../theme/tokens.dart';
import '../widgets/brand_logo.dart';
import '../widgets/console.dart';
import 'project_browser_screen.dart';
import 'workspace_shell.dart';

/// Owns the one-time engine boot and reports its state honestly: a spinner with
/// the current step, or the engine's own error text with a retry.
class BootGate extends StatefulWidget {
  const BootGate({super.key, required this.controller});

  final SessionController controller;

  @override
  State<BootGate> createState() => _BootGateState();
}

class _BootGateState extends State<BootGate> {
  /// False until the user has either opened or created a project, so a first
  /// launch shows the Project Browser rather than an unexplained blank session
  /// (Release Requirements §4.1).
  bool _enteredWorkspace = false;

  SessionController get controller => widget.controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        switch (controller.phase) {
          case AppPhase.ready:
            if (!_enteredWorkspace) {
              return Scaffold(
                body: SafeArea(
                  bottom: false,
                  child: ProjectBrowserScreen(
                    controller: controller,
                    onProjectOpened: () {
                      if (mounted) setState(() => _enteredWorkspace = true);
                    },
                  ),
                ),
              );
            }
            return WorkspaceShell(controller: controller);
          case AppPhase.booting:
            return Scaffold(
              body: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Official Dhwoni mark, rendered from brand-source/logo.svg.
                      // Shown at its natural aspect ratio — never stretched.
                      const BrandLogo(height: 96),
                      const SizedBox(height: DwhSpacing.md),
                      Text('DHWONI', style: DwhTypography.headlineLg),
                      const SizedBox(height: DwhSpacing.xs),
                      const ConsoleLabel('Audio post-production workstation'),
                      const SizedBox(height: DwhSpacing.xl),
                      const LinearProgressIndicator(
                        minHeight: 2,
                        backgroundColor: DwhColors.graphite,
                        color: DwhColors.primary,
                      ),
                      const SizedBox(height: DwhSpacing.md),
                      Text(controller.status, style: DwhTypography.bodySm),
                    ],
                  ),
                ),
              ),
            );
          case AppPhase.failed:
            return Scaffold(
              body: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
                  child: ConsolePanel(
                    header: const Text(
                      'ENGINE START FAILED',
                      style: DwhTypography.labelMd,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          controller.fatalError ?? 'Unknown engine error',
                          style: DwhTypography.bodySm.copyWith(
                            color: DwhColors.crimson,
                          ),
                        ),
                        const SizedBox(height: DwhSpacing.md),
                        ConsoleButton(
                          label: 'Retry',
                          icon: Icons.refresh,
                          style: ConsoleButtonStyle.primary,
                          onPressed: () => controller.boot(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
        }
      },
    );
  }
}
