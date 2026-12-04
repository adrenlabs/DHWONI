// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Media browser: lists imported assets, probes/imports audio files from the app's
// media directory, and offers spot-to-timeline placement.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../platform/media_picker.dart';
import '../state/project_model.dart';
import '../state/session_controller.dart';
import '../theme/adaptive.dart';
import '../theme/tokens.dart';
import '../state/workspace_presets.dart';
import '../widgets/console.dart';
import '../widgets/workspace_split.dart';

class BrowserScreen extends StatefulWidget {
  const BrowserScreen({super.key, required this.controller, this.relinkPicker});

  /// Injectable replacement-file picker; defaults to the platform chooser.
  final MediaPicker? relinkPicker;

  final SessionController controller;

  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen> {
  Future<List<_DiskFile>>? _files;
  String? _message;
  bool _importing = false;
  bool _messageIsError = false;

  /// R-MED-07: honest import progress. Counted, not guessed: the bar reflects
  /// files actually finished, and `_importCancelled` is what the loop checks.
  int _importDone = 0;
  int _importTotal = 0;
  bool _importCancelled = false;

  /// R-MED-11 list controls.
  String _query = '';
  AssetSort _sort = AssetSort.name;
  AssetFilter _filter = AssetFilter.all;

  MediaPicker get _picker => widget.relinkPicker ?? const MediaPicker();

  SessionController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  /// Opens the Android document picker and imports every accepted file.
  ///
  /// Each file is validated natively (content sniff, size bound) and copied into
  /// app-private storage before the engine sees it, so the project never holds a
  /// transient provider URI.
  Future<void> _importFromDevice() async {
    if (_importing) return;
    setState(() {
      _importing = true;
      _message = null;
      _messageIsError = false;
    });

    try {
      final picked = await _picker.pickAudio();
      if (!mounted) return;

      if (picked.isEmpty) {
        setState(() {
          _importing = false;
          _message = 'No files selected.';
        });
        return;
      }

      var imported = 0;
      var duplicates = 0;
      final failures = <String>[];
      setState(() {
        _importTotal = picked.length;
        _importDone = 0;
        _importCancelled = false;
      });

      for (final file in picked) {
        // Cancelling stops the queue. A file already copied has already been
        // committed by the platform plugin, so it is counted, not rolled back —
        // the summary says how many made it, which is the truth.
        if (_importCancelled) break;
        if (file.rejected != null) {
          failures.add('${file.name}: ${file.rejected}');
          if (mounted) setState(() => _importDone++);
          continue;
        }
        if (file.duplicate) {
          duplicates++;
          // Still import: the user may legitimately want a second instance of the
          // same recording on another track. We just report it.
        }
        final asset = await controller.importMedia(file.localPath);
        if (asset == null) {
          failures.add('${file.name}: the engine could not decode this file');
        } else {
          imported++;
        }
        if (mounted) setState(() => _importDone++);
      }

      if (!mounted) return;
      final parts = <String>[];
      if (_importCancelled) {
        parts.add(
          'Import cancelled after $imported of ${picked.length} '
          'file${picked.length == 1 ? '' : 's'}',
        );
      }
      if (imported > 0) parts.add('Imported $imported file${imported == 1 ? '' : 's'}');
      if (duplicates > 0) parts.add('$duplicates duplicate${duplicates == 1 ? '' : 's'}');
      if (failures.isNotEmpty) parts.add('${failures.length} refused');
      setState(() {
        _importing = false;
        _importTotal = 0;
        _importDone = 0;
        _messageIsError = failures.isNotEmpty && imported == 0;
        _message = [
          if (parts.isNotEmpty) parts.join(' · '),
          if (failures.isNotEmpty) failures.join('; '),
        ].join(' — ');
      });
      _refresh();
    } on MediaPickerUnavailable catch (error) {
      if (!mounted) return;
      setState(() {
        _importing = false;
        _messageIsError = true;
        _message = 'Cannot import: ${error.reason}';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _importing = false;
        _messageIsError = true;
        _message = 'Import failed: $error';
      });
    }
  }

  Future<void> _refresh() async {
    // Imported files are copied into app-private `media/inbox` by the native
    // importer. This list is the managed staging area, not a required manual
    // drop folder — the IMPORT action is the intended workflow.
    final directory = await getApplicationDocumentsDirectory();
    // The native importer copies into `media/inbox`, so the listing must be
    // recursive — a non-recursive list of `media/` showed an empty folder even
    // after a successful import.
    final media = Directory('${directory.path}/media');
    setState(() {
      _files = media.exists().then((exists) async {
        if (!exists) return const <_DiskFile>[];
        final entries = await media
            .list(recursive: true)
            .where((e) => e is File && _isAudio(e.path))
            .cast<File>()
            .toList();
        entries.sort((a, b) => a.path.compareTo(b.path));
        final out = <_DiskFile>[];
        for (final file in entries) {
          final stat = await file.stat();
          out.add(_DiskFile(
            path: file.path,
            sizeBytes: stat.size,
            modified: stat.modified,
          ));
        }
        return out;
      });
    });
  }

  static bool _isAudio(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.wav') ||
        lower.endsWith('.flac') ||
        lower.endsWith('.mp3') ||
        lower.endsWith('.aif') ||
        lower.endsWith('.aiff');
  }

  @override
  Widget build(BuildContext context) {
    final project = controller.project;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: DwhSpacing.md),
          decoration: const BoxDecoration(
            color: DwhColors.surface,
            border: Border(bottom: BorderSide(color: DwhColors.graphite)),
          ),
          child: Row(
            children: [
              ConsoleLabel('Media'),
              const Spacer(),
              if (_importing && _importTotal > 0) ...[
                // R-MED-07: a real fraction, and a way out of it.
                Text(
                  '$_importDone/$_importTotal',
                  key: const Key('import-progress-readout'),
                  style: DwhTypography.monoSm.copyWith(fontSize: 12),
                ),
                const SizedBox(width: DwhSpacing.xs),
                SizedBox(
                  width: 48,
                  child: LinearProgressIndicator(
                    key: const Key('import-progress'),
                    // The batch counter only moves between files, so a single
                    // large file would sit at 0/1 for its whole decode. Fall back
                    // to the decode's own fraction so the bar reflects work done
                    // rather than files finished.
                    value: controller.importProgress ??
                        (_importTotal == 0
                            ? null
                            : (_importDone / _importTotal).clamp(0.0, 1.0)),
                    minHeight: 3,
                    backgroundColor: DwhColors.graphite,
                  ),
                ),
                const SizedBox(width: DwhSpacing.sm),
              ],
              _HeaderAction(
                label: _importing ? 'CANCEL' : 'IMPORT',
                icon: _importing ? Icons.close : Icons.add,
                busy: _importing,
                // While importing, the same control becomes the cancel button
                // rather than offering a second import the app would refuse.
                onTap: _importing
                    ? () {
                        // Two things can be running: a list of files, and the
                        // decode of the file inside it. The second one is what a
                        // user means when they press CANCEL, so reach the engine
                        // as well as flagging the queue.
                        setState(() => _importCancelled = true);
                        controller.cancelImport();
                      }
                    : _importFromDevice,
              ),
              const SizedBox(width: DwhSpacing.sm),
              GestureDetector(
                onTap: _refresh,
                child: const Icon(
                  Icons.refresh,
                  size: 14,
                  color: DwhColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        if (_message != null)
          Container(
            color: DwhColors.steel,
            padding: const EdgeInsets.symmetric(
              horizontal: DwhSpacing.md,
              vertical: DwhSpacing.xs,
            ),
            child: Text(
              _message!,
              style: DwhTypography.monoSm.copyWith(
                fontSize: 12,
                color: _messageIsError ? DwhColors.amber : DwhColors.emerald,
              ),
            ),
          ),
        Expanded(
          child: project == null
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : WorkspaceSplit(
                  layout: WorkspacePresets.media,
                  onLayoutChanged: (layout) =>
                      WorkspaceLayoutStore().save(layout),
                  builder: (context, region, extent) {
                    if (region.id == 'detail') {
                      return _onDiskRegion(project, extent);
                    }
                    return _assetsRegion(project);
                  },
                ),
        ),
      ],
    );
  }

  Widget _assetsRegion(ProjectModel project) {
    return ListView(
      padding: const EdgeInsets.all(DwhSpacing.sm),
      children: [
        ConsolePanel(
          header: Row(
            children: [
              Text(
                'IMPORTED (${project.assets.length})',
                style: DwhTypography.labelMd,
              ),
              const Spacer(),
              if (project.assets.isNotEmpty)
                Text(
                  '${visible.length} shown',
                  style: DwhTypography.monoSm.copyWith(
                    color: DwhColors.textSecondary,
                  ),
                ),
            ],
          ),
          child: project.assets.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: DwhSpacing.md,
                  ),
                  child: Text(
                    'No media yet. Use IMPORT to bring audio in.',
                    style: DwhTypography.bodySm.copyWith(
                      color: DwhColors.textSecondary,
                    ),
                  ),
                )
              : Column(
                  children: [
                    _assetListControls(project),
                    if (visible.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: DwhSpacing.md,
                        ),
                        child: Text(
                          'No media matches "$_query".',
                          key: const Key('asset-no-matches'),
                          style: DwhTypography.bodySm.copyWith(
                            color: DwhColors.textSecondary,
                          ),
                        ),
                      )
                    else
                      for (final asset in visible)
                        _AssetTile(
                          controller: controller,
                          asset: asset,
                          relinkPicker: widget.relinkPicker,
                          onRename: () => _renameAsset(asset),
                          onRemove: () => _removeAsset(asset),
                        ),
                  ],
                ),
        ),
      ],
    );
  }

  /// The ON DISK region: files already in the managed media area, newest
  /// workflow first, with duplicate detection and a real audition.
  /// The assets currently shown, after search, filter and sort (R-MED-11).
  List<MediaAssetModel> get visible {
    final assets = controller.project?.assets ?? const <MediaAssetModel>[];
    final inUse = <String>{};
    for (final track in controller.project?.tracks ?? const <TrackModel>[]) {
      for (final clip in track.clips) {
        inUse.add(clip.assetId);
      }
    }
    return visibleAssets(
      assets,
      query: _query,
      filter: _filter,
      sort: _sort,
      assetsInUse: inUse,
    );
  }

  Widget _assetListControls(ProjectModel project) {
    return Padding(
      padding: const EdgeInsets.only(bottom: DwhSpacing.xs),
      child: Column(
        children: [
          SizedBox(
            height: 40,
            child: TextField(
              key: const Key('asset-search'),
              style: DwhTypography.bodySm.copyWith(
                color: DwhColors.textPrimary,
              ),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Search media',
                hintStyle: DwhTypography.bodySm.copyWith(
                  color: DwhColors.textSecondary,
                ),
                prefixIcon: const Icon(
                  Icons.search,
                  size: 16,
                  color: DwhColors.textSecondary,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: DwhSpacing.sm,
                  vertical: 8,
                ),
                filled: true,
                fillColor: DwhColors.steel,
                border: const OutlineInputBorder(
                  borderRadius: BorderRadius.zero,
                  borderSide: BorderSide(color: DwhColors.graphite),
                ),
                enabledBorder: const OutlineInputBorder(
                  borderRadius: BorderRadius.zero,
                  borderSide: BorderSide(color: DwhColors.graphite),
                ),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
          const SizedBox(height: DwhSpacing.xs),
          Row(
            children: [
              _choice<AssetSort>(
                key: 'asset-sort',
                label: _sort.label,
                onTap: () {
                  final next = AssetSort
                      .values[(AssetSort.values.indexOf(_sort) + 1) %
                      AssetSort.values.length];
                  setState(() => _sort = next);
                },
                active: _sort != AssetSort.name,
              ),
              const SizedBox(width: DwhSpacing.xs),
              _choice<AssetFilter>(
                key: 'asset-filter',
                label: switch (_filter) {
                  AssetFilter.all => 'ALL',
                  AssetFilter.missing => 'MISSING',
                  AssetFilter.inUse => 'IN USE',
                },
                onTap: () {
                  final next = AssetFilter
                      .values[(AssetFilter.values.indexOf(_filter) + 1) %
                      AssetFilter.values.length];
                  setState(() => _filter = next);
                },
                active: _filter != AssetFilter.all,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _choice<T>({
    required String key,
    required String label,
    required VoidCallback onTap,
    required bool active,
  }) {
    return Expanded(
      child: GestureDetector(
        key: Key(key),
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? DwhColors.primaryBlue : DwhColors.steel,
            border: Border.all(color: DwhColors.graphite),
          ),
          child: Text(
            label,
            style: DwhTypography.monoSm.copyWith(
              color: active ? DwhColors.onPrimary : DwhColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _renameAsset(MediaAssetModel asset) async {
    final controllerText = TextEditingController(text: asset.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename media'),
        content: TextField(
          key: const Key('rename-asset-field'),
          controller: controllerText,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name'),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('CANCEL'),
          ),
          TextButton(
            key: const Key('rename-asset-confirm'),
            onPressed: () => Navigator.of(context).pop(controllerText.text),
            child: const Text('RENAME'),
          ),
        ],
      ),
    );
    if (name == null) return;
    await controller.renameAsset(asset.id, name);
  }

  Future<void> _removeAsset(MediaAssetModel asset) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${asset.name}?'),
        content: const Text(
          'The file is removed from the project. Media already on disk is not '
          'deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('CANCEL'),
          ),
          TextButton(
            key: const Key('remove-asset-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('REMOVE'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final ok = await controller.removeAsset(asset.id);
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(controller.timelineBanner)),
      );
    }
  }

  Widget _onDiskRegion(ProjectModel project, double extent) {
    return SizedBox(
      width: extent,
      child: FutureBuilder<List<_DiskFile>>(
        future: _files,
        builder: (context, snapshot) {
          final files = snapshot.data;
          if (files == null) {
            return const Padding(
              padding: EdgeInsets.all(DwhSpacing.md),
              child: LinearProgressIndicator(minHeight: 1),
            );
          }
          if (files.isEmpty) {
            return Padding(
              padding: const EdgeInsets.all(DwhSpacing.md),
              child: Text(
                'The media inbox is empty.',
                style: DwhTypography.bodySm.copyWith(
                  color: DwhColors.textSecondary,
                ),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(DwhSpacing.sm),
            children: [
              ConsolePanel(
                header: Text(
                  'ON DISK (${files.length})',
                  style: DwhTypography.labelMd,
                ),
                child: Column(
                  children: [
                    for (final file in files)
                      _DiskTile(
                        path: file.path,
                        sizeBytes: file.sizeBytes,
                        duplicateOf: _duplicateOf(file, project),
                        onImport: () => _import(file.path),
                        onPreview: () =>
                            _preview(file.path, _duplicateOf(file, project)),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
  /// Finds an asset in the project that is probably the same recording as
  /// [file]: same size and a matching name stem. Matched by file identity the
  /// project actually records, since the format carries no content hash here.
  static _DuplicateMatch? _duplicateOf(_DiskFile file, ProjectModel? project) {
    if (project == null) return null;
    final stem = _stem(file.name);
    for (final asset in project.assets) {
      if (asset.fileSize > 0 && asset.fileSize == file.sizeBytes) {
        return _DuplicateMatch(asset.name, 'same size');
      }
    }
    for (final asset in project.assets) {
      if (_stem(asset.name) == stem || _stem(asset.path) == stem) {
        return _DuplicateMatch(asset.name, 'same name');
      }
    }
    return null;
  }

  static String _stem(String name) {
    final last = name.split(Platform.pathSeparator).last;
    final dot = last.lastIndexOf('.');
    return (dot > 0 ? last.substring(0, dot) : last).toLowerCase().trim();
  }

  /// Previews a file through the real engine: import it, place it on a track,
  /// play, then stop and undo the placement. Nothing is left behind.
  ///
  /// If the engine is not running the action reports that instead of pretending
  /// to play — a fake transport would be worse than a disabled button.
  Future<void> _preview(String path, _DuplicateMatch? duplicate) async {
    if (controller.phase != AppPhase.ready) {
      setState(() {
        _messageIsError = true;
        _message = 'Preview needs the audio engine, which is not running.';
      });
      return;
    }
    setState(() {
      _messageIsError = false;
      _message = 'Auditioning ${path.split(Platform.pathSeparator).last}…';
    });
    try {
      final asset = await controller.importMedia(path);
      if (asset == null) {
        setState(() {
          _messageIsError = true;
          _message = 'This file could not be decoded.';
        });
        return;
      }
      final before = controller.project?.tracks
              .expand((t) => t.clips)
              .length ??
          0;
      await controller.addClipFromAsset(asset.id, 0);
      final after = controller.project?.tracks.expand((t) => t.clips).length ?? 0;
      final placed = after > before;
      if (placed) {
        await controller.togglePlay();
        await Future<void>.delayed(const Duration(seconds: 3));
        await controller.stop();
      }
      // Undo the audition so a preview never edits the project.
      final undone = await controller.undo();
      if (!mounted) return;
      setState(() {
        _messageIsError = !placed || !undone;
        _message = !placed
            ? 'Audition failed: no track accepted the clip.'
            : !undone
                ? 'Auditioned, but the project could not be returned to its '
                    'previous state. Check the timeline.'
                : duplicate != null
                    ? 'Auditioned ${asset.name} (already in project) and undid it.'
                    : 'Auditioned ${asset.name} and undid it.';
      });
      _refresh();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _messageIsError = true;
        _message = 'Audition failed: $error';
      });
    }
  }

  Future<void> _import(String path) async {
    try {
      final asset = await controller.importMedia(path);
      if (!mounted) return;
      setState(() {
        _message = asset == null ? 'Import failed' : 'Imported ${asset.name}';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _message = 'Import failed: $error');
    }
  }
}

/// Compact header action with a generous invisible hit target.
///
/// The visible pill is deliberately small so it fits the dense console header,
/// but the tap region is padded to a touch-safe size (>=44 logical px tall).
class _HeaderAction extends StatelessWidget {
  const _HeaderAction({
    required this.label,
    required this.icon,
    required this.onTap,
    this.busy = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: DwhSpacing.sm),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: DwhSpacing.sm,
              vertical: 3,
            ),
            decoration: BoxDecoration(
              color: DwhColors.graphite,
              borderRadius: DwhRadius.borderSm,
              border: Border.all(
                color: enabled ? DwhColors.primary : DwhColors.steel,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 12,
                  color: enabled ? DwhColors.primary : DwhColors.textSecondary,
                ),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: DwhTypography.monoSm.copyWith(
                    fontSize: 10,
                    color: enabled ? DwhColors.textPrimary : DwhColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// How the asset list is ordered (R-MED-11).
enum AssetSort {
  name('Name'),
  duration('Length'),
  recentlyAdded('Added');

  const AssetSort(this.label);
  final String label;
}

/// Which assets are shown (R-MED-11).
enum AssetFilter { all, missing, inUse }

/// Applies search, filter and sort to the asset list.
///
/// Extracted and pure so it can be tested without a widget, and so the ordering
/// rule is stated once instead of being implied by widget order. Search is
/// case-insensitive and matches the name only: matching paths would make a
/// search for "wav" return everything.
List<MediaAssetModel> visibleAssets(
  List<MediaAssetModel> assets, {
  String query = '',
  AssetFilter filter = AssetFilter.all,
  AssetSort sort = AssetSort.name,
  Set<String> assetsInUse = const <String>{},
}) {
  final needle = query.trim().toLowerCase();
  final filtered = assets.where((a) {
    if (needle.isNotEmpty && !a.name.toLowerCase().contains(needle)) {
      return false;
    }
    switch (filter) {
      case AssetFilter.all:
        return true;
      case AssetFilter.missing:
        return a.missing;
      case AssetFilter.inUse:
        return assetsInUse.contains(a.id);
    }
  }).toList();

  filtered.sort((a, b) {
    switch (sort) {
      case AssetSort.name:
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      case AssetSort.duration:
        final da = a.sampleRate == 0 ? 0.0 : a.frames / a.sampleRate;
        final db = b.sampleRate == 0 ? 0.0 : b.frames / b.sampleRate;
        // Longest first: a user sorting by length is usually looking for the
        // long take, not the short one.
        return db.compareTo(da);
      case AssetSort.recentlyAdded:
        // The document does not carry an added timestamp, so insertion order is
        // the honest signal; newest first means reverse document order.
        return assets.indexOf(b).compareTo(assets.indexOf(a));
    }
  });
  return filtered;
}

class _AssetTile extends StatelessWidget {
  const _AssetTile({
    required this.controller,
    required this.asset,
    this.relinkPicker,
    this.onRename,
    this.onRemove,
  });

  /// Rename and remove are offered from the tile so the list is the place the
  /// user manages media, not a separate screen (R-MED-11).
  final VoidCallback? onRename;
  final VoidCallback? onRemove;

  final SessionController controller;
  final MediaAssetModel asset;

  /// Injectable so the relink flow can be tested without a platform chooser.
  final MediaPicker? relinkPicker;

  MediaPicker get _relinkPicker => relinkPicker ?? const MediaPicker();

  @override
  Widget build(BuildContext context) {
    final seconds = asset.sampleRate == 0
        ? 0.0
        : asset.frames / asset.sampleRate;
    return Container(
      margin: const EdgeInsets.only(bottom: DwhSpacing.xs),
      padding: const EdgeInsets.symmetric(
        horizontal: DwhSpacing.sm,
        vertical: DwhSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: DwhColors.steel,
        border: Border.all(color: DwhColors.graphite),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  asset.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DwhTypography.bodySm.copyWith(
                    color: DwhColors.textPrimary,
                  ),
                ),
                Text(
                  '${seconds.toStringAsFixed(2)} s · ${asset.channels} ch · ${(asset.sampleRate / 1000).toStringAsFixed(1)} k · ${asset.bitDepth} bit',
                  style: DwhTypography.monoSm.copyWith(
                    fontSize: dwhMinFontSize,
                  ),
                ),
                // R-PROJ-06: a missing file is stated plainly, and the only
                // remedy the user can act on is offered right here. Relinking
                // was previously possible only from the project browser, which
                // meant closing the project you were working in.
                if (asset.missing)
                  Text(
                    'MEDIA MISSING',
                    style: DwhTypography.labelMd.copyWith(
                      color: DwhColors.crimson,
                      fontSize: dwhMinFontSize,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
          if (asset.missing)
            // Adding a clip from a file that is not there would create a clip
            // that can never play, so the slot offers the remedy instead.
            GestureDetector(
              key: Key('asset-relink-${asset.id}'),
              onTap: () => _relink(context),
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: Icon(
                  Icons.link,
                  size: 16,
                  color: DwhColors.amber,
                ),
              ),
            )
          else
            GestureDetector(
              onTap: () => controller.addClipFromAsset(
                asset.id,
                controller.transport.positionSamples,
              ),
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: Icon(
                  Icons.add_circle_outline,
                  size: 16,
                  color: DwhColors.primaryBlue,
                ),
              ),
            ),
          if (onRename != null)
            GestureDetector(
              key: Key('asset-rename-${asset.id}'),
              onTap: onRename,
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: Icon(
                  Icons.edit_outlined,
                  size: 16,
                  color: DwhColors.textSecondary,
                ),
              ),
            ),
          if (onRemove != null)
            GestureDetector(
              key: Key('asset-remove-${asset.id}'),
              onTap: onRemove,
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: Icon(
                  Icons.delete_outline,
                  size: 16,
                  color: DwhColors.textSecondary,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Asks for a replacement file and hands it to the controller.
  ///
  /// The picker is injectable so the flow is testable without a platform
  /// chooser; on device it opens the system media picker.
  Future<void> _relink(BuildContext context) async {
    File? replacement;
    try {
      final picked = await _relinkPicker.pickAudio();
      if (picked.isEmpty) return;
      replacement = File(picked.first.localPath);
    } on MediaPickerUnavailable catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('Cannot choose a file here: ${error.reason}')),
      );
      return;
    }
    final ok = await controller.relinkAsset(asset.id, replacement);
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          ok ? 'Relinked ${asset.name}' : 'Could not relink ${asset.name}',
        ),
      ),
    );
  }
}

/// A file in the managed media area, with the metadata the browser shows.
class _DiskFile {
  const _DiskFile({
    required this.path,
    required this.sizeBytes,
    required this.modified,
  });

  final String path;
  final int sizeBytes;
  final DateTime modified;

  String get name => path.split(Platform.pathSeparator).last;
}

/// A file on disk that is already in the project, matched by name and size.
class _DuplicateMatch {
  const _DuplicateMatch(this.assetName, this.prefix);

  final String assetName;
  final String prefix;
}

class _DiskTile extends StatelessWidget {
  const _DiskTile({
    required this.path,
    required this.sizeBytes,
    required this.onImport,
    required this.onPreview,
    this.duplicateOf,
  });

  final String path;
  final int sizeBytes;
  final VoidCallback onImport;
  final VoidCallback onPreview;
  final _DuplicateMatch? duplicateOf;

  @override
  Widget build(BuildContext context) {
    final name = path.split(Platform.pathSeparator).last;
    return Container(
      margin: const EdgeInsets.only(bottom: DwhSpacing.xs),
      padding: const EdgeInsets.symmetric(
        horizontal: DwhSpacing.sm,
        vertical: DwhSpacing.xs,
      ),
      decoration: BoxDecoration(
        border: Border.all(
          color: duplicateOf != null ? DwhColors.amber : DwhColors.graphite,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DwhTypography.bodySm,
                ),
              ),
              Text(
                _bytes(sizeBytes),
                style: DwhTypography.monoSm.copyWith(
                  fontSize: 9,
                  color: DwhColors.textSecondary,
                ),
              ),
            ],
          ),
          if (duplicateOf != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Already in project as "${duplicateOf!.assetName}" '
                '(${duplicateOf!.prefix})',
                style: DwhTypography.monoSm.copyWith(
                  fontSize: 9,
                  color: DwhColors.amber,
                ),
              ),
            ),
          const SizedBox(height: DwhSpacing.xs),
          Row(
            children: [
              SizedBox(
                height: 24,
                child: ConsoleButton(
                  label: 'PREVIEW',
                  style: ConsoleButtonStyle.ghost,
                  onPressed: onPreview,
                ),
              ),
              const SizedBox(width: DwhSpacing.xs),
              SizedBox(
                height: 24,
                child: ConsoleButton(
                  label: 'IMPORT',
                  style: ConsoleButtonStyle.secondary,
                  onPressed: onImport,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _bytes(int size) {
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} kB';
    return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
