// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// The Project Browser / start screen (matrix R-PROJ-01/02/05/06/10, R-REL-§4.1
// "First launch shows a useful Project Browser or guided new-project workflow").
//
// Every control here is bound to a real repository operation. Nothing is
// rendered as available unless it works.
import 'dart:io';

import 'package:flutter/material.dart';

import 'package:path_provider/path_provider.dart';

import '../state/project_repository.dart';
import '../state/recording_recovery.dart';
import '../state/session_controller.dart';
import '../theme/tokens.dart';
import '../widgets/console.dart';

class ProjectBrowserScreen extends StatefulWidget {
  const ProjectBrowserScreen({
    super.key,
    required this.controller,
    this.repository,
    this.onProjectOpened,
  });

  final SessionController controller;
  final ProjectRepository? repository;

  /// Called with the engine's project model once a project has loaded.
  final VoidCallback? onProjectOpened;

  @override
  State<ProjectBrowserScreen> createState() => _ProjectBrowserScreenState();
}

class _ProjectBrowserScreenState extends State<ProjectBrowserScreen> {
  late final ProjectRepository _repo =
      widget.repository ?? widget.controller.repository;

  List<ProjectSummary> _projects = const [];
  List<RecentProject> _recents = const [];
  RecoveryCandidate? _recovery;
  List<RecoverableTake> _takes = const [];
  bool _loading = true;
  String? _error;
  String? _busyName;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _repo.list();
      final recents = await _repo.recents();
      final recovery = await _repo.findRecovery();
      // Interrupted takes are found the same way as a crash copy, and for the
      // same reason: the audio is on disk but unreachable without this (R-REC-05).
      final takes = await _findTakes();
      if (!mounted) return;
      setState(() {
        _projects = list;
        _recents = recents;
        _recovery = recovery;
        _takes = takes;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not read projects: $e';
      });
    }
  }

  /// Interrupted takes beside the projects' documents directory.
  Future<List<RecoverableTake>> _findTakes() async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final scanner = RecordingRecovery(
        directory: Directory('${docs.path}/recordings'),
      );
      return await scanner.findTakes();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _recoverTake(RecoverableTake take) async {
    await _guard('recover take', () async {
      final docs = await getApplicationDocumentsDirectory();
      final scanner = RecordingRecovery(
        directory: Directory('${docs.path}/recordings'),
      );
      final file = await scanner.recover(take);
      if (file == null) throw StateError('the take could not be copied');
      // The copy is imported by the engine, so "recovered" means it really
      // parses rather than that a file was renamed.
      {
        final asset = await widget.controller.importMedia(file.path);
        if (asset == null) {
          throw StateError('the copy could not be imported');
        }
      }
      await scanner.discard(take);
    });
  }

  Future<void> _discardTake(RecoverableTake take) async {
    await _guard('discard take', () async {
      final docs = await getApplicationDocumentsDirectory();
      final scanner = RecordingRecovery(
        directory: Directory('${docs.path}/recordings'),
      );
      await scanner.discard(take);
    });
  }

  Future<void> _guard(String label, Future<void> Function() body) async {
    setState(() => _busyName = label);
    try {
      await body();
      await _reload();
    } catch (e) {
      if (mounted) {
        setState(() => _error = '$label failed: $e');
      }
    } finally {
      if (mounted) setState(() => _busyName = null);
    }
  }

  Future<void> _recover() async {
    final candidate = _recovery;
    if (candidate == null) return;
    await _guard('Recover', () async {
      await widget.controller.acceptRecovery(candidate);
      widget.onProjectOpened?.call();
    });
  }

  Future<void> _discardRecovery() async {
    final candidate = _recovery;
    if (candidate == null) return;
    await _guard('Discard', () => widget.controller.discardRecovery(candidate));
  }

  Future<void> _createNew() async {
    final name = await _promptName(title: 'New project', initial: 'Untitled Session');
    if (name == null) return;
    await _guard('Create', () async {
      await widget.controller.newProject(name: name);
      final json = widget.controller.exportProjectJson();
      await _repo.create(name, json);
      widget.onProjectOpened?.call();
    });
  }

  Future<void> _open(ProjectSummary s) async {
    await _guard('Open', () async {
      final ok = await widget.controller.openProjectFile(s.file);
      if (ok == null) {
        throw StateError('the project could not be read');
      }
      widget.onProjectOpened?.call();
    });
  }

  Future<void> _rename(ProjectSummary s) async {
    final name = await _promptName(title: 'Rename project', initial: s.name);
    if (name == null || name == s.name) return;
    await _guard('Rename', () => _repo.rename(s, name));
  }

  Future<void> _duplicate(ProjectSummary s) =>
      _guard('Duplicate', () async => _repo.duplicate(s));

  Future<void> _backup(ProjectSummary s) =>
      _guard('Backup', () async => _repo.backup(s));

  Future<void> _delete(ProjectSummary s) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DwhColors.surface,
        title: Text('Delete "${s.name}"?', style: DwhTypography.titleMd),
        content: Text(
          'The project file is removed. A recovery copy is kept beside it.',
          style: DwhTypography.bodySm,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('CANCEL'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('DELETE',
                style: TextStyle(color: DwhColors.crimson)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _guard('Delete', () => _repo.delete(s));
  }

  /// Shows which assets are missing and lets the user pick a replacement for
  /// each one. Relinking copies the file into the app-managed media area, so
  /// the project keeps working after the session (R-PROJ-08).
  Future<void> _relink(ProjectSummary s) async {
    List<MissingAsset> missing;
    try {
      missing = await _repo.findMissingMedia(s.file);
    } catch (e) {
      if (mounted) setState(() => _error = 'Media check failed: $e');
      return;
    }
    if (!mounted) return;

    if (missing.isEmpty) {
      await _showInfo(
        'Media OK',
        'Every asset in "${s.name}" is present.',
      );
      return;
    }

    final toRelink = await showDialog<MissingAsset>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DwhColors.surface,
        title: Text('MISSING MEDIA', style: DwhTypography.titleMd),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${missing.length} asset(s) could not be found. Pick one to '
                'relink.',
                style: DwhTypography.bodySm
                    .copyWith(color: DwhColors.textSecondary),
              ),
              const SizedBox(height: DwhSpacing.sm),
              ...missing.map(
                (m) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(m.name, style: DwhTypography.trackName),
                  subtitle: Text(
                    m.storedPath,
                    style: DwhTypography.monoSm.copyWith(
                      fontSize: 9,
                      color: DwhColors.textSecondary,
                    ),
                  ),
                  trailing: ConsoleButton(
                    label: 'RELINK',
                    onPressed: () => Navigator.of(ctx).pop(m),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('CLOSE'),
          ),
        ],
      ),
    );
    if (toRelink == null || !mounted) return;

    final picked = await _pickReplacement(toRelink);
    if (picked == null || !mounted) return;

    String? problem;
    await _guard('Relink', () async {
      try {
        await _repo.relink(s.file, toRelink, picked);
        await _reload();
      } catch (e) {
        problem = '$e';
      }
    });
    if (!mounted) return;
    if (problem != null) {
      await _showInfo('Relink failed', problem!);
    }
  }

  /// Lets the user type the path of the replacement file.
  ///
  /// A path prompt is used rather than a file picker because the picker only
  /// exists on Android; the relink itself is platform-independent. The chosen
  /// file is validated before it is copied so a typo cannot silently replace
  /// an asset with the wrong recording.
  Future<File?> _pickReplacement(MissingAsset asset) async {
    final controller = TextEditingController();
    final path = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DwhColors.surface,
        title: Text('RELINK "${asset.name}"', style: DwhTypography.titleMd),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Full path to the replacement file.',
              style: DwhTypography.bodySm
                  .copyWith(color: DwhColors.textSecondary),
            ),
            const SizedBox(height: DwhSpacing.sm),
            TextField(
              controller: controller,
              autofocus: true,
              style: DwhTypography.bodySm,
              decoration: const InputDecoration(
                hintText: '/storage/emulated/0/…/replacement.wav',
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('CANCEL'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('USE FILE'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (path == null || path.isEmpty) return null;

    final file = File(path);
    if (!await file.exists()) {
      if (mounted) {
        await _showInfo('No such file', 'Nothing exists at:\n$path');
      }
      return null;
    }
    final bytes = await file.length();
    // The project does not record a container/duration probe here, so only the
    // size is checked; an empty file is never a valid replacement.
    if (!asset.acceptsCandidate(bytes: bytes, seconds: 0)) {
      if (mounted) {
        await _showInfo(
          'Not a usable file',
          '"${file.uri.pathSegments.last}" is empty.',
        );
      }
      return null;
    }
    return file;
  }

  /// Asks for a project name. Returns null when cancelled or left blank, so
  /// callers never create a project with an empty name.
  Future<String?> _promptName({
    required String title,
    required String initial,
  }) async {
    final controller = TextEditingController(text: initial);
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: initial.length,
    );
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DwhColors.surface,
        title: Text(title.toUpperCase(), style: DwhTypography.titleMd),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: DwhTypography.bodySm,
          decoration: const InputDecoration(isDense: true),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('CANCEL'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    controller.dispose();
    final trimmed = result?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  Future<void> _showInfo(String title, String message) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: DwhColors.surface,
          title: Text(title.toUpperCase(), style: DwhTypography.titleMd),
          content: Text(message, style: DwhTypography.bodySm),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('CLOSE'),
            ),
          ],
        ),
      );


  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Toolbar(
          busy: _busyName != null,
          onRefresh: _reload,
          onNew: _createNew,
        ),
        if (_error != null)
          Container(
            width: double.infinity,
            color: DwhColors.steel,
            padding: const EdgeInsets.symmetric(
              horizontal: DwhSpacing.md,
              vertical: DwhSpacing.xs,
            ),
            child: Text(
              _error!,
              style: DwhTypography.monoSm.copyWith(
                fontSize: 10,
                color: DwhColors.crimson,
              ),
            ),
          ),
        for (final take in _takes)
          _TakeRecoveryBanner(
            take: take,
            busy: _busyName != null,
            onRecover: () => _recoverTake(take),
            onDiscard: () => _discardTake(take),
          ),
        if (_recovery != null)
          _RecoveryBanner(
            candidate: _recovery!,
            busy: _busyName != null,
            onRecover: _recover,
            onDiscard: _discardRecovery,
          ),
        if (!_loading && _recents.isNotEmpty)
          _RecentStrip(
            recents: _recents,
            busy: _busyName != null,
            onOpen: (r) => _open(r.summary),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : _projects.isEmpty
                  ? _EmptyState(onNew: _createNew)
                  : ListView.builder(
                      padding: const EdgeInsets.all(DwhSpacing.sm),
                      itemCount: _projects.length,
                      itemBuilder: (context, index) {
                        final p = _projects[index];
                        return _ProjectTile(
                          summary: p,
                          busy: _busyName != null,
                          onOpen: () => _open(p),
                          onRename: () => _rename(p),
                          onDuplicate: () => _duplicate(p),
                          onBackup: () => _backup(p),
                          onRelink: () => _relink(p),
                          onDelete: () => _delete(p),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.busy,
    required this.onRefresh,
    required this.onNew,
  });

  final bool busy;
  final VoidCallback onRefresh;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DwhSpacing.sm,
        vertical: DwhSpacing.xs,
      ),
      decoration: const BoxDecoration(
        color: DwhColors.surface,
        border: Border(
          bottom: BorderSide(color: DwhColors.graphite, width: 1),
        ),
      ),
      child: Row(
        children: [
          Text(
            'PROJECTS',
            style: DwhTypography.labelMd.copyWith(
              color: DwhColors.textSecondary,
              fontSize: 10,
            ),
          ),
          const Spacer(),
          if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: DwhSpacing.sm),
              child: SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 1.5),
              ),
            ),
          ConsoleButton(
            label: 'NEW',
            onPressed: busy ? null : onNew,
            style: ConsoleButtonStyle.primary,
          ),
          const SizedBox(width: DwhSpacing.xs),
          ConsoleButton(
            label: 'REFRESH',
            onPressed: busy ? null : onRefresh,
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onNew});

  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(DwhSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'NO PROJECTS YET',
              style: DwhTypography.labelMd.copyWith(
                color: DwhColors.textSecondary,
              ),
            ),
            const SizedBox(height: DwhSpacing.sm),
            Text(
              'Create a session to begin editing.',
              textAlign: TextAlign.center,
              style: DwhTypography.bodySm.copyWith(
                color: DwhColors.textSecondary,
              ),
            ),
            const SizedBox(height: DwhSpacing.md),
            ConsoleButton(
              label: 'CREATE PROJECT',
              onPressed: onNew,
              style: ConsoleButtonStyle.primary,
            ),
          ],
        ),
      ),
    );
  }
}

/// Offers the crash copy found at boot. Both actions are real: RECOVER writes a
/// project file and loads it; DISCARD deletes the copy and marks the session
/// clean so it is not offered again.
/// Offers a take that was being recorded when the app last stopped.
///
/// The length is stated in words ("12.4 s at 48 kHz"), because knowing that a
/// take is four seconds long is what tells the user whether it was a mistake or
/// a performance.
class _TakeRecoveryBanner extends StatelessWidget {
  const _TakeRecoveryBanner({
    required this.take,
    required this.busy,
    required this.onRecover,
    required this.onDiscard,
  });

  final RecoverableTake take;
  final bool busy;
  final VoidCallback onRecover;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final seconds = take.seconds;
    final length = seconds >= 1
        ? '${seconds.toStringAsFixed(1)} s'
        : '${(seconds * 1000).round()} ms';
    return Container(
      key: Key('take-recovery-${take.name}'),
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(
        DwhSpacing.sm,
        DwhSpacing.sm,
        DwhSpacing.sm,
        0,
      ),
      padding: const EdgeInsets.all(DwhSpacing.sm),
      decoration: BoxDecoration(
        color: DwhColors.surface,
        border: Border.all(color: DwhColors.amber.withValues(alpha: 0.55)),
        borderRadius: BorderRadius.circular(DwhRadius.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'INTERRUPTED TAKE',
            style: DwhTypography.labelMd
                .copyWith(color: DwhColors.amber, fontSize: 10),
          ),
          const SizedBox(height: DwhSpacing.xs),
          Text(
            'A recording was still in progress when the app stopped. '
            '$length at ${take.sampleRate} Hz, '
            '${take.channels == 1 ? 'mono' : '${take.channels} channels'}.',
            style: DwhTypography.bodySm
                .copyWith(color: DwhColors.textSecondary, fontSize: 11),
          ),
          const SizedBox(height: DwhSpacing.sm),
          Row(
            children: [
              ConsoleButton(
                label: 'KEEP TAKE',
                onPressed: busy ? null : onRecover,
                style: ConsoleButtonStyle.primary,
              ),
              const SizedBox(width: DwhSpacing.xs),
              ConsoleButton(
                label: 'DISCARD',
                onPressed: busy ? null : onDiscard,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RecoveryBanner extends StatelessWidget {
  const _RecoveryBanner({
    required this.candidate,
    required this.busy,
    required this.onRecover,
    required this.onDiscard,
  });

  final RecoveryCandidate candidate;
  final bool busy;
  final VoidCallback onRecover;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final name = candidate.name ?? 'Unsaved session';
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(
        DwhSpacing.sm,
        DwhSpacing.sm,
        DwhSpacing.sm,
        0,
      ),
      padding: const EdgeInsets.all(DwhSpacing.sm),
      decoration: BoxDecoration(
        color: DwhColors.surface,
        border: Border.all(color: DwhColors.amber.withValues(alpha: 0.55)),
        borderRadius: BorderRadius.circular(DwhRadius.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  color: DwhColors.amber,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: DwhSpacing.xs),
              Expanded(
                child: Text(
                  'UNSAVED SESSION FOUND',
                  style: DwhTypography.labelMd
                      .copyWith(color: DwhColors.amber, fontSize: 10),
                ),
              ),
            ],
          ),
          const SizedBox(height: DwhSpacing.xs),
          Text(
            candidate.recoveredFromBackup
                ? 'The last session ended unexpectedly. "$name" was rebuilt '
                    'from its backup generation.'
                : 'The last session ended unexpectedly. "$name" was recovered '
                    'from autosave.',
            style: DwhTypography.bodySm
                .copyWith(color: DwhColors.textSecondary, fontSize: 11),
          ),
          const SizedBox(height: DwhSpacing.sm),
          Row(
            children: [
              ConsoleButton(
                label: 'RECOVER',
                onPressed: busy ? null : onRecover,
                style: ConsoleButtonStyle.primary,
              ),
              const SizedBox(width: DwhSpacing.xs),
              ConsoleButton(
                label: 'DISCARD',
                onPressed: busy ? null : onDiscard,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Recents: a shortcut into the projects the user actually worked on, in the
/// order they were worked on. Entries whose file has vanished are filtered out
/// by the repository, so nothing here links to nothing.
class _RecentStrip extends StatelessWidget {
  const _RecentStrip({
    required this.recents,
    required this.busy,
    required this.onOpen,
  });

  final List<RecentProject> recents;
  final bool busy;
  final ValueChanged<RecentProject> onOpen;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DwhSpacing.sm,
        DwhSpacing.sm,
        DwhSpacing.sm,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'RECENT',
            style: DwhTypography.labelMd.copyWith(
              color: DwhColors.textSecondary,
              fontSize: 10,
            ),
          ),
          const SizedBox(height: DwhSpacing.xs),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: recents.length,
              separatorBuilder: (_, __) => const SizedBox(width: DwhSpacing.xs),
              itemBuilder: (context, index) {
                final recent = recents[index];
                return GestureDetector(
                  onTap: busy ? null : () => onOpen(recent),
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 120),
                    padding: const EdgeInsets.symmetric(
                      horizontal: DwhSpacing.sm,
                      vertical: DwhSpacing.xs,
                    ),
                    decoration: BoxDecoration(
                      color: DwhColors.steel,
                      borderRadius: BorderRadius.circular(DwhRadius.sm),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          recent.summary.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DwhTypography.trackName.copyWith(fontSize: 11),
                        ),
                        Text(
                          _ago(recent.lastOpened),
                          style: DwhTypography.monoSm.copyWith(
                            fontSize: 9,
                            color: DwhColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  static String _ago(DateTime when) {
    final delta = DateTime.now().difference(when);
    if (delta.inMinutes < 1) return 'just now';
    if (delta.inHours < 1) return '${delta.inMinutes}m ago';
    if (delta.inDays < 1) return '${delta.inHours}h ago';
    return '${delta.inDays}d ago';
  }
}

class _ProjectTile extends StatelessWidget {
  const _ProjectTile({
    required this.summary,
    required this.busy,
    required this.onOpen,
    required this.onRename,
    required this.onDuplicate,
    required this.onBackup,
    required this.onRelink,
    required this.onDelete,
  });

  final ProjectSummary summary;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onRename;
  final VoidCallback onDuplicate;
  final VoidCallback onBackup;
  final VoidCallback onRelink;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final unreadable = !summary.readable;
    return Container(
      margin: const EdgeInsets.only(bottom: DwhSpacing.sm),
      padding: const EdgeInsets.all(DwhSpacing.sm),
      decoration: BoxDecoration(
        color: DwhColors.surface,
        border: Border(
          left: BorderSide(
            color: unreadable ? DwhColors.amber : DwhColors.primary,
            width: 2,
          ),
        ),
        borderRadius: BorderRadius.circular(DwhRadius.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  summary.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DwhTypography.trackName,
                ),
              ),
              if (unreadable)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: DwhSpacing.xs,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: DwhColors.amber.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(DwhRadius.sm),
                  ),
                  child: Text(
                    'UNREADABLE',
                    style: DwhTypography.labelMd.copyWith(
                      fontSize: 9,
                      color: DwhColors.amber,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: DwhSpacing.xs),
          Text(
            unreadable
                ? (summary.error ?? 'This file could not be read.')
                : '${summary.trackCount} trk · ${summary.clipCount} clip · '
                    '${_duration(summary.durationFrames ?? 0, summary.sampleRate ?? 48000)}',
            style: DwhTypography.monoSm.copyWith(
              fontSize: 9,
              color: unreadable ? DwhColors.amber : DwhColors.textSecondary,
            ),
          ),
          const SizedBox(height: DwhSpacing.xs),
          Text(
            '${_bytes(summary.sizeBytes)} · ${_when(summary.modified)}',
            style: DwhTypography.monoSm.copyWith(
              fontSize: 9,
              color: DwhColors.textSecondary,
            ),
          ),
          const SizedBox(height: DwhSpacing.sm),
          Wrap(
            spacing: DwhSpacing.xs,
            runSpacing: DwhSpacing.xs,
            children: [
              // OPEN is withheld on an unreadable file: offering a button that
              // cannot work would be a fake control.
              if (!unreadable)
                ConsoleButton(
                  label: 'OPEN',
                  onPressed: busy ? null : onOpen,
                  style: ConsoleButtonStyle.primary,
                ),
              if (!unreadable)
                ConsoleButton(
                  label: 'RENAME',
                  onPressed: busy ? null : onRename,
                ),
              if (!unreadable)
                ConsoleButton(
                  label: 'DUPLICATE',
                  onPressed: busy ? null : onDuplicate,
                ),
              if (!unreadable)
                ConsoleButton(
                  label: 'BACKUP',
                  onPressed: busy ? null : onBackup,
                ),
              if (!unreadable)
                ConsoleButton(
                  label: 'MEDIA',
                  onPressed: busy ? null : onRelink,
                ),
              ConsoleButton(
                label: 'DELETE',
                onPressed: busy ? null : onDelete,
                style: ConsoleButtonStyle.danger,
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _duration(int frames, int sampleRate) {
    if (frames <= 0) return 'empty';
    final rate = sampleRate > 0 ? sampleRate : 48000;
    final seconds = frames / rate;
    final m = seconds ~/ 60;
    final s = (seconds % 60).toStringAsFixed(1);
    return m > 0 ? '${m}m ${s}s' : '${s}s';
  }

  static String _bytes(int size) {
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} kB';
    return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  static String _when(DateTime when) {
    final delta = DateTime.now().difference(when);
    if (delta.inMinutes < 1) return 'just now';
    if (delta.inHours < 1) return '${delta.inMinutes}m ago';
    if (delta.inDays < 1) return '${delta.inHours}h ago';
    return '${delta.inDays}d ago';
  }
}
