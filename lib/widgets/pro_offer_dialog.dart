import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:invoiceo/l10n/app_localizations.dart';
import 'package:invoiceo/services/pro_offer_service.dart';
import 'package:invoiceo/utils/pro_offer_date.dart';
import 'package:invoiceo/widgets/pro_style.dart';

/// "Invoiceo Pro is here": the same window as on the website's download page.
/// The dashboard shows it once a day, to an admin, while the launch price is on.
class ProOfferDialog extends StatelessWidget {
  const ProOfferDialog({super.key, required this.offer});

  final ProOffer offer;

  static Future<void> show(BuildContext context, ProOffer offer) =>
      showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
        barrierColor: const Color(0xA80E082C),
        transitionDuration: const Duration(milliseconds: 280),
        pageBuilder: (_, __, ___) => ProOfferDialog(offer: offer),
        transitionBuilder: (_, animation, __, child) {
          final curve =
              CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curve,
            child: ScaleTransition(
                scale: Tween(begin: .97, end: 1.0).animate(curve), child: child),
          );
        },
      );

  void _open(BuildContext context, String url) {
    launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 900;
      final short = box.maxHeight < 700;
      final words = _words(context, short: short, wide: wide);
      final card = ProBackdrop(
        width: wide ? 940 : 500,
        radius: 30,
        shadow: const BoxShadow(
            color: Color(0x99050028), blurRadius: 80, offset: Offset(0, 36)),
        child: Stack(
              children: [
                // The words set the card's height; the picture fills the rest.
                if (wide) ...[
                  const Positioned(
                      left: 490, right: 0, top: 0, bottom: 0, child: _Picture()),
                  SizedBox(width: 490, child: words),
                ] else
                  words,
                Positioned(
                  top: 18,
                  right: 18,
                  child: IconButton(
                    key: const ValueKey('proOfferClose'),
                    tooltip: AppLocalizations.of(context)!.actionClose,
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      fixedSize: const Size.square(44),
                      backgroundColor: const Color(0x6B142878),
                      hoverColor: const Color(0x66142878),
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.close_rounded, size: 22),
                  ),
                ),
              ],
            ),
      );
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Semantics(
            scopesRoute: true,
            explicitChildNodes: true,
            namesRoute: true,
            label: AppLocalizations.of(context)!.proOfferTitle,
            child: Material(type: MaterialType.transparency, child: card),
          ),
        ),
      );
    });
  }

  Widget _words(BuildContext context, {required bool short, required bool wide}) {
    final l10n = AppLocalizations.of(context)!;
    const soft = Color(0xFFE3EBFF);
    final tall = !proLatinText(l10n);
    Widget tick(String text) => Padding(
          padding: EdgeInsets.only(bottom: short ? 4 : 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 2, left: 2, right: 11),
                child: Icon(Icons.check_rounded, size: 20, color: ProStyle.gold),
              ),
              Expanded(
                child: Text(text,
                    style: ProStyle.text(16,
                        weight: 600, height: 1.45, color: Colors.white)),
              ),
            ],
          ),
        );
    Widget link(String key, String text, VoidCallback onTap) => TextButton(
          key: ValueKey(key),
          onPressed: onTap,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 10),
            minimumSize: Size.zero,
            foregroundColor: Colors.white,
          ),
          child: Text(text,
              style: ProStyle.text(15.5, weight: 700, color: Colors.white).copyWith(
                  decoration: TextDecoration.underline,
                  decorationColor: Colors.white.withValues(alpha: .6))),
        );

    return Padding(
      padding: EdgeInsets.fromLTRB(
          44, short ? 26 : 38, wide ? 36 : 44, short ? 16 : 26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Image.asset('assets/images/pro/icon.png',
                width: 62, height: 62, filterQuality: FilterQuality.medium),
            const SizedBox(width: 14),
            ProPill(l10n.proOfferTag),
          ]),
          SizedBox(height: short ? 10 : 16),
          Text(l10n.proOfferTitle,
              style: ProStyle.heading(tall ? 34 : (short || !wide ? 38 : 42),
                  height: tall ? 1.3 : 1.1, color: Colors.white)),
          const SizedBox(height: 10),
          Text(l10n.proOfferSubtitle, style: ProStyle.text(17, color: soft)),
          SizedBox(height: short ? 10 : 16),
          tick(l10n.proTickOwe),
          tick(l10n.proTickStock),
          tick(l10n.proTickExpenses),
          tick(l10n.proTickStay),
          SizedBox(height: short ? 6 : 12),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 12,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: ProOldPrice(offer.regular, size: 27),
              ),
              Text(offer.price,
                  style: ProStyle.text(short ? 48 : 58,
                      weight: 800, height: 1.05, spacing: -1.6, color: Colors.white)),
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Text(l10n.proPaidOnce,
                    style: ProStyle.text(17, weight: 700, height: 1.3, color: soft)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
              l10n.proOfferUntil(
                  offer.price, proOfferDate(context, offer.until), offer.regular),
              style: ProStyle.text(14.5, weight: 700, color: ProStyle.gold)),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 58,
            child: FilledButton(
              key: const ValueKey('proOfferBuy'),
              onPressed: () => _open(context, ProOfferService.buyUrl),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF128541),
                foregroundColor: Colors.white,
                elevation: 6,
                shadowColor: const Color(0x99042846),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: Colors.white.withValues(alpha: .5)),
                ),
              ),
              child: Text(l10n.proBuy(offer.price),
                  style: ProStyle.text(18, weight: 800, color: Colors.white)),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 22, children: [
            link('proOfferMore', l10n.proSeeWhat,
                () => _open(context, ProOfferService.moreUrl)),
            link('proOfferNotNow', l10n.proNotNow,
                () => Navigator.of(context).pop()),
          ]),
          const _DontShowAgain(),
        ],
      ),
    );
  }
}

/// Saved as soon as it is ticked, however the window is closed after that.
class _DontShowAgain extends StatefulWidget {
  const _DontShowAgain();

  @override
  State<_DontShowAgain> createState() => _DontShowAgainState();
}

class _DontShowAgainState extends State<_DontShowAgain> {
  bool _on = false;

  void _set(bool on) {
    setState(() => _on = on);
    ProOfferService.setWindowStopped(on);
  }

  @override
  Widget build(BuildContext context) {
    const soft = Color(0xFFE3EBFF);
    return MergeSemantics(
      child: InkWell(
        key: const ValueKey('proOfferStop'),
        onTap: () => _set(!_on),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.only(right: 10),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            // The row takes the click and the focus; the box shows the state.
            ExcludeFocus(
              child: SizedBox(
                width: 20,
                height: 34,
                child: Checkbox(
                  value: _on,
                  onChanged: (on) => _set(on ?? false),
                  side: const BorderSide(color: soft, width: 1.6),
                  activeColor: Colors.white,
                  checkColor: const Color(0xFF2453DC),
                ),
              ),
            ),
            const SizedBox(width: 9),
            Flexible(
              child: Text(AppLocalizations.of(context)!.proDontShow,
                  style: ProStyle.text(14.5, weight: 600, height: 1.4, color: soft)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Right side: a supplier's ledger in Pro, and its sum on a slip.
class _Picture extends StatelessWidget {
  const _Picture();

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Stack(children: [
        Positioned(
          left: 36,
          right: 0,
          top: 92,
          bottom: 92,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: const BoxDecoration(
              color: Color(0xFFF4F5F7),
              borderRadius: BorderRadius.horizontal(left: Radius.circular(16)),
              boxShadow: [
                BoxShadow(
                    color: Color(0x73050A3C), blurRadius: 50, offset: Offset(0, 24)),
              ],
            ),
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: 490,
              maxWidth: 490,
              minHeight: 478,
              maxHeight: 478,
              child: Image.asset('assets/images/pro/ledger.png',
                  fit: BoxFit.cover, filterQuality: FilterQuality.medium),
            ),
          ),
        ),
        const Positioned(
            left: 20, bottom: 44, child: ProSlip(width: 318, angle: -.035)),
      ]),
    );
  }
}
