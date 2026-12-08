import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../domain/passport_stamp.dart';
import 'stamp_view.dart';

/// The main stamp in the centre with the spot seals in a ring around it.
class StampCluster extends StatelessWidget {
  const StampCluster({super.key, required this.stamp, this.onOpen});

  final PassportStamp stamp;
  final VoidCallback? onOpen;

  static const _seal = 74.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final side = math.min(width, height);
        final spots = stamp.spots;

        if (spots.isEmpty) {
          return Center(
            child: GestureDetector(
              onTap: onOpen,
              child: StampView(stamp: stamp, size: math.min(220.0, side * 0.8)),
            ),
          );
        }

        final ring = math.max(_seal, side / 2 - _seal / 2 - 4);
        final main = (2 * (ring - _seal / 2 - 6)).clamp(80.0, 200.0);
        final centre = Offset(width / 2, height / 2);
        return Stack(
          children: [
            for (var i = 0; i < spots.length; i++)
              Positioned(
                left:
                    centre.dx +
                    math.cos(-math.pi / 2 + 2 * math.pi * i / spots.length) *
                        ring -
                    _seal / 2,
                top:
                    centre.dy +
                    math.sin(-math.pi / 2 + 2 * math.pi * i / spots.length) *
                        ring -
                    _seal / 2,
                width: _seal,
                height: _seal,
                child: Center(
                  child: SpotSealView(
                    spot: spots[i],
                    stamp: stamp.stampFor(spots[i].id),
                    size: _seal,
                  ),
                ),
              ),
            Positioned.fill(
              child: Center(
                child: GestureDetector(
                  onTap: onOpen,
                  child: StampView(stamp: stamp, size: main),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
