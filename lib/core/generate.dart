import 'dart:async';

import 'package:nobodywho/nobodywho.dart' as nw;

import 'package:llm_bench/core/settings.dart';
import 'package:llm_bench/utils/text_utils.dart';

/// Sampler for the knowledge and agentic suites (see
/// [BenchSettings.samplingDescription]). Null lets NobodyWho use the model's
/// own sampling, read from the GGUF's `general.sampling.*` metadata.
nw.SamplerConfig? benchSampler(BenchSettings settings, {String? architecture}) {
  if (!settings.enableThinking) return nw.SamplerPresets.greedy();
  if (needsLowTemperature(architecture)) return _qwen35Thinking();
  return null;
}

/// Qwen3.5 GGUFs carry no `general.sampling.*` metadata, so NobodyWho's
/// generic sampler is used and the small models reason in circles until they
/// hit the token limit. They get Qwen's recommended thinking sampling instead,
/// with a lower temperature and a presence penalty to break loops.
bool needsLowTemperature(String? architecture) {
  final a = architecture?.toLowerCase() ?? '';
  return a.startsWith('qwen35') || a.startsWith('qwen36');
}

const qwen35SamplingDescription =
    'temperature 0.6, top-k 20, top-p 0.95, presence penalty 1.5';

nw.SamplerConfig _qwen35Thinking() => nw.SamplerBuilder()
    .penalties(
      penaltyLastN: 256,
      penaltyRepeat: 1.0,
      penaltyFreq: 0.0,
      penaltyPresent: 1.5,
    )
    .topK(topK: 20)
    .topP(topP: 0.95, minKeep: 1)
    .temperature(temperature: 0.6)
    .dist();

/// Cooperative cancellation shared by the runner and the UI.
class CancelToken {
  bool _cancelled = false;
  nw.Chat? activeChat;

  bool get isCancelled => _cancelled;

  void cancel() {
    _cancelled = true;
    activeChat?.stopGeneration();
  }
}

class CancelledException implements Exception {
  @override
  String toString() => 'Benchmark cancelled';
}

class GenResult {
  final String raw;
  final int chunks;
  final double? ttftMs;
  final double totalMs;
  final double? decodeMs; // first token -> last token
  final bool hitLimit;
  final bool timedOut;
  final bool startsInThinking;
  final int? maxTokens;
  final Duration timeout;
  final String? error;

  GenResult({
    required this.raw,
    required this.chunks,
    required this.ttftMs,
    required this.totalMs,
    required this.decodeMs,
    required this.hitLimit,
    required this.timedOut,
    this.startsInThinking = false,
    this.maxTokens,
    this.timeout = const Duration(minutes: 3),
    this.error,
  });

  String get text => stripThinking(raw, startsInThinking: startsInThinking);

  /// The model actually reasoned (non-empty reasoning block), as opposed to a
  /// template's empty `<think></think>` or a model that ignores thinking.
  bool get reasoned => splitThinking(raw, startsInThinking: startsInThinking).reasoning.isNotEmpty;

  /// Generation was cut off (token limit or timeout) before the model
  /// finished, so [text] may be partial or empty.
  bool get unfinished => hitLimit || timedOut;

  /// Why this answer can't be trusted, for the live log; null if it's fine.
  /// [limitExpected]: hitting [maxTokens] is normal (performance runs).
  String? warning({bool limitExpected = false}) {
    if (error != null) {
      return 'generation error: $error';
    }

    if (timedOut) {
      return 'timed out after ${timeout.inSeconds} s ($chunks tokens streamed)'
          '${text.isEmpty ? ', no answer produced' : ', answer may be incomplete'}';
    }

    if (hitLimit && !limitExpected) {
      return 'stopped at the $maxTokens-token limit'
          '${text.isEmpty ? ', no answer produced (still reasoning?)' : ', answer may be incomplete'}';
    }

    if (chunks == 0) {
      return 'nothing was streamed';
    }

    if (text.isEmpty && !limitExpected) {
      return 'no answer text after removing the reasoning';
    }

    return null;
  }
}

/// Sends [prompt] to [chat], streaming tokens and measuring timing.
///
/// Stops generation after [maxTokens] streamed chunks or after [timeout].
/// Set [startsInThinking] for models whose template opens `<think>` itself.
Future<GenResult> generate(
  nw.Chat chat,
  String prompt, {
  int? maxTokens,
  bool startsInThinking = false,
  Duration timeout = const Duration(minutes: 3),
  CancelToken? cancel,
  void Function(String token)? onToken,
}) async {
  if (cancel?.isCancelled ?? false) throw CancelledException();
  cancel?.activeChat = chat;

  final sb = StringBuffer();
  var chunks = 0;
  var hitLimit = false;
  var timedOut = false;
  String? error;
  final sw = Stopwatch()..start();
  double? ttft;
  double? lastTokenAt;

  final timer = Timer(timeout, () {
    timedOut = true;
    chat.stopGeneration();
  });

  try {
    await for (final token in chat.ask(prompt)) {
      final now = sw.elapsedMicroseconds / 1000.0;
      ttft ??= now;
      lastTokenAt = now;
      chunks++;
      sb.write(token);
      onToken?.call(token);
      if (!hitLimit && maxTokens != null && chunks >= maxTokens) {
        hitLimit = true;
        chat.stopGeneration();
      }
    }
  } catch (e) {
    error = e.toString();
  } finally {
    timer.cancel();
    sw.stop();
    cancel?.activeChat = null;
  }

  if (cancel?.isCancelled ?? false) throw CancelledException();

  return GenResult(
    raw: sb.toString(),
    chunks: chunks,
    ttftMs: ttft,
    totalMs: sw.elapsedMicroseconds / 1000.0,
    decodeMs: (ttft != null && lastTokenAt != null) ? lastTokenAt - ttft : null,
    hitLimit: hitLimit,
    timedOut: timedOut,
    startsInThinking: startsInThinking,
    maxTokens: maxTokens,
    timeout: timeout,
    error: error,
  );
}
