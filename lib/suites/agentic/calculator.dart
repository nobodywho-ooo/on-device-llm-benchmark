/// Tiny arithmetic parser backing the mock `calculate` tool.
class Calculator {
  final String s;
  int i = 0;
  Calculator(String input) : s = input.replaceAll(' ', '').replaceAll('×', '*').replaceAll('÷', '/');

  double parse() {
    final v = _expr();
    if (i != s.length) throw FormatException('Unexpected "${s[i]}"');
    return v;
  }

  double _expr() {
    var v = _term();
    while (i < s.length && (s[i] == '+' || s[i] == '-')) {
      final op = s[i++];
      final r = _term();
      v = op == '+' ? v + r : v - r;
    }
    return v;
  }

  double _term() {
    var v = _factor();
    while (i < s.length && (s[i] == '*' || s[i] == '/')) {
      final op = s[i++];
      final r = _factor();
      v = op == '*' ? v * r : v / r;
    }
    return v;
  }

  double _factor() {
    if (i < s.length && s[i] == '-') {
      i++;
      return -_factor();
    }
    if (i < s.length && s[i] == '(') {
      i++;
      final v = _expr();
      if (i >= s.length || s[i] != ')') throw const FormatException('Missing )');
      i++;
      return v;
    }
    final start = i;
    while (i < s.length && RegExp(r'[0-9.]').hasMatch(s[i])) {
      i++;
    }
    return double.parse(s.substring(start, i));
  }
}
