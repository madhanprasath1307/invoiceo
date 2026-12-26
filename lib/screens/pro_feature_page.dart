import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show NumberFormat;

import 'package:invoiceo/l10n/app_localizations.dart';
import 'package:invoiceo/layouts/modern/modern_page_header.dart';
import 'package:invoiceo/providers/pro_menu_provider.dart';
import 'package:invoiceo/services/pro_offer_service.dart';
import 'package:invoiceo/utils/pro_offer_date.dart';
import 'package:invoiceo/widgets/pro_style.dart';

/// The parts of Invoiceo Pro that the free app's menu lists.
enum ProFeature { suppliers, purchases, expenses }

String proFeatureName(AppLocalizations l10n, ProFeature feature) =>
    switch (feature) {
      ProFeature.suppliers => l10n.navSuppliers,
      ProFeature.purchases => l10n.navPurchases,
      ProFeature.expenses => l10n.navExpenses,
    };

/// What the Suppliers, Purchases and Expenses items open in the free app: what
/// that part of Pro does, that the shop's data stays, and the price. Each has
/// its own design: a banner in the Pro window's colours, the real page behind
/// a card, and the price as a bill.
class ProFeaturePage extends ConsumerStatefulWidget {
  const ProFeaturePage(
      {super.key, required this.feature, required this.onOpen, required this.onHidden});

  final ProFeature feature;

  /// Opens another of the three pages.
  final ValueChanged<ProFeature> onOpen;

  /// After "Hide these three from the menu": the dashboard opens another page.
  final VoidCallback onHidden;

  @override
  ConsumerState<ProFeaturePage> createState() => _ProFeaturePageState();
}

class _ProFeaturePageState extends ConsumerState<ProFeaturePage> {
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

  AppLocalizations get _l10n => AppLocalizations.of(context)!;
  ColorScheme get _scheme => Theme.of(context).colorScheme;
  bool get _dark => Theme.of(context).brightness == Brightness.dark;
  Color get _muted => _scheme.onSurfaceVariant;
  Color get _tickGreen => _dark ? const Color(0xFF7FDCA2) : const Color(0xFF0F7A3B);

  Future<void> _hide() async {
    final l10n = _l10n;
    final messenger = ScaffoldMessenger.of(context);
    final menu = ref.read(proMenuProvider.notifier);
    await ProOfferService.setMenuHidden(true);
    menu.state = false;
    widget.onHidden();
    messenger.showSnackBar(SnackBar(
      duration: const Duration(seconds: 8),
      content: Text(l10n.proHiddenMessage(
          l10n.navSettings, l10n.settingsNavSoftwareInfoLabel)),
      action: SnackBarAction(
        label: l10n.proHiddenUndo,
        onPressed: () async {
          await ProOfferService.setMenuHidden(false);
          menu.state = true;
        },
      ),
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        // Modern: the top bar shows the title and the tag.
        appBar: ModernHeaderScope.maybeOf(context) != null
            ? null
            : AppBar(
                centerTitle: false,
                title: Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(child: Text(proFeatureName(_l10n, widget.feature))),
                  const SizedBox(width: 12),
                  const ProTag(size: 11),
                ]),
              ),
        body: LayoutBuilder(
          builder: (context, box) => switch (widget.feature) {
            ProFeature.suppliers => _banner(box),
            ProFeature.purchases => _realPage(box),
            ProFeature.expenses => _bill(box),
          },
        ),
      );

  // ── shared pieces ─────────────────────────────────────────────────────────

  Widget _page(BoxConstraints box, {required double maxWidth, required Widget child}) =>
      SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, box.maxHeight < 640 ? 14 : 20, 20, 16),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth), child: child),
        ),
      );

  Widget _buyButton({double height = 52, double side = 28}) => ProBuyButton(
      key: const ValueKey('proPageBuy'),
      offer: _offer,
      ready: _ready,
      height: height,
      side: side);

  /// Not shown with no offer: the button above it opens the same page then.
  Widget _moreLink({Color? color}) => _offer == null
      ? const SizedBox.shrink()
      : TextButton(
          key: const ValueKey('proPageMore'),
          onPressed: () => openProSite(ProOfferService.moreUrl),
          style: TextButton.styleFrom(foregroundColor: color),
          child: Text(_l10n.proSeeEverything,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        );

  Widget _hideLink() => Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(_l10n.proHideQuestion, style: TextStyle(fontSize: 14, color: _muted)),
        TextButton(
          key: const ValueKey('proPageHide'),
          onPressed: _hide,
          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
          child: Text(_l10n.proHideLink,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
        ),
      ]);

  Widget _tick(String text, {double size = 15, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.check_rounded, size: size + 4, color: _tickGreen),
          ),
          const SizedBox(width: 9),
          Expanded(
              child: Text(text,
                  style: TextStyle(fontSize: size, height: 1.4, color: color))),
        ]),
      );

  /// Four ticks in two columns, or one below the other in a narrow place.
  Widget _ticks(List<String> texts, {required bool columns}) => columns
      ? Column(children: [
          for (var i = 0; i < texts.length; i += 2)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: _tick(texts[i])),
              const SizedBox(width: 14),
              Expanded(child: _tick(texts[i + 1])),
            ]),
        ])
      : Column(children: [for (final t in texts) _tick(t)]);

  Widget _safe() => Row(children: [
        Icon(Icons.verified_user, size: 30, color: _tickGreen),
        const SizedBox(width: 13),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_l10n.proSafeTitle,
                style: TextStyle(
                    fontSize: 15.5,
                    height: 1.4,
                    fontWeight: FontWeight.w700,
                    color: _scheme.onSurface)),
            Text(_l10n.proSafeBody,
                style: TextStyle(fontSize: 14, height: 1.45, color: _muted)),
          ]),
        ),
      ]);

  Widget _title(String text, {double size = 31}) => Semantics(
        header: true,
        child: Text(text,
            style: TextStyle(
                fontSize: proLatinText(_l10n) ? size : size * .82,
                height: proLatinText(_l10n) ? 1.2 : 1.4,
                fontWeight: FontWeight.w800,
                letterSpacing: proLatinText(_l10n) ? -.3 : 0,
                color: _scheme.onSurface)),
      );

  /// The soft background and the strong colour of an icon.
  (Color, Color) _tone(int i) => (_dark
      ? const [
          (Color(0xFF23314A), Color(0xFF7FB1FF)),
          (Color(0xFF46301F), Color(0xFFFFA06B)),
          (Color(0xFF1D3B28), Color(0xFF7FDCA2)),
          (Color(0xFF35284F), Color(0xFFC3A6FF)),
        ]
      : const [
          (Color(0xFFE3EDFF), Color(0xFF1A6BE8)),
          (Color(0xFFFFE9DC), Color(0xFFD9500B)),
          (Color(0xFFE2F4E8), Color(0xFF128541)),
          (Color(0xFFEFE7FF), Color(0xFF7440D8)),
        ])[i];

  Widget _iconBox(IconData icon, int tone, {double size = 40}) {
    final (soft, strong) = _tone(tone);
    return Container(
      width: size,
      height: size,
      decoration:
          BoxDecoration(color: soft, borderRadius: BorderRadius.circular(size * .3)),
      child: Icon(icon, size: size * .54, color: strong),
    );
  }

  // ── Suppliers: a banner in the Pro window's colours ───────────────────────

  Widget _banner(BoxConstraints box) {
    final l10n = _l10n;
    final picture = box.maxWidth >= 900;
    final cards = [
      _featureCard(ProFeature.suppliers, Icons.local_shipping, 0,
          [l10n.proSupplierTickBills, l10n.proSupplierTickDue]),
      _featureCard(ProFeature.purchases, Icons.shopping_cart, 1,
          [l10n.proTickStock, l10n.proPurchaseTickGst]),
      _featureCard(ProFeature.expenses, Icons.payments, 2,
          [l10n.proSupplierTickExpenses, l10n.proExpenseTickMonth]),
    ];
    return _page(
      box,
      maxWidth: 1280,
      child: Column(children: [
        ProBackdrop(
          width: double.infinity,
          radius: 26,
          child: Stack(children: [
            // The words set the banner's height; the picture fills the rest.
            if (picture)
              const Positioned(
                  left: 548, right: 0, top: 0, bottom: 0, child: _AccountPicture()),
            SizedBox(
                width: picture ? 536 : double.infinity,
                child: _bannerWords(short: box.maxHeight < 640)),
          ]),
        ),
        const SizedBox(height: 16),
        if (box.maxWidth >= 760)
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, card) in cards.indexed) ...[
                if (i > 0) const SizedBox(width: 16),
                Expanded(child: card),
              ],
            ]),
          )
        else
          for (final (i, card) in cards.indexed) ...[
            if (i > 0) const SizedBox(height: 12),
            SizedBox(width: double.infinity, child: card),
          ],
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: box.maxWidth >= 900
              ? Row(children: [
                  Expanded(child: _safe()),
                  const SizedBox(width: 24),
                  ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * .42),
                      child: _hideLink()),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _safe(),
                  const SizedBox(height: 8),
                  _hideLink(),
                ]),
        ),
      ]),
    );
  }

  Widget _bannerWords({required bool short}) {
    final l10n = _l10n;
    final offer = _offer;
    final latin = proLatinText(l10n);
    return Padding(
      padding: EdgeInsets.fromLTRB(36, short ? 22 : 32, 30, short ? 22 : 34),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, children: [
          Image.asset('assets/images/pro/icon.png',
              width: 46, height: 46, filterQuality: FilterQuality.medium),
          if (offer != null)
            ProPill(l10n.proOfferTag)
          else
            Text('Invoiceo Pro', // a name: the same in every language
                style: ProStyle.text(18, weight: 800, color: Colors.white)),
        ]),
        SizedBox(height: short ? 10 : 14),
        Semantics(
          header: true,
          child: Text(l10n.proTickOwe,
              style: ProStyle.heading(latin ? 40 : 30,
                  height: latin ? 1.1 : 1.4, color: Colors.white)),
        ),
        const SizedBox(height: 10),
        Text(l10n.proPageLead,
            style: ProStyle.text(16, color: const Color(0xFFE3EBFF))),
        SizedBox(height: short ? 12 : 18),
        if (offer != null)
          Wrap(crossAxisAlignment: WrapCrossAlignment.end, spacing: 12, children: [
            Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: ProOldPrice(offer.regular, size: 25)),
            Text(offer.price,
                style: ProStyle.text(52,
                    weight: 800, height: 1.05, spacing: -1.5, color: Colors.white)),
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Text(l10n.proOnceTill(proOfferDate(context, offer.until)),
                  style: ProStyle.text(14.5,
                      weight: 700, height: 1.4, color: ProStyle.gold)),
            ),
          ])
        else if (_ready)
          Text(l10n.proPriceLineNoOffer,
              style: ProStyle.text(16, weight: 700, color: ProStyle.gold)),
        SizedBox(height: short ? 14 : 18),
        Wrap(spacing: 14, runSpacing: 12, children: [
          _buyButton(),
          if (offer != null) const ProMoreButton(key: ValueKey('proPageMore')),
        ]),
      ]),
    );
  }

  /// One of the three parts; the other two open their own page.
  Widget _featureCard(ProFeature feature, IconData icon, int tone, List<String> ticks) {
    final here = feature == widget.feature;
    return Material(
      color: _scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: here
            ? BorderSide(color: Theme.of(context).primaryColor, width: 2)
            : BorderSide(color: _scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('proCard_${feature.name}'),
        onTap: here ? null : () => widget.onOpen(feature),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 15, 14, 13),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              _iconBox(icon, tone, size: 36),
              const SizedBox(width: 11),
              Expanded(
                child: Text(proFeatureName(_l10n, feature),
                    style: TextStyle(
                        fontSize: 17,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: _scheme.onSurface)),
              ),
              if (!here) Icon(Icons.chevron_right_rounded, size: 22, color: _muted),
            ]),
            const SizedBox(height: 6),
            for (final t in ticks) _tick(t, size: 14, color: _muted),
          ]),
        ),
      ),
    );
  }

  // ── Purchases: the real page of Pro, with a card in front ─────────────────

  Widget _realPage(BoxConstraints box) {
    final ground = Theme.of(context).scaffoldBackgroundColor;
    return Stack(children: [
      Positioned.fill(
        child: ExcludeSemantics(
          child: ClipRect(
            child: Image.asset(
              'assets/images/pro/purchase-${_dark ? 'dark' : 'light'}.png',
              fit: BoxFit.fitWidth,
              alignment: Alignment.topCenter,
              filterQuality: FilterQuality.medium,
            ),
          ),
        ),
      ),
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                ground.withValues(alpha: 0),
                ground.withValues(alpha: .8),
                ground,
              ],
              stops: const [.46, .72, .9],
            ),
          ),
        ),
      ),
      SingleChildScrollView(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(minHeight: box.maxHeight, minWidth: box.maxWidth),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, box.maxHeight * .25, 20, 20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1040),
                child: _realPageCard(wide: box.maxWidth >= 860),
              ),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _realPageCard({required bool wide}) {
    final l10n = _l10n;
    final offer = _offer;
    final safe = [
      const SizedBox(height: 10),
      Row(children: [
        Icon(Icons.verified_user, size: 22, color: _tickGreen),
        const SizedBox(width: 9),
        Expanded(
            child: Text(l10n.proSafeShort,
                style: TextStyle(fontSize: 14, height: 1.4, color: _muted))),
      ]),
      const SizedBox(height: 2),
      _hideLink(),
    ];
    final words = Padding(
      padding: EdgeInsets.fromLTRB(30, 22, wide ? 18 : 30, wide ? 10 : 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title(l10n.proTickStock, size: 26),
        const SizedBox(height: 4),
        Text(l10n.proRealPage,
            style: TextStyle(fontSize: 15, height: 1.45, color: _muted)),
        const SizedBox(height: 10),
        _ticks([
          l10n.proPurchaseTickGst,
          l10n.proPurchaseTickDue,
          l10n.proPurchaseTickBill,
          l10n.proPurchaseTickReturn,
        ], columns: wide),
        if (wide) ...safe,
      ]),
    );
    final price = Padding(
      padding: EdgeInsets.fromLTRB(24, wide ? 18 : 10, 24, wide ? 12 : 4),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (offer != null) ...[
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 10,
              children: [
                Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: ProOldPrice(offer.regular, size: 21, color: _muted)),
                Text(offer.price,
                    style: ProStyle.text(52,
                        weight: 800,
                        height: 1.05,
                        spacing: -1.5,
                        color: _scheme.onSurface)),
              ],
            ),
            const SizedBox(height: 6),
            Text(l10n.proOnceTill(proOfferDate(context, offer.until)),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, height: 1.4, color: _muted)),
          ] else if (_ready)
            Text(l10n.proPriceLineNoOffer,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, height: 1.45, color: _muted)),
          const SizedBox(height: 12),
          _buyButton(height: 50, side: 12),
          const SizedBox(height: 4),
          _moreLink(),
        ],
      ),
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _scheme.surface,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
              color: _dark ? const Color(0x8C000000) : const Color(0x33141E46),
              blurRadius: 50,
              offset: const Offset(0, 18)),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _scheme.outlineVariant),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          height: 5,
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [
              Color(0xFF8B5CF6), Color(0xFF2453DC), Color(0xFF18A4B8), Color(0xFFFFB938),
            ], stops: [0, .45, .75, 1]),
          ),
        ),
        if (wide)
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: words),
              VerticalDivider(width: 1, color: _scheme.outlineVariant),
              SizedBox(width: 284, child: price),
            ]),
          )
        else ...[
          words,
          SizedBox(width: double.infinity, child: price),
          Padding(
            padding: const EdgeInsets.fromLTRB(30, 0, 30, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: safe),
          ),
        ],
      ]),
    );
  }

  // ── Expenses: a month's expenses, and the price as a bill ─────────────────

  Widget _bill(BoxConstraints box) {
    final l10n = _l10n;
    final wide = box.maxWidth >= 860;
    final short = box.maxHeight < 640;
    final month = [
      _title(l10n.proTickExpenses),
      const SizedBox(height: 4),
      Text(l10n.proExpenseLead,
          style: TextStyle(fontSize: 16, height: 1.5, color: _muted)),
      SizedBox(height: short ? 10 : 14),
      _month(short: short),
    ];
    final more = [
      _ticks([
        l10n.proExpenseTickMonth,
        l10n.proExpenseTickVoucher,
        l10n.proExpenseTickPaidBy,
        l10n.proExpenseTickTypes,
      ], columns: box.maxWidth >= 1000 || !wide),
      SizedBox(height: short ? 8 : 12),
      _safe(),
      const SizedBox(height: 4),
      _hideLink(),
    ];
    Widget column(List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: children);
    return _page(
      box,
      maxWidth: 1180,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 8, 0),
        child: wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: column([...month, const SizedBox(height: 12), ...more])),
                const SizedBox(width: 34),
                SizedBox(width: 322, child: _priceBill()),
              ])
            : column([
                ...month,
                const SizedBox(height: 20),
                Center(
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 400),
                      child: _priceBill()),
                ),
                const SizedBox(height: 20),
                ...more,
              ]),
      ),
    );
  }

  /// A sample shop's month: the same sums as in Pro's own pictures.
  Widget _month({required bool short}) {
    final l10n = _l10n;
    Widget row(IconData icon, int tone, String what, String how, String sum) => Padding(
          padding: EdgeInsets.symmetric(horizontal: 20, vertical: short ? 7 : 9),
          child: Row(children: [
            _iconBox(icon, tone),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(what,
                    style: TextStyle(
                        fontSize: 16,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                        color: _scheme.onSurface)),
                Text(how, style: TextStyle(fontSize: 13.5, height: 1.4, color: _muted)),
              ]),
            ),
            const SizedBox(width: 12),
            Text(sum,
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: _scheme.onSurface)),
          ]),
        );
    final (soft, strong) = _tone(1);
    final line = Divider(
        height: 1, indent: 20, endIndent: 20, color: _scheme.outlineVariant);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
          color: _scheme.surface, borderRadius: BorderRadius.circular(20)),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _scheme.outlineVariant),
      ),
      child: Column(children: [
        const SizedBox(height: 4),
        row(Icons.storefront, 0, l10n.proSampleRent, l10n.proPaidByBank, 'Rs. 15,000'),
        line,
        row(Icons.groups, 3, l10n.proSampleSalary, l10n.proPaidInCash, 'Rs. 23,000'),
        line,
        row(Icons.bolt, 1, l10n.proSampleElectricity, l10n.proPaidByUpi, 'Rs. 2,840'),
        line,
        row(Icons.local_shipping, 2, l10n.proSampleOther, l10n.proPaidInCash,
            'Rs. 2,830'),
        const SizedBox(height: 4),
        Container(
          color: soft,
          padding: EdgeInsets.symmetric(horizontal: 20, vertical: short ? 9 : 12),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l10n.proSpentThisMonth,
                    style: TextStyle(
                        fontSize: 16.5,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                        color: _scheme.onSurface)),
                Text(l10n.proSampleShop,
                    style: TextStyle(fontSize: 13.5, height: 1.4, color: _muted)),
              ]),
            ),
            const SizedBox(width: 12),
            Text('Rs. 43,670',
                style: TextStyle(
                    fontSize: 28,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    color: strong)),
          ]),
        ),
      ]),
    );
  }

  /// Paper in both themes, with a torn lower edge.
  Widget _priceBill() {
    const ink = Color(0xFF1B1D24), soft = Color(0xFF5F6471), green = Color(0xFF0F7A3B);
    final l10n = _l10n;
    final offer = _offer;
    final saved = offer == null ? null : _saved(offer);
    Widget row(String left, Widget right, {Color color = ink, bool bold = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
                child: Text(left,
                    style: TextStyle(
                        fontSize: 15,
                        height: 1.4,
                        fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
                        color: color))),
            const SizedBox(width: 10),
            right,
          ]),
        );
    Widget sum(String text, {Color color = ink, bool bold = false}) => Text(text,
        style: ProStyle.text(15, weight: bold ? 700 : 600, height: 1.4, color: color));
    const line = Padding(
        padding: EdgeInsets.symmetric(vertical: 9), child: _DashedLine());
    return Container(
      padding: const EdgeInsets.fromLTRB(26, 24, 26, 24),
      decoration: ShapeDecoration(
        color: _dark ? const Color(0xFFFFFDF8) : Colors.white,
        shape: const _BillShape(),
        shadows: [
          BoxShadow(
              color: _dark ? const Color(0x80000000) : const Color(0x33141E46),
              blurRadius: 30,
              offset: const Offset(0, 12)),
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Image.asset('assets/images/pro/icon.png',
              width: 50, height: 50, filterQuality: FilterQuality.medium),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Invoiceo Pro', // a name: the same in every language
                  style: TextStyle(
                      fontSize: 19, height: 1.3, fontWeight: FontWeight.w700, color: ink)),
              Text(l10n.proBillAbout,
                  style: const TextStyle(fontSize: 13.5, height: 1.4, color: soft)),
            ]),
          ),
        ]),
        line,
        for (final name in [
          l10n.navSuppliers, l10n.navPurchases, l10n.navExpenses, l10n.proBillFree,
        ])
          row(name, const Icon(Icons.check_rounded, size: 20, color: green)),
        line,
        if (offer != null) ...[
          if (saved != null) ...[
            row(
                l10n.proBillFrom(proOfferDate(
                    context,
                    DateTime(offer.until.year, offer.until.month, offer.until.day + 1),
                    year: false)),
                sum(offer.regular)),
            row(l10n.proBillOffer, sum('− $saved', color: green, bold: true),
                color: green, bold: true),
            line,
          ],
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(l10n.proBillYouPay,
                    style: const TextStyle(
                        fontSize: 17, height: 1.3, fontWeight: FontWeight.w700, color: ink)),
              ),
            ),
            Text(offer.price,
                style: ProStyle.text(52,
                    weight: 800, height: 1.05, spacing: -1.5, color: ink)),
          ]),
          const SizedBox(height: 2),
          Text(l10n.proOnceTill(proOfferDate(context, offer.until)),
              textAlign: TextAlign.end,
              style: const TextStyle(fontSize: 13.5, height: 1.4, color: soft)),
        ] else if (_ready)
          Text(l10n.proPriceLineNoOffer,
              style: const TextStyle(fontSize: 15, height: 1.45, color: ink)),
        const SizedBox(height: 14),
        _buyButton(side: 12),
        const SizedBox(height: 4),
        _moreLink(color: const Color(0xFF1A6BE8)),
      ]),
    );
  }

  /// "₹2,900" for ₹2,999 and ₹99; null when the price is not the lower one.
  static String? _saved(ProOffer offer) {
    int number(String s) => int.parse(s.replaceAll(RegExp('[^0-9]'), ''));
    final less = number(offer.regular) - number(offer.price);
    return less > 0 ? '₹${NumberFormat.decimalPattern('en_IN').format(less)}' : null;
  }
}

/// The banner's right side: a supplier's ledger in Pro, and its sum on a slip.
class _AccountPicture extends StatelessWidget {
  const _AccountPicture();

  // Its size in the banner, whatever part of it the banner has room for.
  static const _size = Size(878, 401);

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Stack(children: [
          Positioned(
            left: 12,
            right: 0,
            top: 44,
            bottom: 0,
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: const BoxDecoration(
                color: Color(0xFFF4F5F7),
                borderRadius: BorderRadius.only(topLeft: Radius.circular(18)),
                boxShadow: [
                  BoxShadow(
                      color: Color(0x73050A3C), blurRadius: 50, offset: Offset(0, 20)),
                ],
              ),
              child: OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: _size.width,
                maxWidth: _size.width,
                minHeight: _size.height,
                maxHeight: _size.height,
                child: Image.asset('assets/images/pro/account.png',
                    fit: BoxFit.fill, filterQuality: FilterQuality.medium),
              ),
            ),
          ),
          const Positioned(
              right: 26, bottom: 24, child: ProSlip(width: 258, small: true, angle: .035)),
        ]),
      );
}

/// A bill's outline: round upper corners and a zigzag lower edge.
class _BillShape extends ShapeBorder {
  const _BillShape();

  static const _tooth = 9.0;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    const round = Radius.circular(16);
    final teeth = (rect.width / (_tooth * 2)).round();
    final step = rect.width / teeth;
    final path = Path()
      ..moveTo(rect.left, rect.bottom - _tooth)
      ..lineTo(rect.left, rect.top + round.y)
      ..arcToPoint(rect.topLeft + Offset(round.x, 0), radius: round)
      ..lineTo(rect.right - round.x, rect.top)
      ..arcToPoint(rect.topRight + Offset(0, round.y), radius: round)
      ..lineTo(rect.right, rect.bottom - _tooth);
    for (var i = 0; i < teeth; i++) {
      final right = rect.right - step * i;
      path
        ..lineTo(right - step / 2, rect.bottom)
        ..lineTo(right - step, rect.bottom - _tooth);
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;
}

class _DashedLine extends StatelessWidget {
  const _DashedLine();

  @override
  Widget build(BuildContext context) => const SizedBox(
      height: 1.5, width: double.infinity, child: CustomPaint(painter: _DashPainter()));
}

class _DashPainter extends CustomPainter {
  const _DashPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFC9CCD6)
      ..strokeWidth = size.height;
    for (var x = 0.0; x < size.width; x += 8) {
      canvas.drawLine(Offset(x, size.height / 2),
          Offset((x + 5).clamp(0, size.width), size.height / 2), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => false;
}
