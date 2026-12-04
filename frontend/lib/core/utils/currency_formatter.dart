/// Indian currency and date formatting utilities for Society Ease.
class AppFormatters {
  AppFormatters._();

  /// Formats amount in Indian currency format (e.g. ₹4,500, ₹1,20,000).
  static String formatCurrency(num amount, {bool showDecimals = false}) {
    final isNegative = amount < 0;
    final absAmount = amount.abs();

    String numberStr;
    String decimals = '';

    if (showDecimals) {
      final parts = absAmount.toStringAsFixed(2).split('.');
      numberStr = parts[0];
      decimals = '.${parts[1]}';
    } else {
      numberStr = absAmount.round().toString();
    }

    if (numberStr.length <= 3) {
      return '${isNegative ? "-₹" : "₹"}$numberStr$decimals';
    }

    final lastThree = numberStr.substring(numberStr.length - 3);
    final remaining = numberStr.substring(0, numberStr.length - 3);

    final buffer = StringBuffer();
    for (int i = 0; i < remaining.length; i++) {
      if (i > 0 && (remaining.length - i) % 2 == 0) {
        buffer.write(',');
      }
      buffer.write(remaining[i]);
    }
    buffer.write(',');
    buffer.write(lastThree);
    buffer.write(decimals);

    return '${isNegative ? "-₹" : "₹"}${buffer.toString()}';
  }

  /// Formats date to "DD MMM YYYY" (e.g. "10 Dec 2026").
  static String formatDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final day = date.day.toString().padLeft(2, '0');
    final month = months[date.month - 1];
    final year = date.year.toString();
    return '$day $month $year';
  }

  /// Formats date and time (e.g. "10 Dec 2026, 03:45 PM").
  static String formatDateTime(DateTime date) {
    final dateStr = formatDate(date);
    final hour = date.hour == 0
        ? 12
        : (date.hour > 12 ? date.hour - 12 : date.hour);
    final minute = date.minute.toString().padLeft(2, '0');
    final amPm = date.hour >= 12 ? 'PM' : 'AM';
    return '$dateStr, ${hour.toString().padLeft(2, '0')}:$minute $amPm';
  }

  /// Converts number to words (simple Indian numbering for receipts).
  static String numberToWords(num amount) {
    final int val = amount.round();
    if (val == 0) return 'Rupees Zero Only';

    const units = [
      '',
      'One',
      'Two',
      'Three',
      'Four',
      'Five',
      'Six',
      'Seven',
      'Eight',
      'Nine',
      'Ten',
      'Eleven',
      'Twelve',
      'Thirteen',
      'Fourteen',
      'Fifteen',
      'Sixteen',
      'Seventeen',
      'Eighteen',
      'Nineteen',
    ];

    const tens = [
      '',
      '',
      'Twenty',
      'Thirty',
      'Forty',
      'Fifty',
      'Sixty',
      'Seventy',
      'Eighty',
      'Ninety',
    ];

    String convertLessThanThousand(int n) {
      if (n == 0) return '';
      if (n < 20) return units[n];
      if (n < 100) {
        return '${tens[n ~/ 10]}${n % 10 != 0 ? " ${units[n % 10]}" : ""}';
      }
      return '${units[n ~/ 100]} Hundred${n % 100 != 0 ? " ${convertLessThanThousand(n % 100)}" : ""}';
    }

    final crore = val ~/ 10000000;
    final remainderCrore = val % 10000000;
    final lakh = remainderCrore ~/ 100000;
    final remainderLakh = remainderCrore % 100000;
    final thousand = remainderLakh ~/ 1000;
    final remainderThousand = remainderLakh % 1000;

    final parts = <String>[];
    if (crore > 0) parts.add('${convertLessThanThousand(crore)} Crore');
    if (lakh > 0) parts.add('${convertLessThanThousand(lakh)} Lakh');
    if (thousand > 0) parts.add('${convertLessThanThousand(thousand)} Thousand');
    if (remainderThousand > 0) {
      parts.add(convertLessThanThousand(remainderThousand));
    }

    return 'Rupees ${parts.join(" ")} Only';
  }
}
