import 'package:material_ui/material_ui.dart';

/// Logo colour of a model family, for its bars in the score charts.
class BrandColor {
  final Color light;
  final Color dark;
  const BrandColor(this.light, [Color? dark]) : dark = dark ?? light;
}

/// Matched in order against the lowercased model name, then its GGUF
/// architecture; the first family whose key appears wins. Add a line to give a
/// new family its colour.
const _brands = <(List<String>, BrandColor)>[
  // Qwen (Alibaba): purple-indigo mark.
  (['qwen'], BrandColor(Color(0xFF615CED), Color(0xFF7B77F2))),
  // Gemma (Google): blue.
  (['gemma'], BrandColor(Color(0xFF4285F4))),
  // Mistral AI (Mistral, Ministral, Magistral, Devstral): orange.
  (
    ['mistral', 'ministral', 'magistral', 'devstral'],
    BrandColor(Color(0xFFFA500F)),
  ),
  // Liquid AI (LFM): black mark; light grey on the dark theme.
  (['lfm', 'liquid'], BrandColor(Color(0xFF111111), Color(0xFFE4E4E7))),
  // Danish Foundation Models (DFM / Munin / Mimir): Danish red.
  (['dfm', 'mimir'], BrandColor(Color(0xFFC8102E), Color(0xFFE0384F))),
  // Meta Llama: Meta blue.
  (['llama'], BrandColor(Color(0xFF0668E1), Color(0xFF2D7FF0))),
  // Microsoft Phi: Microsoft blue.
  (['phi-', 'phi2', 'phi3', 'phi4'], BrandColor(Color(0xFF00A4EF))),
  // DeepSeek: blue whale.
  (['deepseek'], BrandColor(Color(0xFF4D6BFE))),
  // IBM Granite: IBM blue.
  (['granite'], BrandColor(Color(0xFF0F62FE), Color(0xFF4589FF))),
  // Hugging Face SmolLM: yellow.
  (['smollm', 'smol'], BrandColor(Color(0xFFFFD21E))),
  // Ai2 OLMo: pink.
  (['olmo'], BrandColor(Color(0xFFF0529C))),
  // PrismML Bonsai: bonsai green. Its GGUF architecture is qwen3, so it needs
  // its own key or it would fall back to Qwen's colour.
  (['bonsai'], BrandColor(Color(0xFF2E7D4F), Color(0xFF4CC38A))),
  // OpenAI gpt-oss: black mark.
  (
    ['gpt-oss', 'gpt_oss', 'gptoss'],
    BrandColor(Color(0xFF111111), Color(0xFFE4E4E7)),
  ),
];

/// Bar colour for [model] (falls back to [architecture]), or null for an
/// unknown family.
Color? modelBrandColor(
  String model,
  String? architecture, {
  required bool dark,
}) {
  for (final name in [model.toLowerCase(), ?architecture?.toLowerCase()]) {
    for (final (keys, color) in _brands) {
      if (keys.any(name.contains)) {
        return dark ? color.dark : color.light;
      }
    }
  }

  return null;
}

/// White or near-black, whichever reads better on [background].
Color onColor(Color background) => background.computeLuminance() > 0.45
    ? const Color(0xFF18181B)
    : Colors.white;
