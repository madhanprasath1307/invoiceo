import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import 'package:invoiceo/l10n/app_localizations.dart';

/// False when the Pro texts are in a script with taller letters (Tamil,
/// Hindi): their headings are set smaller, with more space between lines.
bool proLatinText(AppLocalizations l10n) =>
    l10n.proTickOwe.runes.every((c) => c < 0x0900);

/// "3 January 2027" in the app's language; English where intl has no month
/// names for it (Tibetan). Without the [year]: "3 January".
String proOfferDate(BuildContext context, DateTime day, {bool year = true}) {
  final locale = Localizations.localeOf(context).languageCode;
  return DateFormat(
          year ? 'd MMMM y' : 'd MMMM', DateFormat.localeExists(locale) ? locale : 'en')
      .format(day);
}
