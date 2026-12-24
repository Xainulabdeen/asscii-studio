import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../studio_controller.dart';
import 'motion.dart';
import 'theme.dart';

/// Says that something was written to disk: a card with a parcel that drops in
/// and is ticked off for exports, a small slip in the corner for project saves.
class SavedPopup extends StatelessWidget {
  const SavedPopup({super.key, required this.studio});

  final StudioController studio;

  @override
  Widget build(BuildContext context) {
    final notice = studio.notice;
    return AnimatedSwitcher(
      duration: motionTime(context, 220),
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: [...previous, ?current],
      ),
      child: switch (notice) {
        null => const SizedBox.shrink(),
        (kind: SavedKind.project, path: _, detail: _, serial: _) => Align(
          key: ValueKey(notice.serial),
          alignment: Alignment.bottomRight,
          child: _Slip(studio: studio, notice: notice),
        ),
        _ => _Card(
          key: ValueKey(notice.serial),
          studio: studio,
          notice: notice,
        ),
      },
    );
  }
}

String _nameOf(String path) => path.split(RegExp(r'[\\/]')).last;

String _folderOf(String path) {
  final name = _nameOf(path);
  return path.substring(0, max(0, path.length - name.length - 1));
}

class _Card extends StatefulWidget {
  const _Card({super.key, required this.studio, required this.notice});

  final StudioController studio;
  final SavedNotice notice;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  /// The button Enter presses.
  final primary = FocusNode();

  /// A new burst of confetti each time the parcel is poked.
  late var burst = widget.notice.serial;
  var started = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) primary.requestFocus();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (started) return;
    started = true;
    stillness(context) ? controller.value = 1 : controller.forward();
  }

  @override
  void dispose() {
    controller.dispose();
    primary.dispose();
    super.dispose();
  }

  void poke() {
    if (stillness(context)) return;
    setState(() => burst++);
    controller.forward(from: 0.08);
  }

  @override
  Widget build(BuildContext context) {
    final studio = widget.studio;
    final notice = widget.notice;
    final path = notice.path;
    final title = switch (notice.kind) {
      SavedKind.video => 'VIDEO SAVED',
      SavedKind.picture => 'PICTURE SAVED',
      SavedKind.sound => 'SOUND SAVED',
      SavedKind.project => 'PROJECT SAVED',
    };

    return BlockSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: studio.dismissNotice,
        child: ColoredBox(
          color: Tokens.canvas.withValues(alpha: 0.82),
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: PopIn(
                child: GestureDetector(
                  // A click on the card itself does not close it.
                  onTap: () {},
                  child: Semantics(
                    scopesRoute: true,
                    namesRoute: true,
                    explicitChildNodes: true,
                    label: title,
                    child: Container(
                      width: 440,
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                      decoration: BoxDecoration(
                        color: Tokens.surface,
                        border: Border.all(color: Tokens.text, width: 1.5),
                        borderRadius: BorderRadius.circular(Tokens.radius),
                        boxShadow: const [
                          // A solid offset, like a drawing's second sheet.
                          BoxShadow(
                            color: Tokens.lineStrong,
                            offset: Offset(8, 8),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ExcludeSemantics(
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: GestureDetector(
                                onTap: poke,
                                child: SizedBox(
                                  height: 150,
                                  width: double.infinity,
                                  child: AnimatedBuilder(
                                    animation: controller,
                                    builder: (context, _) => CustomPaint(
                                      painter: _ParcelPainter(
                                        controller.value,
                                        burst,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          ScrambleText(
                            title,
                            style: labelStyle(
                              size: 20,
                              color: Tokens.text,
                              spacing: 4,
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (path != null) ...[
                            Text(
                              _nameOf(path),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: monoStyle(size: 13, color: Tokens.text),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _folderOf(path),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: monoStyle(),
                            ),
                          ] else
                            Text(
                              'In your browser\'s downloads.',
                              style: monoStyle(),
                            ),
                          if (notice.detail.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(notice.detail, style: monoStyle()),
                          ],
                          const SizedBox(height: 18),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              if (path != null) ...[
                                AsciiButton(
                                  notice.kind == SavedKind.picture
                                      ? 'OPEN'
                                      : 'PLAY',
                                  glyph: '|>',
                                  primary: true,
                                  focusNode: primary,
                                  onPressed: () {
                                    studio.openNotice();
                                    studio.dismissNotice();
                                  },
                                ),
                                AsciiButton(
                                  'SHOW IN FOLDER',
                                  onPressed: () {
                                    studio.openNotice(inFolder: true);
                                    studio.dismissNotice();
                                  },
                                ),
                              ],
                              AsciiButton(
                                'DONE',
                                hint: 'Esc',
                                focusNode: path == null ? primary : null,
                                onPressed: studio.dismissNotice,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An isometric parcel that falls, lands with a squash and gets a tick, while
/// characters burst out of it and fall back under gravity.
class _ParcelPainter extends CustomPainter {
  _ParcelPainter(this.t, this.burst);

  /// 0 to 1 over the whole animation.
  final double t;
  final int burst;

  static const _bits = ['*', '+', '#', '·', 'x', 'o'];
  static final _letters = <String, TextPainter>{};

  @override
  void paint(Canvas canvas, Size size) {
    const half = 46.0, rise = 26.0, tall = 34.0;
    final ground = Offset(size.width / 2, size.height - 24);

    // The fall takes the first quarter; it then settles like a spring.
    final fall = (t / 0.25).clamp(0.0, 1.0);
    final drop = (1 - fall * fall) * 80;
    final since = max(0.0, t - 0.25) * 1.6;
    final squash = t < 0.25 ? 0.0 : exp(-9 * since) * cos(26 * since) * 0.18;

    canvas.drawOval(
      Rect.fromCenter(
        center: ground + const Offset(0, 8),
        width: half * 2 * (0.5 + 0.5 * fall),
        height: rise * (0.4 + 0.4 * fall),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.08),
    );

    final wide = half * (1 + squash);
    final high = tall * (1 - squash);
    final base = ground + Offset(0, -drop);
    final lower = [
      base + Offset(-wide, -rise),
      base,
      base + Offset(wide, -rise),
    ];
    final upper = [for (final p in lower) p + Offset(0, -high)];
    final back = upper[1] + Offset(0, -rise * 2);

    void face(List<Offset> corners, Color fill) {
      final path = Path()..addPolygon(corners, true);
      canvas.drawPath(path, Paint()..color = fill);
      canvas.drawPath(
        path,
        Paint()
          ..color = Tokens.text
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..strokeJoin = StrokeJoin.round,
      );
    }

    face([lower[0], lower[1], upper[1], upper[0]], const Color(0xFF6E6E6E));
    face([lower[1], lower[2], upper[2], upper[1]], const Color(0xFF2E2E2E));
    face([upper[0], upper[1], upper[2], back], Tokens.text);

    // The tick is drawn stroke by stroke once the parcel has landed.
    final drawn = ((t - 0.3) / 0.2).clamp(0.0, 1.0);
    if (drawn > 0) {
      final centre = upper[1] + const Offset(0, -rise);
      final tick = Path()
        ..moveTo(centre.dx - 17, centre.dy - 1)
        ..lineTo(centre.dx - 5, centre.dy + 7)
        ..lineTo(centre.dx + 19, centre.dy - 9);
      for (final part in tick.computeMetrics()) {
        canvas.drawPath(
          part.extractPath(0, part.length * drawn),
          Paint()
            ..color = Tokens.canvas
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5.5
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      }
    }

    // Confetti, from the moment of landing.
    final time = (t - 0.27) * 1.6;
    if (time <= 0 || t >= 1) return;
    final random = Random(burst);
    final origin = upper[1] + const Offset(0, -rise);
    for (var i = 0; i < 26; i++) {
      final angle = -pi * (0.08 + 0.84 * random.nextDouble());
      final speed = 110 + random.nextDouble() * 150;
      final glyph = _bits[random.nextInt(_bits.length)];
      final at =
          origin +
          Offset(cos(angle), sin(angle)) * (speed * time) +
          Offset(0, 190 * time * time);
      final fade = (1 - (time / 1.1)).clamp(0.0, 1.0);
      if (fade <= 0) continue;
      final letter = _letters[glyph] ??= TextPainter(
        text: TextSpan(
          text: glyph,
          style: const TextStyle(
            fontFamily: Tokens.mono,
            fontFamilyFallback: Tokens.monoFallback,
            fontSize: 16,
            color: Tokens.text,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..scale(0.5 + 0.7 * fade);
      letter.paint(canvas, Offset(-letter.width / 2, -letter.height / 2));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ParcelPainter old) => old.t != t || old.burst != burst;
}

/// The small note for a project save. It leaves by itself.
class _Slip extends StatefulWidget {
  const _Slip({required this.studio, required this.notice});

  final StudioController studio;
  final SavedNotice notice;

  @override
  State<_Slip> createState() => _SlipState();
}

class _SlipState extends State<_Slip> {
  late final Timer leave;

  @override
  void initState() {
    super.initState();
    leave = Timer(const Duration(milliseconds: 2800), () {
      if (widget.studio.notice?.serial == widget.notice.serial) {
        widget.studio.dismissNotice();
      }
    });
  }

  @override
  void dispose() {
    leave.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final path = widget.notice.path;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 22, 42),
      child: PopIn(
        child: Semantics(
          liveRegion: true,
          child: GestureDetector(
            onTap: widget.studio.dismissNotice,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 340),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Tokens.text,
                borderRadius: BorderRadius.circular(Tokens.radius),
                boxShadow: const [
                  BoxShadow(color: Tokens.lineStrong, offset: Offset(5, 5)),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExcludeSemantics(
                    child: Text(
                      '[ok]',
                      style: monoStyle(size: 13, color: Tokens.canvas),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PROJECT SAVED',
                          style: labelStyle(size: 12, color: Tokens.canvas),
                        ),
                        if (path != null)
                          Text(
                            _nameOf(path),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: monoStyle(color: Tokens.canvas),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
