import 'package:flutter/material.dart';
import '../theme.dart';

/// Same animated background as the web login page: a faint drifting network
/// of connected dots (nodes pulse individually) plus a slow pulsing radial
/// glow, both centered behind the login card. Purely decorative — sits
/// behind the form content via a Stack.
///
/// Mirrors frontend/src/routes/login.tsx 1:1 — same node positions, same
/// edge list, same animation durations/curves — just re-expressed with
/// Flutter's CustomPainter + AnimationController instead of SVG + CSS
/// keyframes.
class LoginAnimatedBackground extends StatefulWidget {
  const LoginAnimatedBackground({super.key});

  @override
  State<LoginAnimatedBackground> createState() => _LoginAnimatedBackgroundState();
}

class _LoginAnimatedBackgroundState extends State<LoginAnimatedBackground>
    with TickerProviderStateMixin {
  // Mirrors NODES in login.tsx (680x640 viewBox coordinate space).
  static const List<Offset> _nodes = [
    Offset(80, 90), Offset(220, 60), Offset(360, 140), Offset(500, 70),
    Offset(620, 160), Offset(120, 260), Offset(300, 300), Offset(460, 260),
    Offset(600, 340), Offset(60, 420), Offset(240, 460), Offset(420, 420),
    Offset(560, 480), Offset(160, 560), Offset(380, 580), Offset(540, 600),
  ];

  // Mirrors EDGES in login.tsx.
  static const List<List<int>> _edges = [
    [0, 1], [1, 2], [2, 3], [3, 4], [0, 5], [1, 6], [2, 7], [3, 7], [4, 8],
    [5, 6], [6, 7], [7, 8], [5, 9], [6, 10], [7, 11], [8, 12], [9, 10],
    [10, 11], [11, 12], [10, 13], [11, 14], [12, 15], [13, 14], [14, 15],
  ];

  // network-drift: 18s ease-in-out infinite, alternating (0%,100% -> 50%)
  late final AnimationController _driftController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  )..repeat(reverse: true);

  // glow-pulse: 6s ease-in-out infinite, alternating
  late final AnimationController _glowController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  )..repeat(reverse: true);

  // node-pulse: 3.5s ease-in-out infinite, alternating, staggered per node
  late final AnimationController _nodeController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3500),
  )..repeat();

  @override
  void dispose() {
    _driftController.dispose();
    _glowController.dispose();
    _nodeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ClipRect(
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Pulsing radial glow behind everything — RadialGradient fading
            // to transparent mimics CSS's blur-3xl on a flat circle far
            // better than a solid-color circle would.
            AnimatedBuilder(
              animation: _glowController,
              builder: (context, child) {
                final t = Curves.easeInOut.transform(_glowController.value);
                final scale = 1.0 + 0.15 * t; // 1.0 -> 1.15
                final opacity = 0.6 + 0.3 * t; // 0.6 -> 0.9
                return Opacity(
                  opacity: opacity,
                  child: Transform.scale(
                    scale: scale,
                    child: Container(
                      width: 560,
                      height: 560,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            AppColors.primary.withValues(alpha: 0.35),
                            AppColors.primary.withValues(alpha: 0.18),
                            AppColors.primary.withValues(alpha: 0.0),
                          ],
                          stops: const [0.0, 0.5, 1.0],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            // Blur applied via a backdrop-ish large soft box; ImageFiltered
            // keeps this cheap relative to BackdropFilter over the whole
            // screen since it only wraps the glow circle above.
            // Network graph, drifting slowly.
            AnimatedBuilder(
              animation: Listenable.merge([_driftController, _nodeController]),
              builder: (context, child) {
                final driftT = Curves.easeInOut.transform(_driftController.value);
                final dx = -10 * driftT;
                final dy = 8 * driftT;
                return Transform.translate(
                  offset: Offset(dx, dy),
                  child: CustomPaint(
                    size: const Size(680, 640),
                    painter: _NetworkPainter(
                      nodes: _nodes,
                      edges: _edges,
                      color: AppColors.primary,
                      nodeAnimValue: _nodeController.value,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _NetworkPainter extends CustomPainter {
  final List<Offset> nodes;
  final List<List<int>> edges;
  final Color color;
  final double nodeAnimValue; // 0..1, loops continuously

  _NetworkPainter({
    required this.nodes,
    required this.edges,
    required this.color,
    required this.nodeAnimValue,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Scale the 680x640 design coordinates to fill the actual widget size,
    // matching the SVG's preserveAspectRatio="xMidYMid slice" behavior.
    final scaleX = size.width / 680;
    final scaleY = size.height / 640;
    final scale = scaleX > scaleY ? scaleX : scaleY;
    final offsetX = (size.width - 680 * scale) / 2;
    final offsetY = (size.height - 640 * scale) / 2;

    Offset scaled(Offset p) => Offset(p.dx * scale + offsetX, p.dy * scale + offsetY);

    final linePaint = Paint()
      ..color = color.withValues(alpha: 0.16)
      ..strokeWidth = 2.2 * scale;

    for (final e in edges) {
      canvas.drawLine(scaled(nodes[e[0]]), scaled(nodes[e[1]]), linePaint);
    }

    for (var i = 0; i < nodes.length; i++) {
      // Stagger: each node's phase offset mirrors animationDelay: (i % 8) * 0.4s
      // against a 3.5s cycle.
      final delayFraction = ((i % 8) * 0.4) / 3.5;
      final localT = (nodeAnimValue + delayFraction) % 1.0;
      // node-pulse alternates 0%,100% (opacity 0.4, r 3) -> 50% (opacity 1, r 4.5)
      final alternating = localT < 0.5 ? localT * 2 : (1 - localT) * 2;
      final eased = Curves.easeInOut.transform(alternating);
      // Baseline alpha boosted vs. the web's raw 0.4-1.0 range since a thin
      // 1px stroke/dot reads much fainter once composited in Flutter than
      // the same numbers do as SVG opacity.
      final opacity = 0.35 + 0.45 * eased;
      final radius = 5 + 2.5 * eased;

      final dotPaint = Paint()..color = color.withValues(alpha: opacity);
      canvas.drawCircle(scaled(nodes[i]), radius * scale, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _NetworkPainter oldDelegate) =>
      oldDelegate.nodeAnimValue != nodeAnimValue;
}