import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/models.dart';
import '../services/download_service.dart';
import '../services/playlist_importer.dart';
import '../state/app_controller.dart';
import 'import_dialog.dart';
import 'settings_page.dart';
import 'theme.dart';
import 'track_selection_dialog.dart';
import 'widgets.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.app});
  final AppController app;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  int page = 0;
  MusicSource? sourceFilter;
  String? selectedId;
  bool mobileSearchVisible = false;
  bool grid = true;
  bool alphabetical = false;
  AppController get app => widget.app;
  static const pageNames = ['Biblioteca', 'Descargas', 'Favoritos', 'Ajustes'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (app.startupNotice != null && mounted) message(app.startupNotice!);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 4)),
    );
  }

  Future<void> run(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      message(
        e is ImportFailure
            ? e.message
            : e is StateError
            ? e.message.toString()
            : 'No se pudo completar la acción. Inténtalo de nuevo.',
      );
    }
  }

  void navigate(int index) {
    setState(() {
      page = index;
      selectedId = null;
      sourceFilter = null;
      _search.clear();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void open(MusicPlaylist playlist) {
    setState(() => selectedId = playlist.id);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> importDialog() async {
    final playlist = await showDialog<MusicPlaylist>(
      context: context,
      builder: (_) => ImportDialog(app: app),
    );
    if (playlist != null && mounted) {
      await run(() async {
        await app.addPlaylist(playlist);
        setState(() {
          page = 0;
          selectedId = playlist.id;
          _search.clear();
        });
        message('Playlist añadida a tu biblioteca.');
      });
    }
  }

  Future<void> download(MusicPlaylist playlist) async {
    if (playlist.downloadableCount == 0) {
      open(playlist);
      message('Esta lista no contiene canciones disponibles para descargar.');
      return;
    }
    final tracks = await showDialog<List<Track>>(
      context: context,
      builder: (_) => TrackSelectionDialog(playlist: playlist),
    );
    if (!mounted || tracks == null || tracks.isEmpty) return;
    try {
      app.enqueue(playlist.copyWith(tracks: tracks));
      navigate(1);
    } catch (e) {
      message(e is StateError ? e.message.toString() : e.toString());
    }
  }

  void playPlaylist(MusicPlaylist playlist) {
    final available = playlist.tracks.where((t) => t.canDownload);
    if (available.isEmpty) {
      open(playlist);
      message('Esta lista no contiene audio disponible.');
      return;
    }
    unawaited(run(() => app.play(playlist, available.first)));
  }

  Future<void> remove(MusicPlaylist playlist) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Quitar de tu biblioteca?'),
        content: Text(
          '«${playlist.title}» se quitará de Listlike. Los archivos que ya guardaste seguirán en tu dispositivo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Conservar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Quitar playlist'),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      await run(() async {
        await app.removePlaylist(playlist);
        setState(() => selectedId = null);
        message('Playlist eliminada de la biblioteca.');
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final size = MediaQuery.sizeOf(context);
      final wide = size.width >= 900;
      final selected = app.playlists
          .where((p) => p.id == selectedId)
          .firstOrNull;
      return PopScope(
        canPop: selectedId == null && page == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (selectedId != null) {
            setState(() => selectedId = null);
          } else {
            navigate(0);
          }
        },
        child: Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      if (wide) sidebar(),
                      Expanded(
                        child: Column(
                          children: [
                            topbar(wide),
                            Expanded(
                              child: SelectionArea(
                                child: SingleChildScrollView(
                                  controller: _scroll,
                                  padding: EdgeInsets.fromLTRB(
                                    wide ? 38 : 20,
                                    wide ? 30 : 22,
                                    wide ? 38 : 20,
                                    36,
                                  ),
                                  child: Align(
                                    alignment: Alignment.topCenter,
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 1350,
                                      ),
                                      child: selected != null
                                          ? detail(selected, wide)
                                          : page == 1
                                          ? downloads(wide)
                                          : page == 3
                                          ? SettingsPage(
                                              app: app,
                                              onMessage: message,
                                            )
                                          : library(wide, favorites: page == 2),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                ListenableBuilder(
                  listenable: app.playerUpdates,
                  builder: (context, _) => PlayerBar(
                    app: app,
                    onFirstPlay: () {
                      final samples = app.playlists.where(
                        (p) => p.downloadableCount > 0,
                      );
                      if (samples.isNotEmpty) {
                        playPlaylist(samples.first);
                      } else {
                        message('Pega el enlace de una playlist para empezar.');
                      }
                    },
                  ),
                ),
                if (!wide)
                  NavigationBar(
                    height: 65,
                    backgroundColor: Palette.background,
                    indicatorColor: Palette.lightGreen,
                    selectedIndex: page,
                    onDestinationSelected: navigate,
                    labelBehavior:
                        NavigationDestinationLabelBehavior.alwaysShow,
                    destinations: const [
                      NavigationDestination(
                        icon: Icon(Icons.library_music_outlined),
                        selectedIcon: Icon(Icons.library_music_rounded),
                        label: 'Biblioteca',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.file_download_outlined),
                        selectedIcon: Icon(Icons.file_download_rounded),
                        label: 'Descargas',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.favorite_border_rounded),
                        selectedIcon: Icon(Icons.favorite_rounded),
                        label: 'Favoritos',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.tune_rounded),
                        label: 'Ajustes',
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget sidebar() => Container(
    width: 222,
    decoration: const BoxDecoration(
      color: Palette.sidebar,
      border: Border(right: BorderSide(color: Palette.border)),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: IntrinsicHeight(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(26, 34, 24, 44),
                  child: Row(
                    children: [
                      BrandMark(size: 34),
                      SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          'listlike',
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1.1,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(left: 29, bottom: 14),
                  child: SmallLabel('TU ESPACIO'),
                ),
                navItem(
                  0,
                  Icons.grid_view_rounded,
                  'Mi biblioteca',
                  count: app.playlists.length,
                ),
                navItem(
                  1,
                  Icons.file_download_outlined,
                  'Descargas',
                  count: app.jobs.where((j) => j.isActive).length,
                ),
                navItem(
                  2,
                  Icons.favorite_border_rounded,
                  'Favoritos',
                  count: app.playlists.where((p) => p.favorite).length,
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(29, 34, 20, 14),
                  child: SmallLabel('TUS PLATAFORMAS'),
                ),
                for (final source in MusicSource.values.take(3))
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 2,
                    ),
                    child: Material(
                      color: page == 0 && sourceFilter == source
                          ? Palette.lightGreen
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(9),
                        onTap: () {
                          navigate(0);
                          setState(() => sourceFilter = source);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              SourceIcon(source, size: 18),
                              const SizedBox(width: 12),
                              Text(
                                source.label,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Palette.ink,
                                ),
                              ),
                              const Spacer(),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 15,
                                color: Palette.muted.withValues(alpha: .6),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                const Spacer(),
                navItem(3, Icons.tune_rounded, 'Ajustes'),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget navItem(int index, IconData icon, String label, {int count = 0}) {
    final active = page == index && (index != 0 || sourceFilter == null);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      child: Material(
        color: active ? Palette.raised : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: () => navigate(index),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 19,
                  color: active ? Palette.green : Palette.muted,
                ),
                const SizedBox(width: 12),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: active ? Palette.green : Palette.muted,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                const Spacer(),
                if (count > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: active ? Palette.border : Palette.border,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      '$count',
                      style: const TextStyle(
                        fontSize: 9,
                        color: Palette.green,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget topbar(bool wide) => Container(
    height: wide ? 78 : 68,
    padding: EdgeInsets.symmetric(horizontal: wide ? 38 : 20),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: Palette.border)),
    ),
    child: Row(
      children: [
        if (wide) ...[
          const Text(
            'Inicio',
            style: TextStyle(fontSize: 11, color: Palette.muted),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 13),
            child: Text('/', style: TextStyle(color: Palette.border)),
          ),
          Text(
            selectedId == null ? pageNames[page] : 'Playlist',
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          ),
        ] else
          const Row(
            children: [
              BrandMark(size: 27),
              SizedBox(width: 8),
              Text(
                'listlike',
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.8,
                ),
              ),
            ],
          ),
        const Spacer(),
        if (!wide && (page == 0 || page == 2))
          IconButton(
            tooltip: 'Buscar en mi biblioteca',
            onPressed: () =>
                setState(() => mobileSearchVisible = !mobileSearchVisible),
            icon: const Icon(Icons.search_rounded, size: 21),
          ),
        if (wide && page != 3)
          SizedBox(
            width: 240,
            height: 36,
            child: TextField(
              controller: _search,
              onChanged: (_) {
                if (selectedId != null || page == 1) {
                  setState(() {
                    selectedId = null;
                    page = 0;
                  });
                } else {
                  setState(() {});
                }
              },
              decoration: InputDecoration(
                hintText: 'Buscar en tu biblioteca',
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  size: 18,
                  color: Palette.muted,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
                fillColor: Colors.transparent,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                suffixIcon: _search.text.isNotEmpty
                    ? IconButton(
                        tooltip: 'Borrar búsqueda',
                        onPressed: () {
                          _search.clear();
                          setState(() {});
                        },
                        icon: const Icon(Icons.close_rounded, size: 15),
                      )
                    : null,
              ),
            ),
          ),
        const SizedBox(width: 18),
        Tooltip(
          message: 'Solo en este dispositivo',
          child: Container(
            width: 7,
            height: 7,
            decoration: const BoxDecoration(
              color: Color(0xFF8DAB71),
              shape: BoxShape.circle,
            ),
          ),
        ),
        if (wide && MediaQuery.sizeOf(context).width >= 1150)
          const Padding(
            padding: EdgeInsets.only(left: 7, right: 19),
            child: Text(
              'Mi biblioteca',
              style: TextStyle(fontSize: 10, color: Palette.muted),
            ),
          ),
        const SizedBox(width: 12),
        InkWell(
          onTap: () => navigate(3),
          borderRadius: BorderRadius.circular(50),
          child: const CircleAvatar(
            radius: 17,
            backgroundColor: Palette.raised,
            child: Icon(
              Icons.person_outline_rounded,
              color: Palette.ink,
              size: 19,
            ),
          ),
        ),
      ],
    ),
  );

  Widget library(bool wide, {required bool favorites}) {
    final query = _search.text.trim().toLowerCase();
    final playlists = app.playlists
        .where(
          (p) =>
              (!favorites || p.favorite) &&
              (sourceFilter == null || p.source == sourceFilter) &&
              (query.isEmpty ||
                  p.title.toLowerCase().contains(query) ||
                  p.tracks.any(
                    (t) =>
                        '${t.title} ${t.artist}'.toLowerCase().contains(query),
                  )),
        )
        .toList();
    if (alphabetical) {
      playlists.sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    favorites ? 'Tus imprescindibles.' : 'Tu biblioteca.',
                    style: TextStyle(
                      fontSize: wide ? 35 : 29,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1.3,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    favorites
                        ? 'Tus playlists favoritas.'
                        : wide
                        ? 'Toda tu música en un solo lugar.'
                        : 'Tus playlists en un solo lugar.',
                    style: const TextStyle(
                      color: Palette.muted,
                      fontSize: 12,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (wide)
              OutlinedButton.icon(
                onPressed: importDialog,
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text(
                  'Importar playlist',
                  style: TextStyle(fontSize: 12),
                ),
              )
            else
              IconButton.filled(
                tooltip: 'Importar playlist',
                onPressed: importDialog,
                icon: const Icon(Icons.add_rounded),
                style: IconButton.styleFrom(backgroundColor: Palette.green),
              ),
          ],
        ),
        if (!wide && mobileSearchVisible) ...[
          const SizedBox(height: 20),
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Buscar canciones o playlists',
              prefixIcon: Icon(Icons.search_rounded, size: 20),
            ),
          ),
        ],
        const SizedBox(height: 28),
        if (!favorites &&
            query.isEmpty &&
            sourceFilter == null &&
            playlists.isNotEmpty) ...[
          featuredPlaylist(playlists.first, wide),
          const SizedBox(height: 24),
        ],
        if (!favorites) ...[importPanel(wide), const SizedBox(height: 30)],
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      favorites ? 'Guardadas para ti' : 'Tus playlists',
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Palette.lightGreen,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      '${playlists.length}',
                      style: const TextStyle(
                        fontSize: 10,
                        color: Palette.green,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuButton<bool>(
              tooltip: 'Ordenar playlists',
              initialValue: alphabetical,
              onSelected: (value) => setState(() => alphabetical = value),
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: false,
                  child: Text('Añadidas recientemente'),
                ),
                const PopupMenuItem(value: true, child: Text('Nombre: A → Z')),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    if (wide)
                      Text(
                        alphabetical ? 'Nombre A–Z' : 'Recientes',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Palette.muted,
                        ),
                      ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.swap_vert_rounded,
                      size: 16,
                      color: Palette.muted,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: Palette.border),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Row(
                children: [
                  viewButton(true, Icons.grid_view_rounded),
                  viewButton(false, Icons.view_list_outlined),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 17),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              filterChip(null, 'Todas'),
              for (final source in MusicSource.values)
                filterChip(source, source.label),
            ],
          ),
        ),
        const SizedBox(height: 23),
        if (playlists.isEmpty)
          EmptyState(
            icon: favorites
                ? Icons.favorite_border_rounded
                : Icons.library_music_outlined,
            title: query.isNotEmpty
                ? 'No encontramos esa canción'
                : sourceFilter != null
                ? 'Tu espacio para ${sourceFilter!.label}'
                : favorites
                ? 'Aquí van tus favoritas'
                : 'Tu biblioteca empieza contigo',
            message: query.isNotEmpty
                ? 'Prueba otro nombre o busca por artista.'
                : favorites
                ? 'Toca el corazón de una playlist para guardarla aquí.'
                : 'Importa tu primera playlist y empieza a darle forma a tu colección.',
            action: query.isNotEmpty
                ? TextButton(
                    onPressed: () {
                      _search.clear();
                      setState(() {});
                    },
                    child: const Text('Limpiar búsqueda'),
                  )
                : FilledButton.icon(
                    onPressed: importDialog,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Importar playlist'),
                  ),
          )
        else if (grid)
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 950
                  ? 4
                  : constraints.maxWidth >= 650
                  ? 3
                  : constraints.maxWidth >= 300
                  ? 2
                  : 1;
              final gap = wide ? 22.0 : 16.0;
              final width =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: 25,
                children: [
                  for (final playlist in playlists)
                    SizedBox(
                      width: width,
                      child: PlaylistCard(
                        playlist: playlist,
                        onOpen: () => open(playlist),
                        onFavorite: () =>
                            run(() => app.toggleFavorite(playlist)),
                        onDownload: () => download(playlist),
                        onPlay: () => playPlaylist(playlist),
                      ),
                    ),
                ],
              );
            },
          )
        else
          Column(
            children: [
              for (final playlist in playlists) playlistRow(playlist, wide),
            ],
          ),
      ],
    );
  }

  Widget viewButton(bool value, IconData icon) => SizedBox(
    width: 31,
    height: 30,
    child: IconButton(
      tooltip: value ? 'Ver cuadrícula' : 'Ver lista',
      padding: EdgeInsets.zero,
      iconSize: 15,
      onPressed: () => setState(() => grid = value),
      style: IconButton.styleFrom(
        backgroundColor: grid == value
            ? Palette.lightGreen
            : Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      icon: Icon(icon, color: grid == value ? Palette.green : Palette.muted),
    ),
  );

  Widget filterChip(MusicSource? source, String label) {
    final active = sourceFilter == source;
    return Padding(
      padding: const EdgeInsets.only(right: 9),
      child: FilterChip(
        selected: active,
        showCheckmark: false,
        onSelected: (_) => setState(() => sourceFilter = source),
        avatar: source == null ? null : SourceIcon(source, size: 13),
        label: Text(label),
        labelStyle: TextStyle(
          fontSize: 10,
          color: active ? Palette.green : Palette.muted,
          fontWeight: active ? FontWeight.w600 : FontWeight.w400,
        ),
        backgroundColor: Colors.transparent,
        selectedColor: Palette.lightGreen,
        side: BorderSide(color: active ? Colors.transparent : Palette.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  Widget featuredPlaylist(MusicPlaylist playlist, bool wide) => Container(
    width: double.infinity,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF343D35), Color(0xFF202827), Color(0xFF171B20)],
      ),
      borderRadius: BorderRadius.circular(14),
    ),
    child: InkWell(
      onTap: () => open(playlist),
      child: Padding(
        padding: EdgeInsets.all(wide ? 22 : 16),
        child: Row(
          children: [
            CoverImage(
              playlist.cover,
              width: wide ? 148 : 96,
              height: wide ? 148 : 96,
              radius: 8,
            ),
            SizedBox(width: wide ? 24 : 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'EN TU BIBLIOTECA',
                    style: TextStyle(
                      fontSize: 10,
                      letterSpacing: 1.1,
                      color: Color(0xFFC8D1C5),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    playlist.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: wide ? 25 : 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${playlist.tracks.length} canciones · ${playlist.isDemo ? 'Sessions' : playlist.source.label}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFFB7C1B5),
                    ),
                  ),
                  if (wide) ...[
                    const SizedBox(height: 15),
                    FilledButton.icon(
                      onPressed: () => playPlaylist(playlist),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 19),
                      label: const Text('Reproducir'),
                    ),
                  ],
                ],
              ),
            ),
            if (!wide)
              IconButton.filled(
                tooltip: 'Escuchar ${playlist.title}',
                onPressed: () => playPlaylist(playlist),
                style: IconButton.styleFrom(
                  backgroundColor: Palette.green,
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.play_arrow_rounded),
              ),
          ],
        ),
      ),
    ),
  );

  Widget importPanel(bool wide) => Material(
    color: Palette.surface,
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      onTap: importDialog,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: Palette.lightGreen,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.add_link_rounded,
                size: 20,
                color: Palette.green,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Importa tu música',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 3),
                  Text(
                    'Spotify · YouTube Music · Deezer',
                    style: TextStyle(fontSize: 10, color: Palette.muted),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.arrow_forward_rounded,
              size: 19,
              color: Palette.muted,
            ),
          ],
        ),
      ),
    ),
  );

  Widget playlistRow(MusicPlaylist playlist, bool wide) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    decoration: BoxDecoration(
      color: Palette.surface,
      border: Border.all(color: Palette.border),
      borderRadius: BorderRadius.circular(10),
    ),
    child: ListTile(
      onTap: () => open(playlist),
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
      leading: CoverImage(playlist.cover, width: 48, height: 48, radius: 7),
      title: Text(
        playlist.title,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Text(
          '${playlist.tracks.length} canciones · ${playlist.isDemo ? 'Listlike Sessions' : playlist.source.label}',
          style: const TextStyle(fontSize: 10, color: Palette.muted),
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (wide)
            IconButton(
              tooltip: 'Favorito',
              onPressed: () => run(() => app.toggleFavorite(playlist)),
              icon: Icon(
                playlist.favorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                size: 19,
                color: Palette.green,
              ),
            ),
          IconButton(
            tooltip: 'Descargar playlist',
            onPressed: () => download(playlist),
            icon: const Icon(
              Icons.file_download_outlined,
              size: 20,
              color: Palette.green,
            ),
          ),
        ],
      ),
    ),
  );

  Widget detail(MusicPlaylist playlist, bool wide) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextButton.icon(
        onPressed: () => setState(() => selectedId = null),
        icon: const Icon(Icons.arrow_back_rounded, size: 17),
        label: const Text(
          'Volver a tu biblioteca',
          style: TextStyle(fontSize: 11),
        ),
      ),
      const SizedBox(height: 20),
      Flex(
        direction: wide ? Axis.horizontal : Axis.vertical,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CoverImage(
            playlist.cover,
            width: wide ? 182 : 148,
            height: wide ? 182 : 148,
            radius: 13,
          ),
          SizedBox(width: wide ? 28 : 0, height: wide ? 0 : 22),
          Flexible(
            flex: wide ? 1 : 0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SourceIcon(playlist.source, size: 15),
                    const SizedBox(width: 7),
                    SmallLabel(
                      playlist.isDemo
                          ? 'LISTLIKE SESSIONS · MUESTRA'
                          : playlist.source.label.toUpperCase(),
                    ),
                  ],
                ),
                const SizedBox(height: 15),
                Text(
                  playlist.title,
                  style: TextStyle(
                    fontSize: wide ? 33 : 27,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -1,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  playlist.description,
                  style: const TextStyle(
                    color: Palette.muted,
                    fontSize: 12,
                    height: 1.6,
                  ),
                ),
                const SizedBox(height: 15),
                Text(
                  '${playlist.tracks.length} canciones · ${playlist.downloadableCount} para descargar${playlist.durationSeconds > 0 ? ' · ${clockTime(playlist.durationSeconds)}' : ''}',
                  style: const TextStyle(fontSize: 11, color: Palette.muted),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 27),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilledButton.icon(
            onPressed: () => download(playlist),
            icon: const Icon(Icons.file_download_outlined, size: 18),
            label: const Text('Descargar playlist'),
          ),
          OutlinedButton.icon(
            onPressed: () => playPlaylist(playlist),
            icon: const Icon(Icons.play_arrow_rounded, size: 19),
            label: const Text('Escuchar'),
          ),
          IconButton(
            tooltip: playlist.favorite
                ? 'Quitar de favoritos'
                : 'Añadir a favoritos',
            onPressed: () => run(() => app.toggleFavorite(playlist)),
            icon: Icon(
              playlist.favorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              color: Palette.green,
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Opciones de playlist',
            onSelected: (value) {
              if (value == 'export') {
                run(() async {
                  if (await app.exportPlaylist(playlist)) {
                    message('Lista exportada en JSON.');
                  }
                });
              } else if (value == 'source') {
                run(() async {
                  if (!await launchUrl(
                    Uri.parse(playlist.sourceUrl!),
                    mode: LaunchMode.externalApplication,
                  )) {
                    message('No se pudo abrir el servicio.');
                  }
                });
              } else {
                remove(playlist);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'export',
                child: Text('Exportar lista en JSON'),
              ),
              if (playlist.sourceUrl != null)
                const PopupMenuItem(
                  value: 'source',
                  child: Text('Abrir en el servicio original'),
                ),
              const PopupMenuItem(
                value: 'remove',
                child: Text('Quitar de mi biblioteca'),
              ),
            ],
          ),
        ],
      ),
      const SizedBox(height: 23),
      if (playlist.isDemo)
        infoNote(
          'Música original de muestra: puedes escuchar y descargar estas tres piezas para probar Listlike.',
        )
      else if (playlist.source == MusicSource.spotify ||
          playlist.source == MusicSource.deezer)
        infoNote(
          'Lista de ${playlist.source.label}. El audio se busca en YouTube y puede ser otra versión. Las canciones sin una coincidencia cercana se omiten y se indican en el resultado.',
        )
      else if (playlist.source == MusicSource.youtube)
        infoNote(playlist.description),
      const SizedBox(height: 25),
      const Row(
        children: [
          SizedBox(
            width: 43,
            child: Text(
              '#',
              style: TextStyle(fontSize: 10, color: Palette.muted),
            ),
          ),
          Expanded(child: SmallLabel('CANCIÓN')),
          Text(
            'DURACIÓN',
            style: TextStyle(
              fontSize: 9,
              color: Palette.muted,
              letterSpacing: 1,
            ),
          ),
          SizedBox(width: 42),
        ],
      ),
      const SizedBox(height: 13),
      const Divider(height: 1),
      if (playlist.tracks.isEmpty)
        const EmptyState(
          icon: Icons.music_note_outlined,
          title: 'Esta playlist está vacía',
          message: 'No hay canciones disponibles para mostrar.',
        )
      else
        ...playlist.tracks.indexed.map(
          (entry) => trackRow(playlist, entry.$2, entry.$1, wide),
        ),
    ],
  );

  Widget infoNote(String text) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
    decoration: BoxDecoration(
      color: Palette.lightGreen.withValues(alpha: .6),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline_rounded, size: 17, color: Palette.green),
        const SizedBox(width: 11),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 11,
              color: Palette.green,
              height: 1.6,
            ),
          ),
        ),
      ],
    ),
  );

  Widget trackRow(
    MusicPlaylist playlist,
    Track track,
    int index,
    bool wide, {
    bool compact = false,
  }) {
    final active = app.currentTrack?.id == track.id;
    return Material(
      color: active
          ? Palette.lightGreen.withValues(alpha: .6)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: () => run(() => app.play(playlist, track)),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          decoration: const BoxDecoration(
            border: Border(
              bottom: BorderSide(color: Palette.border, width: .6),
            ),
          ),
          child: Row(
            children: [
              if (compact) ...[
                CoverImage(
                  track.coverUrl ?? playlist.cover,
                  width: 39,
                  height: 39,
                  radius: 6,
                ),
                const SizedBox(width: 14),
              ] else
                SizedBox(
                  width: 39,
                  child: active
                      ? const Icon(
                          Icons.graphic_eq_rounded,
                          size: 17,
                          color: Palette.green,
                        )
                      : Text(
                          '${index + 1}'.padLeft(2, '0'),
                          style: const TextStyle(
                            fontSize: 11,
                            color: Palette.muted,
                          ),
                        ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: active ? Palette.green : Palette.ink,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10,
                        color: Palette.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (wide) ...[
                const SizedBox(width: 15),
                SizedBox(
                  width: 160,
                  child: Text(
                    compact
                        ? playlist.title
                        : track.canDownload
                        ? (track.needsExtraction
                              ? 'Audio desde YouTube'
                              : 'Audio disponible')
                        : 'Solo referencia',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10, color: Palette.muted),
                  ),
                ),
              ],
              const SizedBox(width: 10),
              Text(
                track.durationSeconds > 0
                    ? clockTime(track.durationSeconds)
                    : '—',
                style: const TextStyle(fontSize: 10, color: Palette.muted),
              ),
              if (compact)
                IconButton(
                  tooltip: 'Reproducir ${track.title}',
                  onPressed: () => run(() => app.play(playlist, track)),
                  icon: Icon(
                    active && app.playing
                        ? Icons.graphic_eq_rounded
                        : Icons.play_arrow_rounded,
                    size: 18,
                    color: Palette.green,
                  ),
                )
              else
                PopupMenuButton<String>(
                  tooltip: 'Opciones de ${track.title}',
                  iconSize: 19,
                  onSelected: (value) {
                    run(() async {
                      if (!await launchUrl(
                        Uri.parse(track.sourceUrl!),
                        mode: LaunchMode.externalApplication,
                      )) {
                        message('No se pudo abrir la canción.');
                      }
                    });
                  },
                  itemBuilder: (_) => [
                    if (track.sourceUrl != null)
                      const PopupMenuItem(
                        value: 'source',
                        child: Text('Abrir en el servicio original'),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget downloads(bool wide) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Tus descargas.',
        style: TextStyle(
          fontSize: wide ? 35 : 29,
          fontWeight: FontWeight.w700,
          letterSpacing: -1.2,
        ),
      ),
      const SizedBox(height: 10),
      const Text(
        'Tus canciones guardadas y descargas en curso.',
        style: TextStyle(fontSize: 12, color: Palette.muted),
      ),
      const SizedBox(height: 28),
      infoNote(
        'Cada playlist tiene su carpeta en Descargas / Listlike. Las canciones aparecen conforme terminan y se conservan si cancelas. En Android puedes seguir usando otras aplicaciones durante la descarga.',
      ),
      const SizedBox(height: 24),
      if (app.jobs.isEmpty)
        EmptyState(
          icon: Icons.file_download_outlined,
          title: 'Tu próxima escapada empieza aquí',
          message: 'Pega una playlist, revisa las canciones y pulsa Descargar. Nosotros nos encargamos del resto.',
          action: FilledButton.icon(
            onPressed: () => navigate(0),
            icon: const Icon(Icons.library_music_outlined, size: 18),
            label: const Text('Ir a mi biblioteca'),
          ),
        )
      else
        ...app.jobs.map((job) => downloadRow(job, wide)),
    ],
  );

  Widget downloadRow(DownloadJob job, bool wide) {
    final status = switch (job.status) {
      DownloadStatus.queued => 'En cola',
      DownloadStatus.downloading => 'Descargando…',
      DownloadStatus.paused => 'Pausada',
      DownloadStatus.saved => 'Guardada',
      DownloadStatus.cancelled => 'Cancelada',
      DownloadStatus.failed => 'No se pudo descargar',
    };
    final buttons = Wrap(
      spacing: 8,
      children: [
        if (job.finishedTracks > 0 &&
            job.savedPath?.startsWith('Descargas/') == true)
          OutlinedButton.icon(
            onPressed: () => run(() => app.downloader.engine.openDownloads()),
            icon: const Icon(Icons.folder_open_rounded, size: 16),
            label: const Text(
              'Abrir Descargas',
              style: TextStyle(fontSize: 10),
            ),
          ),
        if (job.status == DownloadStatus.downloading &&
            app.downloader.engine.available)
          IconButton(
            tooltip: 'Pausar descarga',
            onPressed: () => run(() => app.setDownloadPaused(job, true)),
            icon: const Icon(Icons.pause_circle_outline_rounded, size: 21),
          ),
        if (job.status == DownloadStatus.paused)
          IconButton(
            tooltip: 'Reanudar descarga',
            onPressed: () => run(() => app.setDownloadPaused(job, false)),
            icon: const Icon(Icons.play_circle_outline_rounded, size: 21),
          ),
        if (job.isActive)
          IconButton(
            tooltip: 'Cancelar descarga',
            onPressed: () => app.cancelDownload(job),
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        if (job.status == DownloadStatus.failed ||
            job.status == DownloadStatus.cancelled ||
            job.status == DownloadStatus.saved)
          OutlinedButton.icon(
            onPressed: () => download(job.playlist),
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: Text(
              job.status == DownloadStatus.saved
                  ? 'Descargar de nuevo'
                  : 'Reintentar',
              style: const TextStyle(fontSize: 10),
            ),
          ),
      ],
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: EdgeInsets.all(wide ? 21 : 16),
      decoration: BoxDecoration(
        color: Palette.surface,
        border: Border.all(color: Palette.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              CoverImage(job.playlist.cover, width: 54, height: 54, radius: 8),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      job.playlist.title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      '$status · ${job.format.toUpperCase()} · ${job.finishedTracks}/${job.playlist.downloadableCount} canciones · ${(job.bytesReceived / (1024 * 1024)).toStringAsFixed(1)} MB',
                      style: TextStyle(
                        fontSize: 10,
                        color: job.status == DownloadStatus.failed
                            ? const Color(0xFFAD6248)
                            : Palette.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (wide) ...[const SizedBox(width: 16), buttons],
            ],
          ),
          if (!wide) ...[const SizedBox(height: 16), buttons],
          if (job.isActive) ...[
            const SizedBox(height: 17),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: job.status == DownloadStatus.queued
                    ? null
                    : job.progress,
                minHeight: 4,
                backgroundColor: Palette.lightGreen,
                color: Palette.green,
              ),
            ),
          ],
          if (job.error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                job.error!,
                style: const TextStyle(
                  fontSize: 11,
                  color: Color(0xFFFFA995),
                  height: 1.5,
                ),
              ),
            ),
          if (job.isActive &&
              job.status != DownloadStatus.paused &&
              job.phase != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                job.phase!,
                style: const TextStyle(fontSize: 11, color: Palette.muted),
              ),
            ),
          if (job.savedPath != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                job.savedPath!,
                style: const TextStyle(fontSize: 11, color: Palette.green),
              ),
            ),
        ],
      ),
    );
  }
}
