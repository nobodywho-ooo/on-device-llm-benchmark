import 'package:material_ui/material_ui.dart';

/// Logo colour of a model family, for its bars in the score charts.
class BrandColor {
  final Color light;
  final Color dark;
  const BrandColor(this.light, [Color? dark]) : dark = dark ?? light;
}

/// Matched in order against the lowercased model name, then its GGUF
/// architecture; the first family whose key appears wins. Add a line to give a
/// new family its colour and, optionally, its logo (`assets/logos/<name>.svg`).
const _brands = <(List<String>, BrandColor, String?)>[
  // Qwen (Alibaba): purple-indigo mark; Qwen4 has the new blue logo.
  (['qwen4'], BrandColor(Color(0xFF615CED), Color(0xFF7B77F2)), 'qwen4'),
  (['qwen'], BrandColor(Color(0xFF615CED), Color(0xFF7B77F2)), 'qwen'),
  // Gemma (Google): blue.
  (['gemma'], BrandColor(Color(0xFF4285F4)), 'gemma4'),
  // Mistral AI (Mistral, Ministral, Magistral, Devstral): orange.
  (
    ['mistral', 'ministral', 'magistral', 'devstral'],
    BrandColor(Color(0xFFFA500F)),
    'mistral',
  ),
  // Liquid AI (LFM): black mark; light grey on the dark theme.
  (
    ['lfm', 'liquid'],
    BrandColor(Color(0xFF111111), Color(0xFFE4E4E7)),
    'liquid',
  ),
  // Danish Foundation Models (DFM / Munin / Mimir): Danish red.
  (['dfm', 'mimir'], BrandColor(Color(0xFFC8102E), Color(0xFFE0384F)), 'dfm'),
  // Meta Llama: Meta blue.
  (['llama'], BrandColor(Color(0xFF0668E1), Color(0xFF2D7FF0)), null),
  // Microsoft Phi: Microsoft blue.
  (['phi-', 'phi2', 'phi3', 'phi4'], BrandColor(Color(0xFF00A4EF)), null),
  // DeepSeek: blue whale.
  (['deepseek'], BrandColor(Color(0xFF4D6BFE)), null),
  // IBM Granite: IBM blue.
  (['granite'], BrandColor(Color(0xFF0F62FE), Color(0xFF4589FF)), 'ibm'),
  // Hugging Face SmolLM: yellow.
  (['smollm', 'smol'], BrandColor(Color(0xFFFFD21E)), null),
  // Ai2 OLMo: pink.
  (['olmo'], BrandColor(Color(0xFFF0529C)), null),
  // PrismML Bonsai: bonsai green. Its GGUF architecture is qwen3, so it needs
  // its own key or it would fall back to Qwen's colour.
  (['bonsai'], BrandColor(Color(0xFF2E7D4F), Color(0xFF4CC38A)), 'bonsai'),
  // Nanbeige: mint. The original mark is pale mint (#C6F2DC), kept for the
  // dark theme; the logo and light-theme bars use a deeper mint to read on white.
  (['nanbeige'], BrandColor(Color(0xFF34B27D), Color(0xFFC6F2DC)), 'nanbeige'),
  // OpenAI gpt-oss: black mark.
  (
    ['gpt-oss', 'gpt_oss', 'gptoss'],
    BrandColor(Color(0xFF111111), Color(0xFFE4E4E7)),
    null,
  ),
];

(BrandColor, String?)? _brand(String model, String? architecture) {
  for (final name in [model.toLowerCase(), ?architecture?.toLowerCase()]) {
    for (final (keys, color, logo) in _brands) {
      if (keys.any(name.contains)) return (color, logo);
    }
  }

  return null;
}

/// Bar colour for [model] (falls back to [architecture]), or null for an
/// unknown family.
Color? modelBrandColor(
  String model,
  String? architecture, {
  required bool dark,
}) {
  final color = _brand(model, architecture)?.$1;
  return color == null ? null : (dark ? color.dark : color.light);
}

/// Asset path of the family's logo (`assets/logos/*.svg`), or null.
String? modelLogo(String model, String? architecture) {
  final logo = _brand(model, architecture)?.$2;
  return logo == null ? null : 'assets/logos/$logo.svg';
}

final _sizeToken = RegExp(
  r'^(.+?)[-_](E?\d+(?:\.\d+)?[BM])(?=[-_.]|$)',
  caseSensitive: false,
);

/// `LFM3-1.7B-Q4_K_M` → `LFM3 (1.7B)`: the name before the size, then the
/// size; quantization and the rest are dropped. A name without a size token
/// is returned as is. Same rule as `scripts/score_charts.py`.
String shortModelName(String model) {
  final m = _sizeToken.firstMatch(model);
  return m == null ? model : '${m[1]} (${m[2]!.toUpperCase()})';
}

/// White or near-black, whichever reads better on [background].
Color onColor(Color background) => background.computeLuminance() > 0.45
    ? const Color(0xFF18181B)
    : Colors.white;
