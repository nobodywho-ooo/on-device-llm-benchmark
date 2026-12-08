import 'package:nobodywho/nobodywho.dart' as nw;

import 'package:llm_bench/core/generate.dart';
import 'package:llm_bench/core/settings.dart';
import 'package:llm_bench/suites/agentic/cases.dart';
import 'package:llm_bench/suites/agentic/tools.dart';
import 'package:llm_bench/utils/text_utils.dart';

export 'package:llm_bench/suites/agentic/cases.dart';
export 'package:llm_bench/suites/agentic/tools.dart' show RecordedCall;

// ---------------------------------------------------------------------------
// Scoring
// ---------------------------------------------------------------------------

class CheckResult {
  final String check;
  final bool passed;
  final String? detail;
  CheckResult(this.check, this.passed, [this.detail]);
  Map<String, dynamic> toJson() => {
    'check': check,
    'passed': passed,
    if (detail != null) 'detail': detail,
  };
}

class AgenticCaseResult {
  final AgenticCase c;
  final List<RecordedCall> calls;
  final GenResult gen;
  final List<CheckResult> checks;
  AgenticCaseResult(this.c, this.calls, this.gen, this.checks);

  bool get passed => checks.every((x) => x.passed);
  double get score =>
      checks.isEmpty ? 0 : checks.where((x) => x.passed).length / checks.length;

  Map<String, dynamic> toJson() => {
    'id': c.id,
    'prompt': c.prompt,
    'expected_tools': [for (final e in c.expected) e.name],
    'calls': [for (final x in calls) x.toJson()],
    'answer': gen.text,
    'passed': passed,
    'score': double.parse(score.toStringAsFixed(3)),
    'checks': [for (final x in checks) x.toJson()],
    'total_ms': gen.totalMs.round(),
    if (gen.unfinished) 'unfinished': true,
    if (gen.error != null) 'error': gen.error,
  };
}

List<CheckResult> scoreCase(
  AgenticCase c,
  List<RecordedCall> calls,
  String answer,
) {
  final checks = <CheckResult>[];
  final called = calls.map((x) => x.name).toList();

  if (c.expectsNoTools) {
    checks.add(
      CheckResult(
        'no tool called',
        calls.isEmpty,
        calls.isEmpty ? null : called.join(', '),
      ),
    );
  } else {
    final expectedNames = c.expected.map((e) => e.name).toSet();
    final calledSet = called.toSet();

    checks.add(
      CheckResult(
        'right tools selected',
        calledSet.containsAll(expectedNames),
        'expected ${expectedNames.join(', ')}; got ${called.isEmpty ? 'none' : called.join(', ')}',
      ),
    );
    final extra = calledSet
        .difference(expectedNames)
        .difference(c.allowed.toSet());

    checks.add(
      CheckResult(
        'no unnecessary tools',
        extra.isEmpty,
        extra.isEmpty ? null : extra.join(', '),
      ),
    );

    for (final e in c.expected.where((e) => e.args.isNotEmpty)) {
      final candidates = calls.where((x) => x.name == e.name).toList();
      final ok = candidates.any(
        (x) => e.args.entries.every((a) => a.value.test(x.args[a.key])),
      );

      checks.add(
        CheckResult(
          '${e.name} arguments',
          ok,
          '${e.args.entries.map((a) => '${a.key} ${a.value.description}').join('; ')}'
              '${candidates.isEmpty ? '' : ' — got ${candidates.map((x) => x.args).join(' / ')}'}',
        ),
      );
    }
    for (final (a, b) in c.order) {
      final ia = called.indexOf(a), ib = called.indexOf(b);
      checks.add(CheckResult('$a before $b', ia >= 0 && ib >= 0 && ia < ib));
    }
    for (final e in c.callCounts.entries) {
      final n = called.where((x) => x == e.key).length;
      checks.add(
        CheckResult('${e.key} called ${e.value}×', n == e.value, 'got $n'),
      );
    }
    if (calls.length >= ToolRecorder.maxCalls) {
      checks.add(
        CheckResult('no tool-call loop', false, '${calls.length} calls'),
      );
    }
  }
  for (final f in c.forbidden) {
    checks.add(CheckResult('does not call $f', !called.contains(f)));
  }
  if (c.answerContains.isNotEmpty) {
    final n = normalize(answer).replaceAll(' ', '');
    final ok = c.answerContains.any(
      (s) => n.contains(normalize(s).replaceAll(' ', '')),
    );
    checks.add(CheckResult('final answer uses result', ok));
  }
  if (c.answerContainsAll.isNotEmpty) {
    final n = normalize(answer).replaceAll(' ', '');
    final missing = c.answerContainsAll
        .where((s) => !n.contains(normalize(s).replaceAll(' ', '')))
        .toList();
    checks.add(
      CheckResult(
        'final answer has ${c.answerContainsAll.join(', ')}',
        missing.isEmpty,
        missing.isEmpty ? null : 'missing ${missing.join(', ')}',
      ),
    );
  }
  return checks;
}

class AgenticResult {
  final List<AgenticCaseResult> cases;
  AgenticResult(this.cases);

  double get passRate =>
      cases.isEmpty ? 0 : cases.where((c) => c.passed).length / cases.length;
  double get meanScore => cases.isEmpty
      ? 0
      : cases.map((c) => c.score).reduce((a, b) => a + b) / cases.length;

  double _rate(Iterable<AgenticCaseResult> xs) =>
      xs.isEmpty ? double.nan : xs.where((c) => c.passed).length / xs.length;
  double get toolCasePassRate => _rate(cases.where((c) => !c.c.expectsNoTools));
  double get noToolCasePassRate =>
      _rate(cases.where((c) => c.c.expectsNoTools));

  Map<String, dynamic> summaryJson() => {
    'suite_version': agenticSuiteVersion,
    'pass_rate': passRate,
    'mean_check_score': meanScore,
    'tool_cases_pass_rate': toolCasePassRate.isNaN ? null : toolCasePassRate,
    'no_tool_cases_pass_rate': noToolCasePassRate.isNaN
        ? null
        : noToolCasePassRate,
  };
}

Future<AgenticResult> runAgentic({
  required nw.Model model,
  required BenchSettings settings,
  required CancelToken cancel,
  required void Function(String msg, double progress) onProgress,
  bool alwaysThinks = false,
  bool startsInThinking = false,
  String? architecture,
}) async {
  final rec = ToolRecorder();
  final chat = nw.Chat(
    model: model,
    systemPrompt: agenticSystemPrompt,
    contextSize: settings.chatContextSize(alwaysThinks: alwaysThinks),
    templateVariables: settings.templateVariables,
    tools: buildTools(rec),
    sampler: benchSampler(settings, architecture: architecture),
  );
  rec.onRunaway = chat.stopGeneration;

  final results = <AgenticCaseResult>[];
  for (var i = 0; i < agenticCases.length; i++) {
    final c = agenticCases[i];

    await chat.resetHistory();
    rec.calls.clear();

    final gen = await generate(
      chat,
      c.prompt,
      maxTokens: settings.agenticTokenLimit(alwaysThinks: alwaysThinks),
      startsInThinking: startsInThinking,
      timeout: Duration(
        minutes: settings.thinks(alwaysThinks: alwaysThinks) ? 6 : 3,
      ),
      cancel: cancel,
    );

    final calls = List<RecordedCall>.of(rec.calls);
    final r = AgenticCaseResult(c, calls, gen, scoreCase(c, calls, gen.text));

    results.add(r);

    onProgress(
      '[${c.id}] ${r.passed ? '✓' : '✗'}  ${calls.isEmpty ? 'no tools' : calls.join(' → ')}',
      (i + 1) / agenticCases.length,
    );

    final warning = gen.warning();

    if (warning != null) {
      onProgress('⚠ [${c.id}]: $warning', (i + 1) / agenticCases.length);
    }
  }

  return AgenticResult(results);
}
