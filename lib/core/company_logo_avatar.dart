import 'package:flutter/material.dart';

import 'company_logo.dart';

/// Logo de la empresa en un recuadro de esquinas redondeadas (reducido y
/// cacheado por `loadCompanyLogo`). El lado mide `radius * 2`; la imagen va
/// centrada dentro, con un margen parejo y sin recortarse (contain). Mientras
/// carga o si no hay logo, muestra [fallback] (p. ej. la inicial del usuario).
class CompanyLogoAvatar extends StatelessWidget {
  final String? logoUrl;
  final double radius;
  final Widget fallback;

  const CompanyLogoAvatar({
    super.key,
    required this.logoUrl,
    required this.fallback,
    this.radius = 24,
  });

  @override
  Widget build(BuildContext context) {
    final side = radius * 2;
    final corner = BorderRadius.circular(radius * 0.45);
    final scheme = Theme.of(context).colorScheme;

    return FutureBuilder(
      future: loadCompanyLogo(logoUrl),
      builder: (context, snap) {
        final bytes = snap.data;
        final hasLogo = bytes != null && bytes.isNotEmpty;
        return Container(
          width: side,
          height: side,
          alignment: Alignment.center,
          // El margen va DENTRO del recuadro: la imagen ocupa el resto y
          // queda centrada (antes sumaba al tamaño y se corría).
          padding: EdgeInsets.all(hasLogo ? radius * 0.14 : 0),
          decoration: BoxDecoration(
            color: hasLogo ? Colors.white : scheme.primaryContainer,
            borderRadius: corner,
            border: Border.all(color: Colors.black12),
          ),
          clipBehavior: Clip.antiAlias,
          child: hasLogo
              ? Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  alignment: Alignment.center,
                  gaplessPlayback: true,
                )
              : DefaultTextStyle.merge(
                  style: TextStyle(color: scheme.onPrimaryContainer),
                  child: fallback,
                ),
        );
      },
    );
  }
}
