const _diacritics = {
  'á': 'a',
  'à': 'a',
  'â': 'a',
  'ä': 'a',
  'ã': 'a',
  'å': 'a',
  'ā': 'a',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'ě': 'e',
  'ē': 'e',
  'í': 'i',
  'ì': 'i',
  'î': 'i',
  'ï': 'i',
  'ī': 'i',
  'ó': 'o',
  'ò': 'o',
  'ô': 'o',
  'ö': 'o',
  'õ': 'o',
  'ø': 'o',
  'ō': 'o',
  'ú': 'u',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ū': 'u',
  'ů': 'u',
  'ý': 'y',
  'ñ': 'n',
  'ç': 'c',
  'č': 'c',
  'ř': 'r',
  'š': 's',
  'ž': 'z',
  'ß': 'ss',
  'æ': 'ae',
  'œ': 'oe',
};

/// Lowercase, strip diacritics, join thousands separators, punctuation → space.
String normalize(String s) {
  var out = s.toLowerCase();
  final sb = StringBuffer();
  for (final ch in out.split('')) {
    sb.write(_diacritics[ch] ?? ch);
  }
  out = sb.toString();
  out = out.replaceAllMapped(
    RegExp(r'(\d)[,  ](\d{3})'),
    (m) => '${m[1]}${m[2]}',
  );
  out = out.replaceAll(RegExp(r'[^a-z0-9]+'), ' ');
  return out.trim();
}

/// True if any accepted alias appears as a whole-word sequence in [answer].
bool matchesAny(String answer, List<String> aliases) {
  final a = ' ${normalize(answer)} ';
  for (final alias in aliases) {
    final n = normalize(alias);
    if (n.isEmpty) continue;
    if (a.contains(' $n ')) return true;
  }
  return false;
}

typedef _ThinkDelimiters = ({String open, String close});

/// Reasoning delimiters by model family: `<think>` (Qwen3, LFM2.5, …),
/// Gemma 4's thought channel, and `[THINK]` (Mistral/Magistral).
const _thinkDelimiters = <_ThinkDelimiters>[
  (open: '<think>', close: '</think>'),
  (open: '<|channel>thought', close: '<channel|>'),
  (open: '[THINK]', close: '[/THINK]'),
];

/// Skips openers repeated right after the one that opened a block (a template
/// prefill followed by the model emitting its own), so they aren't counted as
/// reasoning text. Every pass advances by at least one character.
int _skipRepeatedOpen(String s, int from, String open) {
  var at = from;
  while (at < s.length) {
    final tail = s.substring(at);
    final lead = tail.length - tail.trimLeft().length;
    if (!s.startsWith(open, at + lead)) return at;
    at += lead + open.length;
  }
  return at;
}

/// Removes reasoning blocks from a model response and returns the answer.
///
/// Walks the text once, left to right. Inside a block only that block's own
/// closing delimiter ends it, so a `[/THINK]` quoted inside `<think>` is just
/// text. A closing delimiter with no block open means the chat template spent
/// the opener in the prompt (LFM2.5 on every turn, Gemma 4 after a tool
/// result): everything since the previous block is reasoning. A block that
/// never closes is unfinished reasoning, so only the answer text before it is
/// kept.
///
/// [startsInThinking]: the template opens `<think>` at the start of the reply,
/// so a response with no closing delimiter at all is still all reasoning.
String stripThinking(String s, {bool startsInThinking = false}) =>
    splitThinking(s, startsInThinking: startsInThinking).answer;

/// [stripThinking], also returning the reasoning text it removed (blocks
/// joined, trimmed; empty when the model didn't reason, e.g. a template's
/// pre-closed `<think></think>`).
({String answer, String reasoning}) splitThinking(String s, {bool startsInThinking = false}) {
  if (startsInThinking) {
    s = '<think>$s';
  }

  final answer = StringBuffer();
  final reasoning = StringBuffer();
  var index = 0;

  while (index < s.length) {
    var openAt = -1, closeAt = -1;
    _ThinkDelimiters? opened, closed;

    for (final d in _thinkDelimiters) {
      final o = s.indexOf(d.open, index);

      if (o != -1 && (openAt == -1 || o < openAt)) {
        openAt = o;
        opened = d;
      }

      final c = s.indexOf(d.close, index);

      if (c != -1 && (closeAt == -1 || c < closeAt)) {
        closeAt = c;
        closed = d;
      }
    }

    // Unmatched closing delimiter: the block started where the last one ended.
    if (closed != null && (opened == null || closeAt < openAt)) {
      reasoning.writeln(s.substring(index, closeAt).trim());
      index = closeAt + closed.close.length;
      continue;
    }

    // No delimiter ahead: the rest is answer.
    if (opened == null) {
      answer.write(s.substring(index));
      break;
    }

    answer.write(s.substring(index, openAt));

    final bodyAt = _skipRepeatedOpen(
      s,
      openAt + opened.open.length,
      opened.open,
    );
    final endsAt = s.indexOf(opened.close, bodyAt);

    if (endsAt == -1) {
      reasoning.writeln(s.substring(bodyAt).trim());
      break; // still reasoning: no answer after this point
    }

    reasoning.writeln(s.substring(bodyAt, endsAt).trim());
    index = endsAt + opened.close.length;
  }

  return (answer: answer.toString().trim(), reasoning: reasoning.toString().trim());
}

double median(List<double> xs) {
  if (xs.isEmpty) return double.nan;
  final s = [...xs]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

String fmt(double? v, [int digits = 1]) =>
    v == null || v.isNaN || v.isInfinite ? '–' : v.toStringAsFixed(digits);
