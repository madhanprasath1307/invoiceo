import 'package:flutter/material.dart';

import 'package:invoiceo/l10n/app_localizations.dart';
import 'package:invoiceo/services/pro_offer_service.dart';
import 'package:invoiceo/utils/pro_offer_date.dart';
import 'package:invoiceo/widgets/pro_style.dart';

/// Software Info: what Invoiceo Pro adds, and its price today.
class ProHighlightsCard extends StatefulWidget {
  const ProHighlightsCard({super.key});

  @override
  State<ProHighlightsCard> createState() => _ProHighlightsCardState();
}

class _ProHighlightsCardState extends State<ProHighlightsCard> {
  ProOffer? _offer;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    ProOfferService.current().then((offer) {
      if (mounted) {
        setState(() {
          _offer = offer;
          _ready = true;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final offer = _offer;
    final highlights = [
      (Icons.local_shipping_outlined, l10n.proTickOwe),
      (Icons.inventory_2_outlined, l10n.proTickStock),
      (Icons.payments_outlined, l10n.proTickExpenses),
      (Icons.percent_rounded, l10n.proPurchaseTickGst),
      (Icons.attach_file_rounded, l10n.proPurchaseTickBill),
      (Icons.assignment_return_outlined, l10n.proPurchaseTickReturn),
    ];
    return ProBackdrop(
      radius: 20,
      child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 640;
        final columns = box.maxWidth >= 680 ? 3 : (box.maxWidth >= 420 ? 2 : 1);
        final price = _price(l10n, end: wide);
        return Padding(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 26),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Image.asset('assets/images/pro/icon.png',
                  width: 54, height: 54, filterQuality: FilterQuality.medium),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Semantics(
                    header: true,
                    child: Text('Invoiceo Pro', // a name: the same in every language
                        style: ProStyle.heading(27, color: Colors.white)),
                  ),
                  const SizedBox(height: 5),
                  Text(l10n.proOfferSubtitle,
                      style: ProStyle.text(14.5,
                          height: 1.45, color: const Color(0xFFE3EBFF))),
                ]),
              ),
              if (wide) ...[const SizedBox(width: 24), price],
            ]),
            if (!wide) Padding(padding: const EdgeInsets.only(top: 14), child: price),
            const SizedBox(height: 20),
            for (var i = 0; i < highlights.length; i += columns) ...[
              if (i > 0) const SizedBox(height: 10),
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var c = 0; c < columns; c++) ...[
                    if (c > 0) const SizedBox(width: 10),
                    Expanded(child: _highlight(highlights[i + c])),
                  ],
                ]),
              ),
            ],
            const SizedBox(height: 20),
            Wrap(
              spacing: 14,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ProBuyButton(
                    key: const ValueKey('proInfoBuy'), offer: offer, ready: _ready),
                if (offer != null) const ProMoreButton(key: ValueKey('proInfoMore')),
              ],
            ),
            const SizedBox(height: 14),
            Row(children: [
              const Icon(Icons.verified_user, size: 19, color: Color(0xFF7BE0BD)),
              const SizedBox(width: 9),
              Expanded(
                child: Text(l10n.proSafeShort,
                    style: ProStyle.text(13.5,
                        height: 1.45, color: const Color(0xFFE3EBFF))),
              ),
            ]),
          ]),
        );
      }),
    );
  }

  Widget _price(AppLocalizations l10n, {required bool end}) {
    final offer = _offer;
    if (offer == null) {
      return !_ready
          ? const SizedBox.shrink()
          : ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 210),
              child: Text(l10n.proPriceLineNoOffer,
                  textAlign: end ? TextAlign.end : TextAlign.start,
                  style: ProStyle.text(15, weight: 700, color: ProStyle.gold)),
            );
    }
    return Column(
      crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: ProOldPrice(offer.regular, size: 20)),
            const SizedBox(width: 10),
            Text(offer.price,
                style: ProStyle.text(44,
                    weight: 800, height: 1.05, spacing: -1.2, color: Colors.white)),
          ],
        ),
        const SizedBox(height: 3),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 230),
          child: Text(l10n.proOnceTill(proOfferDate(context, offer.until)),
              textAlign: end ? TextAlign.end : TextAlign.start,
              style: ProStyle.text(13.5,
                  weight: 700, height: 1.4, color: ProStyle.gold)),
        ),
      ],
    );
  }

  Widget _highlight((IconData, String) item) => Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .1),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: .18)),
        ),
        child: Row(children: [
          Icon(item.$1, size: 22, color: ProStyle.gold),
          const SizedBox(width: 11),
          Expanded(
            child: Text(item.$2,
                style: ProStyle.text(14,
                    weight: 600, height: 1.4, color: Colors.white)),
          ),
        ]),
      );
}
