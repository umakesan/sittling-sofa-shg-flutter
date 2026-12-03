import 'package:intl/intl.dart';

String formatBankAmount(double value) => NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: (value * 100).round() % 100 == 0 ? 0 : 2,
    ).format(value);
