import 'package:flutter/material.dart';

/// Reusable app logo widget.
///
/// It tries to load `assets/logo.png`. If the asset is missing or fails to
/// load, it falls back to a simple circle avatar with an icon and the app
/// name to avoid a blank area.
class AppLogo extends StatelessWidget {
  final double size;
  final bool showText;
  final Color? tintColor;

  const AppLogo({
    super.key,
    this.size = 100,
    this.showText = false,
    this.tintColor,
  });

  @override
  Widget build(BuildContext context) {
    final logoImage = Image.asset(
      'assets/logo.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (context, error, stackTrace) {
        return CircleAvatar(
          radius: size / 2,
          backgroundColor: const Color(0xFFDDEBFF),
          child: Icon(
            Icons.local_florist,
            size: size * 0.5,
            color: Colors.grey.shade700,
          ),
        );
      },
    );

    final logo = tintColor == null
        ? logoImage
        : ColorFiltered(
            colorFilter: ColorFilter.mode(tintColor!, BlendMode.srcIn),
            child: logoImage,
          );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        logo,
        if (showText) ...[
          const SizedBox(height: 8),
          const Text(
            'Tilapia Manager',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ]
      ],
    );
  }
}
