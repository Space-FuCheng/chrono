import 'dart:io';

import 'package:clock_app/audio/logic/ringtones.dart';
import 'package:clock_app/audio/types/ringtone_manager.dart';
import 'package:clock_app/audio/types/ringtone_player.dart';
import 'package:clock_app/common/types/file_item.dart';
import 'package:clock_app/common/widgets/card_container.dart';
import 'package:clock_app/navigation/widgets/app_top_bar.dart';
import 'package:clock_app/system/data/device_info.dart';
import 'package:flutter/material.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';

class _DirectoryAudioEntry {
  final File file;
  final String uri;
  final String title;
  final String format;
  final String subfolder;
  final String searchKey;
  final int trackNumber;

  _DirectoryAudioEntry({
    required this.file,
    required this.uri,
    required this.title,
    required this.format,
    required this.subfolder,
    required this.searchKey,
    required this.trackNumber,
  });
}

class RingtoneDirectoryScreen extends StatefulWidget {
  const RingtoneDirectoryScreen({
    super.key,
    required this.directory,
  });

  final FileItem directory;

  @override
  State<RingtoneDirectoryScreen> createState() =>
      _RingtoneDirectoryScreenState();
}

class _RingtoneDirectoryScreenState extends State<RingtoneDirectoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  List<_DirectoryAudioEntry> _allSongs = [];
  List<_DirectoryAudioEntry> _filteredSongs = [];
  bool _isLoading = true;
  bool _permissionDenied = false;
  String _playingUri = "";

  @override
  void initState() {
    super.initState();
    RingtoneManager.addListener(_handlePlaybackChanged);
    _playingUri = RingtoneManager.lastPlayedRingtoneUri;
    _searchController.addListener(_applyFilter);
    _loadSongs();
  }

  @override
  void dispose() {
    RingtoneManager.removeListener(_handlePlaybackChanged);
    RingtonePlayer.stop();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _handlePlaybackChanged() {
    if (!mounted) return;
    setState(() {
      _playingUri = RingtoneManager.lastPlayedRingtoneUri;
    });
  }

  Future<bool> _ensurePermission({bool requestIfNeeded = false}) async {
    if (!Platform.isAndroid) return true;
    final int sdkInt = androidInfo?.version.sdkInt ?? 0;
    final Permission permission =
        sdkInt >= 33 ? Permission.audio : Permission.storage;
    if (await permission.isGranted) return true;
    if (!requestIfNeeded) return false;
    final status = await permission.request();
    return status == PermissionStatus.granted;
  }

  Future<void> _loadSongs({bool requestPermission = false}) async {
    setState(() {
      _isLoading = true;
      _permissionDenied = false;
    });

    final hasPermission =
        await _ensurePermission(requestIfNeeded: requestPermission);
    if (!hasPermission) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _permissionDenied = true;
        _allSongs = [];
        _filteredSongs = [];
      });
      return;
    }

    final files = await getDirectoryAudioFiles(widget.directory.uri);
    final entries = <_DirectoryAudioEntry>[];
    for (int i = 0; i < files.length; i++) {
      final file = files[i];
      final relPath = p.relative(file.path, from: widget.directory.uri);
      final relDir = p.dirname(relPath);
      final subfolder = relDir == '.' ? '' : relDir;
      final ext = p.extension(file.path).replaceFirst('.', '').toUpperCase();
      final title = p.basenameWithoutExtension(file.path);
      entries.add(
        _DirectoryAudioEntry(
          file: file,
          uri: file.uri.toString(),
          title: title.isEmpty ? p.basename(file.path) : title,
          format: ext,
          subfolder: subfolder,
          searchKey: relPath.toLowerCase(),
          trackNumber: i + 1,
        ),
      );
    }

    if (!mounted) return;
    setState(() {
      _allSongs = entries;
      _isLoading = false;
    });
    _applyFilter();
  }

  void _applyFilter() {
    final query = _searchController.text.trim().toLowerCase();
    setState(() {
      if (query.isEmpty) {
        _filteredSongs = List.of(_allSongs);
      } else {
        _filteredSongs = _allSongs
            .where((entry) => entry.searchKey.contains(query))
            .toList();
      }
    });
  }

  Future<void> _togglePreview(_DirectoryAudioEntry entry) async {
    if (_playingUri == entry.uri) {
      await RingtonePlayer.stop();
    } else {
      await RingtonePlayer.playUri(entry.uri, loopMode: LoopMode.off);
    }
  }

  _DirectoryAudioEntry? get _currentlyPlayingEntry {
    if (_playingUri.isEmpty) return null;
    for (final entry in _allSongs) {
      if (entry.uri == _playingUri) return entry;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final l10n = AppLocalizations.of(context)!;
    final playingEntry = _currentlyPlayingEntry;
    final isFiltered = _searchController.text.trim().isNotEmpty;

    return Scaffold(
      appBar: AppTopBar(
        titleWidget: Expanded(
          child: Text(
            widget.directory.name,
            style: textTheme.titleMedium?.copyWith(
              color: colorScheme.onBackground.withOpacity(0.8),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => _loadSongs(requestPermission: true),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!_isLoading && !_permissionDenied) ...[
                  Text(
                    isFiltered
                        ? l10n.folderSongsFilteredCount(
                            _filteredSongs.length,
                            _allSongs.length,
                          )
                        : l10n.folderSongsCount(_allSongs.length),
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  widget.directory.uri,
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onBackground.withOpacity(0.6),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (!_permissionDenied && _allSongs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: CardContainer(
                child: TextField(
                  controller: _searchController,
                  style: textTheme.bodyLarge,
                  decoration: InputDecoration(
                    filled: false,
                    hintText: l10n.searchSongsHint,
                    hintStyle: textTheme.bodyLarge?.copyWith(
                      color: colorScheme.onSurface.withOpacity(0.5),
                    ),
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: isFiltered
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => _searchController.clear(),
                          )
                        : null,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                  ),
                ),
              ),
            ),
          Expanded(
            child: _buildBody(context, l10n, colorScheme, textTheme),
          ),
          if (playingEntry != null)
            Container(
              decoration: BoxDecoration(
                color: colorScheme.surface,
                border: Border(
                  top: BorderSide(
                    color: colorScheme.outline.withOpacity(0.2),
                  ),
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    Icon(
                      Icons.graphic_eq_rounded,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        playingEntry.title,
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.stop_rounded,
                        color: colorScheme.primary,
                      ),
                      onPressed: () => RingtonePlayer.stop(),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_permissionDenied) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.folder_off_rounded,
                size: 48,
                color: colorScheme.onBackground.withOpacity(0.5),
              ),
              const SizedBox(height: 12),
              Text(
                l10n.storagePermissionRequired,
                style: textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => _loadSongs(requestPermission: true),
                child: Text(l10n.grantPermissionButton),
              ),
            ],
          ),
        ),
      );
    }

    if (_allSongs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.music_off_rounded,
                size: 48,
                color: colorScheme.onBackground.withOpacity(0.5),
              ),
              const SizedBox(height: 12),
              Text(
                l10n.noSongsInFolder,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onBackground.withOpacity(0.7),
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    if (_filteredSongs.isEmpty) {
      return Center(
        child: Text(
          l10n.noMatchingSongs,
          style: textTheme.bodyMedium?.copyWith(
            color: colorScheme.onBackground.withOpacity(0.7),
          ),
        ),
      );
    }

    return Scrollbar(
      controller: _scrollController,
      thumbVisibility: _filteredSongs.length > 20,
      child: ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        itemCount: _filteredSongs.length,
        itemBuilder: (context, index) {
          final entry = _filteredSongs[index];
          final isPlaying = _playingUri == entry.uri;
          final subtitleParts = <String>[
            '#${entry.trackNumber}',
            if (entry.format.isNotEmpty) entry.format,
            if (entry.subfolder.isNotEmpty) entry.subfolder,
          ];

          return CardContainer(
            isSelected: isPlaying,
            onTap: () => _togglePreview(entry),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(
                    isPlaying
                        ? Icons.pause_circle_filled_rounded
                        : Icons.play_arrow_rounded,
                    color: colorScheme.primary,
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.title,
                          style: textTheme.bodyLarge?.copyWith(
                            color: isPlaying ? colorScheme.primary : null,
                            fontWeight:
                                isPlaying ? FontWeight.w600 : FontWeight.normal,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitleParts.join(' · '),
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurface.withOpacity(0.6),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
