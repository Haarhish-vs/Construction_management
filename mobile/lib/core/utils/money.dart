/// Rupees in Indian grouping, from the server's text ("177000.00" is "₹1,77,000"). Never parsed to a number,
/// so nothing can be rounded on the way to the screen.
String formatMoney(String amount) {
  final negative = amount.startsWith('-');
  final parts = (negative ? amount.substring(1) : amount).split('.');
  var whole = parts.first;
  if (whole.length > 3) {
    final head = whole.substring(0, whole.length - 3);
    final grouped = head.replaceAllMapped(RegExp(r'\B(?=(\d{2})+$)'), (_) => ',');
    whole = '$grouped,${whole.substring(whole.length - 3)}';
  }
  final paise = parts.length > 1 && parts[1] != '00' ? '.${parts[1]}' : '';
  return '${negative ? '-' : ''}₹$whole$paise';
}
