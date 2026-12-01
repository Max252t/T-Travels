const maxRubleAmountKopecks = 1000000000000;

int? parseRubleAmount(String input, {int maxKopecks = maxRubleAmountKopecks}) {
  final amount = input.trim().replaceAll(RegExp('[ \\u00a0\\u202f]'), '');
  final match = RegExp(r'^(\d+)(?:[,.](\d{1,2}))?$').firstMatch(amount);
  if (match == null) return null;

  final rubles = int.tryParse(match[1]!);
  if (rubles == null || rubles > maxKopecks ~/ 100) return null;

  final kopecks = int.parse((match[2] ?? '').padRight(2, '0'));
  final total = rubles * 100 + kopecks;
  return total <= maxKopecks ? total : null;
}

String formatRubleAmount(int kopecks) {
  final rubles = '${kopecks ~/ 100}'.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '\u00a0',
  );
  final cents = kopecks % 100;
  return cents == 0 ? rubles : '$rubles,${'$cents'.padLeft(2, '0')}';
}
