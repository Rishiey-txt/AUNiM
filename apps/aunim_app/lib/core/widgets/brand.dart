import 'package:flutter/material.dart';

import '../theme.dart';

export 'companion_avatar.dart';

/// AUNiM mark: a clear voice signal that remains legible at small sizes.
class AunimLogo extends StatelessWidget {
  const AunimLogo({super.key, this.size = 36});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: Image.asset(
          'assets/images/aunim_mark.png',
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
        ),
      );
}

class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 22, this.tagline});
  final double size;
  final String? tagline;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      AunimLogo(size: size * 1.5),
      SizedBox(width: size * 0.4),
      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text('AUNiM',
            style: TextStyle(
                fontFamily: 'Nunito', fontSize: size, fontWeight: FontWeight.w800, color: AppColors.orange, height: 1.1)),
        if (tagline != null)
          Text(tagline!, style: TextStyle(fontSize: size * 0.5, color: context.inkSoft, fontFamily: 'Nunito')),
      ]),
    ]);
  }
}
