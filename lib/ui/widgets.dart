import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../domain/models.dart';
import '../state/app_controller.dart';
import 'theme.dart';

class SourceIcon extends StatelessWidget {
  const SourceIcon(
    this.source, {
    super.key,
    this.size = 17,
    this.monochrome = false,
  });
  final MusicSource source;
  final double size;
  final bool monochrome;
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _SourcePainter(source, monochrome),
  );
}

class _SourcePainter extends CustomPainter {
  _SourcePainter(this.source, this.monochrome);
  final MusicSource source;
  final bool monochrome;
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final color = monochrome
        ? Palette.green
        : switch (source) {
            MusicSource.spotify => const Color(0xFF1DB954),
            MusicSource.youtube => const Color(0xFFE64C45),
            MusicSource.deezer => const Color(0xFF9564CB),
            MusicSource.files => Palette.green,
          };
    final paint = Paint()..color = color;
    if (source == MusicSource.spotify) {
      canvas.drawCircle(Offset(s / 2, s / 2), s / 2, paint);
      paint
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * .075
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 3; i++) {
        final y = s * (.33 + i * .18);
        canvas.drawPath(
          Path()
            ..moveTo(s * (.23 + i * .025), y)
            ..quadraticBezierTo(
              s * .52,
              y - s * .09,
              s * (.79 - i * .04),
              y + s * .06,
            ),
          paint,
        );
      }
    } else if (source == MusicSource.youtube) {
      canvas.drawCircle(Offset(s / 2, s / 2), s / 2, paint);
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * .055
        ..color = Colors.white;
      canvas.drawCircle(Offset(s / 2, s / 2), s * .34, paint);
      paint.style = PaintingStyle.fill;
      canvas.drawPath(
        Path()
          ..moveTo(s * .43, s * .31)
          ..lineTo(s * .7, s * .5)
          ..lineTo(s * .43, s * .69)
          ..close(),
        paint,
      );
    } else if (source == MusicSource.deezer) {
      for (var i = 0; i < 5; i++) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              i * s * .205,
              s * (1 - [.4, .6, 1.0, .8, .5][i]),
              s * .13,
              s * [.4, .6, 1.0, .8, .5][i],
            ),
            Radius.circular(s * .04),
          ),
          paint,
        );
      }
    } else {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * .1
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(
        Path()
          ..moveTo(s * .48, s * .7)
          ..lineTo(s * .48, s * .23)
          ..lineTo(s * .85, s * .14)
          ..lineTo(s * .85, s * .6),
        paint,
      );
      paint.style = PaintingStyle.fill;
      canvas.drawOval(Rect.fromLTWH(s * .16, s * .62, s * .37, s * .27), paint);
      canvas.drawOval(Rect.fromLTWH(s * .53, s * .5, s * .37, s * .27), paint);
    }
  }

  @override
  bool shouldRepaint(_SourcePainter oldDelegate) =>
      oldDelegate.source != source || oldDelegate.monochrome != monochrome;
}

class VinylIllustration extends StatelessWidget {
  const VinylIllustration({super.key});
  @override
  Widget build(BuildContext context) => CustomPaint(painter: _VinylPainter());
}

class _VinylPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * .58, size.height * .51);
    final r = math.min(size.width * .38, size.height * .5);
    canvas.drawCircle(
      center + const Offset(0, 8),
      r,
      Paint()
        ..color = Palette.ink.withValues(alpha: .08)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    canvas.drawCircle(center, r, Paint()..color = const Color(0xFF34463A));
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .7
      ..color = const Color(0xFF607264);
    for (var i = 0; i < 13; i++) {
      canvas.drawCircle(center, r * (.42 + i * .041), p);
    }
    canvas.drawCircle(center, r * .32, Paint()..color = Palette.lime);
    canvas.drawCircle(
      center,
      r * .065,
      Paint()..color = const Color(0xFF34463A),
    );
    final label = TextPainter(
      text: const TextSpan(
        text: 'SIDE A',
        style: TextStyle(
          fontFamily: 'DM Sans',
          color: Palette.green,
          fontSize: 7,
          fontWeight: FontWeight.w700,
          letterSpacing: 2,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, center + Offset(-label.width / 2, -r * .2));
    canvas.save();
    canvas.translate(size.width * .20, size.height * .57);
    canvas.rotate(-.16);
    final sleeve = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: r * 1.12, height: r * 1.4),
      const Radius.circular(5),
    );
    canvas.drawRRect(sleeve, Paint()..color = const Color(0xFFD7DFC8));
    canvas.drawRRect(
      sleeve,
      Paint()
        ..color = const Color(0xFFBFCBAE)
        ..style = PaintingStyle.stroke,
    );
    final text = TextPainter(
      text: const TextSpan(
        text: 'good\nthings\ntake\ntime.',
        style: TextStyle(
          fontFamily: 'DM Sans',
          fontSize: 23,
          height: .95,
          color: Palette.green,
          fontWeight: FontWeight.w700,
          letterSpacing: -1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: r);
    text.paint(canvas, Offset(-r * .42, -r * .47));
    canvas.drawLine(
      Offset(-r * .42, r * .52),
      Offset(r * .42, r * .52),
      Paint()
        ..color = Palette.green
        ..strokeWidth = 1,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_VinylPainter oldDelegate) => false;
}

class PlaylistCard extends StatefulWidget {
  const PlaylistCard({
    super.key,
    required this.playlist,
    required this.onOpen,
    required this.onFavorite,
    required this.onDownload,
    required this.onPlay,
  });
  final MusicPlaylist playlist;
  final VoidCallback onOpen;
  final VoidCallback onFavorite;
  final VoidCallback onDownload;
  final VoidCallback onPlay;
  @override
  State<PlaylistCard> createState() => _PlaylistCardState();
}

class _PlaylistCardState extends State<PlaylistCard> {
  bool hovered = false;
  @override
  Widget build(BuildContext context) {
    final p = widget.playlist;
    return MouseRegion(
      onEnter: (_) => setState(() => hovered = true),
      onExit: (_) => setState(() => hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: hovered ? Palette.raised : Palette.surface,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Semantics(
                    button: true,
                    label: 'Abrir ${p.title}',
                    child: Material(
                      color: Palette.lightGreen,
                      borderRadius: BorderRadius.circular(13),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: widget.onOpen,
                        child: AnimatedScale(
                          scale: hovered ? 1.035 : 1,
                          duration: const Duration(milliseconds: 240),
                          child: CoverImage(p.cover, radius: 0),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 11,
                    left: 11,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .72),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SourceIcon(p.source, size: 12),
                          const SizedBox(width: 5),
                          Text(
                            p.isDemo ? 'SESSIONS' : p.source.label,
                            style: const TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              letterSpacing: .8,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    top: 7,
                    right: 7,
                    child: IconButton.filledTonal(
                      tooltip: p.favorite
                          ? 'Quitar de favoritos'
                          : 'Añadir a favoritos',
                      onPressed: widget.onFavorite,
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black.withValues(alpha: .68),
                        foregroundColor: p.favorite
                            ? Palette.green
                            : Palette.ink,
                        minimumSize: const Size(32, 32),
                        padding: const EdgeInsets.all(7),
                      ),
                      iconSize: 16,
                      icon: Icon(
                        p.favorite
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                      ),
                    ),
                  ),
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: AnimatedOpacity(
                      opacity: hovered ? 1 : .96,
                      duration: const Duration(milliseconds: 180),
                      child: IconButton.filled(
                        tooltip: 'Escuchar ${p.title}',
                        onPressed: widget.onPlay,
                        style: IconButton.styleFrom(
                          backgroundColor: Palette.green,
                          foregroundColor: Colors.black,
                          minimumSize: const Size(39, 39),
                        ),
                        iconSize: 24,
                        icon: const Icon(Icons.play_arrow_rounded),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 13),
            InkWell(
              onTap: widget.onOpen,
              child: Text(
                p.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.3,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${p.tracks.length} canciones · ${p.isDemo ? 'Muestra original' : p.source.label}',
                    style: const TextStyle(fontSize: 11, color: Palette.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                SizedBox(
                  width: 28,
                  height: 26,
                  child: IconButton(
                    tooltip: 'Descargar ${p.title}',
                    padding: EdgeInsets.zero,
                    iconSize: 19,
                    onPressed: widget.onDownload,
                    icon: const Icon(
                      Icons.file_download_outlined,
                      color: Palette.green,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class PlayerBar extends StatelessWidget {
  const PlayerBar({super.key, required this.app, required this.onFirstPlay});
  final AppController app;
  final VoidCallback onFirstPlay;
  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final track = app.currentTrack;
    final total = app.duration.inMilliseconds.toDouble();
    final play = IconButton.filled(
      tooltip: app.playing ? 'Pausar' : 'Reproducir',
      onPressed: app.playerLoading
          ? null
          : track == null
          ? onFirstPlay
          : app.togglePlayback,
      style: IconButton.styleFrom(
        backgroundColor: Palette.green,
        foregroundColor: Colors.black,
        minimumSize: const Size(40, 40),
      ),
      icon: app.playerLoading
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(app.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
    );
    return Container(
      height: wide ? 88 : 72,
      decoration: const BoxDecoration(
        color: Palette.surface,
        border: Border(top: BorderSide(color: Palette.border)),
      ),
      padding: EdgeInsets.symmetric(horizontal: wide ? 30 : 18),
      child: Row(
        children: [
          CoverImage(
            track?.coverUrl ??
                app.currentPlaylist?.cover ??
                'assets/images/coast.jpg',
            width: wide ? 52 : 42,
            height: wide ? 52 : 42,
            radius: 8,
          ),
          const SizedBox(width: 13),
          Expanded(
            flex: wide ? 3 : 1,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track?.title ?? 'Elige una canción',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  app.playbackError ?? track?.artist ?? 'Tu reproductor',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: app.playbackError == null
                        ? Palette.muted
                        : Colors.red.shade700,
                  ),
                ),
              ],
            ),
          ),
          if (wide)
            Expanded(
              flex: 5,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: 'Anterior',
                        onPressed: track == null ? null : () => app.skip(-1),
                        icon: const Icon(Icons.skip_previous_rounded),
                        iconSize: 23,
                      ),
                      const SizedBox(width: 10),
                      play,
                      const SizedBox(width: 10),
                      IconButton(
                        tooltip: 'Siguiente',
                        onPressed: track == null ? null : () => app.skip(1),
                        icon: const Icon(Icons.skip_next_rounded),
                        iconSize: 23,
                      ),
                      IconButton(
                        tooltip: 'Repetir canción',
                        onPressed: app.toggleRepeat,
                        icon: Icon(
                          Icons.repeat_rounded,
                          size: 17,
                          color: app.repeat ? Palette.green : Palette.muted,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(
                    height: 23,
                    child: Row(
                      children: [
                        Text(
                          clockTime(app.position.inSeconds),
                          style: const TextStyle(
                            fontSize: 9,
                            color: Palette.muted,
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            value: app.position.inMilliseconds.toDouble().clamp(
                              0,
                              total > 0 ? total : 1,
                            ),
                            max: total > 0 ? total : 1,
                            onChanged: total > 0 ? app.seek : null,
                          ),
                        ),
                        Text(
                          clockTime(app.duration.inSeconds),
                          style: const TextStyle(
                            fontSize: 9,
                            color: Palette.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )
          else ...[
            const SizedBox(width: 12),
            play,
            IconButton(
              tooltip: 'Siguiente',
              onPressed: track == null ? null : () => app.skip(1),
              icon: const Icon(Icons.skip_next_rounded),
            ),
          ],
          if (wide)
            Expanded(
              flex: 3,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  const Icon(
                    Icons.volume_up_outlined,
                    size: 18,
                    color: Palette.muted,
                  ),
                  SizedBox(
                    width: 105,
                    child: Slider(value: app.volume, onChanged: app.setVolume),
                  ),
                  const SizedBox(width: 16),
                  if (MediaQuery.sizeOf(context).width >= 1250)
                    const SmallLabel('LISTLIKE'),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
