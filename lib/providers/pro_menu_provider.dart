import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the menu lists the Invoiceo Pro pages (Suppliers, Purchases,
/// Expenses). The dashboard reads the saved choice when it opens; Software
/// Info and the pages themselves change it.
final proMenuProvider = StateProvider<bool>((ref) => false);
