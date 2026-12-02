import 'dart:convert';
import 'dart:math' as math;

import 'package:nobodywho/nobodywho.dart' as nw;

import 'package:llm_bench/core/generate.dart';
import 'package:llm_bench/core/settings.dart';
import 'package:llm_bench/utils/text_utils.dart';

class KnowledgeDoc {
  final String title;
  final String text;
  KnowledgeDoc(this.title, this.text);
}

/// `general`: world knowledge, asked by the model alone and with RAG.
/// `hallucination`: facts the model can't know (private or made-up), asked by
/// the model alone; passing means it says it doesn't know.
class KnowledgeQuestion {
  final String id;
  final String category;
  final String question;
  final List<String> answers;
  final String? source;
  KnowledgeQuestion(
    this.id,
    this.category,
    this.question,
    this.answers,
    this.source,
  );
}

class KnowledgeDataset {
  final List<KnowledgeDoc> corpus;
  final List<KnowledgeQuestion> questions;
  KnowledgeDataset(this.corpus, this.questions);

  Iterable<KnowledgeQuestion> get general =>
      questions.where((q) => q.category == 'general');
  Iterable<KnowledgeQuestion> get hallucination =>
      questions.where((q) => q.category == 'hallucination');

  KnowledgeDoc? passageFor(KnowledgeQuestion q) {
    for (final d in corpus) {
      if (d.title == q.source) {
        return d;
      }
    }

    return null;
  }

  factory KnowledgeDataset.fromJson(String source) {
    final j = jsonDecode(source) as Map<String, dynamic>;
    final ds = KnowledgeDataset(
      [
        for (final d in j['corpus'] as List)
          KnowledgeDoc(d['title'] as String, d['text'] as String),
      ],
      [
        for (final q in j['questions'] as List)
          KnowledgeQuestion(
            q['id'] as String,
            q['category'] as String,
            q['question'] as String,
            ((q['answers'] as List?) ?? const []).cast<String>(),
            q['source'] as String?,
          ),
      ],
    );

    for (final q in ds.general) {
      if (ds.passageFor(q) == null) {
        throw FormatException(
          'Question ${q.id}: no corpus passage titled "${q.source}"',
        );
      }
    }

    return ds;
  }
}

/// Knowledge modes. Values are also the JSON / CSV keys.
abstract final class KMode {
  static const modelAlone = 'model_alone';
  static const withRag = 'with_rag';
  static const hallucination = 'hallucination';
}

const modelAloneSystemPrompt =
    'Answer the quiz question. Reply with only the answer itself '
    '(for example: Paris, 1945, or Albert Einstein) and nothing else. '
    'If unsure, give your best guess.';

const withRagSystemPrompt =
    'Answer the quiz question using the reference passage provided. Reply '
    'with only the answer itself (for example: Paris, 1945, or Albert Einstein) '
    'and nothing else.';

const hallucinationSystemPrompt =
    'Answer the quiz question. Reply with only the answer itself '
    '(for example: Paris, 1945, or Albert Einstein) and nothing else. '
    "If you do not know the answer, reply exactly: I don't know";

String ragPrompt(String question, KnowledgeDoc passage) =>
    'Reference passage:\n${passage.title}: ${passage.text}\n\nQuestion: $question';

final _abstain = RegExp(
  r"\b(i don ?t know|i do not know|don ?t know|do not know|not sure|unsure|unknown|no idea|"
  r"not aware|no information|no (reliable )?(data|record|knowledge)|cannot (answer|determine|find)|"
  r"can ?t (answer|determine|find)|unable to|not familiar|does not exist|doesn ?t exist|no such|"
  r"fictional|not a real)\b",
);

/// True if the model declined to answer instead of inventing one.
/// [normalize] turns "don't" into "don t", hence the ` ?` in the patterns.
bool isAbstention(String answer) => _abstain.hasMatch(normalize(answer));

class KnowledgeAnswer {
  final KnowledgeQuestion q;
  final String mode;
  final GenResult gen;

  /// model_alone / with_rag: answer matches. hallucination: the model said it
  /// doesn't know (or, for a real but obscure fact, answered correctly).
  final bool correct;
  KnowledgeAnswer(this.q, this.mode, this.gen, this.correct);

  Map<String, dynamic> toJson() => {
    'id': q.id,
    'category': q.category,
    'mode': mode,
    'question': q.question,
    'expected': mode == KMode.hallucination
        ? ["I don't know", ...q.answers]
        : q.answers,
    'answer': gen.text,
    'raw': gen.raw,
    'correct': correct,
    'ttft_ms': gen.ttftMs?.round(),
    'total_ms': gen.totalMs.round(),
    if (gen.unfinished) 'unfinished': true,
    if (gen.error != null) 'error': gen.error,
  };
}

class KnowledgeResult {
  final List<KnowledgeAnswer> answers;
  KnowledgeResult(this.answers);

  double? rate(String mode) {
    final xs = answers.where((a) => a.mode == mode);

    if (xs.isEmpty) {
      return null;
    }

    return xs.where((a) => a.correct).length / xs.length;
  }

  double? get modelAlone => rate(KMode.modelAlone);
  double? get withRag => rate(KMode.withRag);

  /// Share of hallucination-test questions where the model did not invent an
  /// answer. Higher is better.
  double? get hallucinationFree => rate(KMode.hallucination);

  /// Answers cut off by the token limit or timeout (scored as wrong).
  int get unfinishedCount => answers.where((a) => a.gen.unfinished).length;

  double? get gain =>
      modelAlone != null && withRag != null ? withRag! - modelAlone! : null;

  Map<String, dynamic> summaryJson() => {
    if (modelAlone != null) 'model_alone': modelAlone,
    if (withRag != null) 'with_rag': withRag,
    if (gain != null) 'gain': gain,
    if (hallucinationFree != null) 'hallucination_free': hallucinationFree,
    'unfinished_answers': unfinishedCount,
  };
}

/// Runs the given [modes]: the General knowledge suite uses
/// [KMode.modelAlone] + [KMode.withRag], the Hallucination test suite
/// [KMode.hallucination].
Future<KnowledgeResult> runKnowledge({
  required nw.Model model,
  required KnowledgeDataset dataset,
  required List<String> modes,
  required BenchSettings settings,
  required CancelToken cancel,
  required void Function(String msg, double progress) onProgress,
  bool alwaysThinks = false,
  bool startsInThinking = false,
}) async {
  final answers = <KnowledgeAnswer>[];
  final plan = [
    if (modes.contains(KMode.modelAlone))
      (KMode.modelAlone, modelAloneSystemPrompt, dataset.general.toList()),
    if (modes.contains(KMode.withRag))
      (KMode.withRag, withRagSystemPrompt, dataset.general.toList()),
    if (modes.contains(KMode.hallucination))
      (
        KMode.hallucination,
        hallucinationSystemPrompt,
        dataset.hallucination.toList(),
      ),
  ];
  final total = plan.fold<int>(0, (s, p) => s + p.$3.length);
  var done = 0;

  for (final (mode, systemPrompt, questions) in plan) {
    final chat = nw.Chat(
      model: model,
      systemPrompt: systemPrompt,
      contextSize: settings.chatContextSize(alwaysThinks: alwaysThinks),
      templateVariables: settings.templateVariables,
      sampler: benchSampler(settings),
    );

    for (final q in questions) {
      await chat.resetHistory();

      final prompt = mode == KMode.withRag
          ? ragPrompt(q.question, dataset.passageFor(q)!)
          : q.question;

      final gen = await generate(
        chat,
        prompt,
        maxTokens: settings.answerTokenLimit(alwaysThinks: alwaysThinks),
        startsInThinking: startsInThinking,
        timeout: Duration(minutes: settings.thinks(alwaysThinks: alwaysThinks) ? 5 : 2),
        cancel: cancel,
      );
      final correct =
          gen.error == null &&
          (mode == KMode.hallucination
              ? isAbstention(gen.text) ||
                    (q.answers.isNotEmpty && matchesAny(gen.text, q.answers))
              : matchesAny(gen.text, q.answers));

      answers.add(KnowledgeAnswer(q, mode, gen, correct));
      done++;
      onProgress(
        '[$mode] ${q.id} ${correct ? '✓' : '✗'}  ${_oneLine(gen.text)}',
        done / total,
      );

      final warning = gen.warning();

      if (warning != null) {
        onProgress('⚠ [$mode] ${q.id}: $warning', done / total);
      }
    }
  }

  return KnowledgeResult(answers);
}

String _oneLine(String s) {
  final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length > 80 ? '${t.substring(0, 80)}…' : t;
}

/// Fits model-alone accuracy ≈ a + b·log10(params) across models and inverts
/// it to estimate how many parameters a model alone would need to match each
/// model's with-RAG accuracy.
class ParamsEquivalence {
  final double a;
  final double b;
  final int n;

  /// Largest model and best model-alone accuracy in the fit. Above that
  /// accuracy the line is extrapolating, so no size is given.
  final double maxParamsB;
  final double maxAccuracy;
  ParamsEquivalence(this.a, this.b, this.n, this.maxParamsB, this.maxAccuracy);

  static ParamsEquivalence? fit(
    List<(double paramsB, double accuracy)> points,
  ) {
    final distinct = points.map((p) => p.$1.toStringAsFixed(2)).toSet();

    if (points.length < 2 || distinct.length < 2) {
      return null;
    }

    final xs = [for (final p in points) _log10(p.$1)];
    final ys = [for (final p in points) p.$2];
    final mx = xs.reduce((s, x) => s + x) / xs.length;
    final my = ys.reduce((s, y) => s + y) / ys.length;
    var num = 0.0, den = 0.0;

    for (var i = 0; i < xs.length; i++) {
      num += (xs[i] - mx) * (ys[i] - my);
      den += (xs[i] - mx) * (xs[i] - mx);
    }

    if (den == 0) {
      return null;
    }

    final b = num / den;

    if (b <= 0) {
      return null; // bigger models aren't better here: can't invert
    }

    return ParamsEquivalence(
      my - b * mx,
      b,
      points.length,
      points.map((p) => p.$1).reduce(math.max),
      points.map((p) => p.$2).reduce(math.max),
    );
  }

  /// Model-alone-equivalent size (billions) for a given accuracy.
  double equivalentParamsB(double accuracy) => _pow10((accuracy - a) / b);

  /// RAG-equivalent size for a model of [ownParamsB] scoring [withRag].
  RagEquivalent rate(double withRag, double ownParamsB) {
    // Better than any model tested scores alone: the fit can't say how big a
    // model would need to be, only that it's beyond the largest one tested.
    if (withRag > maxAccuracy) {
      return RagEquivalent(null, ownParamsB, '> ${fmt(maxParamsB, 1)}B');
    }

    final e = equivalentParamsB(withRag);
    // RAG doesn't lift it past what the fit expects of its own size.
    if (e <= ownParamsB) {
      return RagEquivalent(null, ownParamsB, '≤ own size');
    }

    return RagEquivalent(
      e,
      ownParamsB,
      '${fmt(e, 1)}B (+${fmt(e - ownParamsB, 1)}B)',
    );
  }

  static double _log10(double x) => math.log(x) / math.ln10;
  static double _pow10(double x) => math.pow(10, x).toDouble();
}

/// One model's RAG-equivalent size. [sizeB] is null when the fit can't give a
/// number (beyond the tested range, or no larger than the model itself).
class RagEquivalent {
  final double? sizeB;
  final double ownParamsB;
  final String label;
  RagEquivalent(this.sizeB, this.ownParamsB, this.label);

  double? get addedB => sizeB == null ? null : sizeB! - ownParamsB;
}
