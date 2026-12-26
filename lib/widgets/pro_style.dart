import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:invoiceo/l10n/app_localizations.dart';
import 'package:invoiceo/services/pro_offer_service.dart';

/// The look shared by the Pro window, the Pro pages and their menu tag. The
/// two fonts are the website's; other scripts fall back to the app's own.
class ProStyle {
  ProStyle._();

  static const _fallback = [
    'ManropeExt',
    'NotoSansDevanagari',
    'NotoSansTamil',
    'NotoSerifTibetan',
  ];

  static const gold = Color(0xFFFFD873);

  static TextStyle text(double size,
          {int weight = 500, Color? color, double height = 1.5, double spacing = 0}) =>
      TextStyle(
        fontFamily: 'Manrope',
        fontFamilyFallback: _fallback,
        fontVariations: [FontVariation('wght', weight.toDouble())],
        fontWeight: FontWeight.values[(weight ~/ 100) - 1],
        fontSize: size,
        height: height,
        letterSpacing: spacing,
        color: color,
      );

  /// Tamil and Hindi letters are taller than Latin ones: give them [height].
  static TextStyle heading(double size, {Color? color, double height = 1.1}) =>
      TextStyle(
        fontFamily: 'Fraunces',
        fontFamilyFallback: _fallback,
        fontVariations: [
          const FontVariation('wght', 700),
          FontVariation('opsz', size.clamp(9, 144)),
        ],
        fontWeight: FontWeight.w700,
        fontSize: size,
        height: height,
        letterSpacing: size * -0.015,
        color: color,
      );
}

/// The gold PRO tag beside a menu item and in the pages' top bar.
class ProTag extends StatelessWidget {
  const ProTag({super.key, this.size = 10});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: size * .75, vertical: size * .3),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: [Color(0xFFFFE08A), Color(0xFFF2B21B)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(size * 2),
        ),
        child: Text(
          'PRO', // part of the product's name: the same in every language
          textScaler: TextScaler.noScaling,
          style: ProStyle.text(size,
              weight: 800,
              height: 1.2,
              spacing: size * .06,
              color: const Color(0xFF5B3A00)),
        ),
      );
}

/// The purple, blue and teal ground of the Pro window and the Suppliers page.
class ProBackdrop extends StatelessWidget {
  const ProBackdrop(
      {super.key, required this.radius, this.width, this.shadow, required this.child});

  final double radius;
  final double? width;
  final BoxShadow? shadow;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [if (shadow != null) shadow!],
          gradient: const LinearGradient(
            begin: Alignment(-.62, -1),
            end: Alignment(.62, 1),
            colors: [Color(0xFF5A3FD0), Color(0xFF2453DC), Color(0xFF0B6F8F)],
            stops: [0, .48, 1],
          ),
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: Colors.white.withValues(alpha: .22)),
        ),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment.topLeft,
              radius: .9,
              colors: [Color(0x80C084FC), Color(0x00C084FC)],
              stops: [0, .8],
            ),
          ),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.topRight,
                radius: .9,
                colors: [Color(0x5767E8F9), Color(0x0067E8F9)],
                stops: [0, .8],
              ),
            ),
            child: child,
          ),
        ),
      );
}

/// The gold label beside the icon: "New · Launch price".
class ProPill extends StatelessWidget {
  const ProPill(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
        decoration: BoxDecoration(
          gradient:
              const LinearGradient(colors: [ProStyle.gold, Color(0xFFFFB938)]),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(text,
            style: ProStyle.text(13.5,
                weight: 800, height: 1.4, color: const Color(0xFF4A2C00))),
      );
}

/// The later price, struck out.
class ProOldPrice extends StatelessWidget {
  const ProOldPrice(this.price, {super.key, required this.size, this.color});

  final String price;
  final double size;

  /// Pink on the coloured ground when not given.
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(price,
      style: ProStyle.text(size,
              weight: 800, height: 1.1, color: color ?? const Color(0xFFFFC2CA))
          .copyWith(
              decoration: TextDecoration.lineThrough,
              decorationThickness: 2.4,
              decorationColor: color ?? const Color(0xFFFF7285)));
}

/// What a sample shop owes one supplier, as a paper slip over the picture.
class ProSlip extends StatelessWidget {
  const ProSlip({super.key, required this.width, required this.angle, this.small = false});

  final double width;
  final double angle;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final size = small ? 14.0 : 15.0;
    Widget row(String label, String value, Color color) => Padding(
          padding: EdgeInsets.symmetric(vertical: small ? 1.5 : 3),
          child: Row(children: [
            Expanded(
                child: Text(label,
                    style: ProStyle.text(size, color: const Color(0xFFC9D8F5)))),
            Text(value, style: ProStyle.text(size, weight: 700, color: color)),
          ]),
        );
    return Transform.rotate(
      angle: angle,
      child: Container(
        width: width,
        padding: EdgeInsets.symmetric(
            horizontal: small ? 18 : 22, vertical: small ? 14 : 18),
        decoration: BoxDecoration(
          color: const Color(0xFF14234A),
          borderRadius: BorderRadius.circular(18),
          boxShadow: const [
            BoxShadow(color: Color(0x99060C2C), blurRadius: 50, offset: Offset(0, 24)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sakthi Computers Wholesale', // sample shop, as in the picture
                style: ProStyle.text(small ? 14.5 : 15.5,
                    weight: 700, spacing: small ? -.2 : 0, color: Colors.white)),
            SizedBox(height: small ? 5 : 8),
            row(l10n.proSlipBought, '157,223', Colors.white),
            row(l10n.proSlipPaid, '−109,148', const Color(0xFF7BE0BD)),
            row(l10n.proSlipReturned, '−9,735', const Color(0xFF7BE0BD)),
            Padding(
              padding: EdgeInsets.symmetric(vertical: small ? 6 : 8),
              child: const Divider(height: 1, color: Color(0x61C9D8F5)),
            ),
            Row(children: [
              Expanded(
                  child: Text(l10n.proSlipOwe,
                      style: ProStyle.text(size, weight: 700, color: Colors.white))),
              Text('Rs. 38,340',
                  style: ProStyle.text(small ? 21 : 24,
                      weight: 800, height: 1.2, color: const Color(0xFFFFC38A))),
            ]),
          ],
        ),
      ),
    );
  }
}

void openProSite(String url) =>
    launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

/// "Get Pro for ₹99"; with no offer the website shows what Pro costs that day.
class ProBuyButton extends StatelessWidget {
  const ProBuyButton(
      {super.key, required this.offer, required this.ready, this.height = 52, this.side = 28});

  final ProOffer? offer;

  /// Off until the offer has been read, so it never opens the wrong page.
  final bool ready;
  final double height;
  final double side;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return FilledButton(
      onPressed: !ready
          ? null
          : () => openProSite(
              offer != null ? ProOfferService.buyUrl : ProOfferService.moreUrl),
      style: FilledButton.styleFrom(
        minimumSize: Size(0, height),
        padding: EdgeInsets.symmetric(horizontal: side, vertical: 10),
        backgroundColor: const Color(0xFF128541),
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
      child: Text(offer != null ? l10n.proGet(offer!.price) : l10n.proSeePrice,
          textAlign: TextAlign.center,
          style: ProStyle.text(17, weight: 800, height: 1.3, color: Colors.white)),
    );
  }
}

/// "See everything in Pro", on the coloured ground.
class ProMoreButton extends StatelessWidget {
  const ProMoreButton({super.key});

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: () => openProSite(ProOfferService.moreUrl),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
          foregroundColor: Colors.white,
          backgroundColor: Colors.white.withValues(alpha: .1),
          side: BorderSide(color: Colors.white.withValues(alpha: .55), width: 1.4),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        ),
        child: Text(AppLocalizations.of(context)!.proSeeEverything,
            textAlign: TextAlign.center,
            style: ProStyle.text(15.5, weight: 700, height: 1.3, color: Colors.white)),
      );
}
