class BenchSettings {
  bool runKnowledge;
  bool runHallucination;
  bool runPerformance;
  bool runAgentic;
  bool enableThinking;

  /// Write `score/<model>.json` after the run (only for models that ran every
  /// scored suite without errors).
  bool updateScore;

  int contextSize;

  /// Context for models that reason (thinking allowed, or a template that always
  /// thinks): the reasoning has to fit in it along with the prompt.
  int thinkingContextSize;
  int perfRepetitions;

  BenchSettings({
    this.runKnowledge = true,
    this.runHallucination = true,
    this.runPerformance = true,
    this.runAgentic = true,
    this.enableThinking = false,
    this.updateScore = false,
    this.contextSize = 4096,
    this.thinkingContextSize = 8192,
    this.perfRepetitions = 3,
  });

  /// A copy with *Allow thinking* set to [enabled].
  BenchSettings withThinking(bool enabled) => BenchSettings(
    runKnowledge: runKnowledge,
    runHallucination: runHallucination,
    runPerformance: runPerformance,
    runAgentic: runAgentic,
    enableThinking: enabled,
    updateScore: updateScore,
    contextSize: contextSize,
    thinkingContextSize: thinkingContextSize,
    perfRepetitions: perfRepetitions,
  );

  Map<String, bool> get templateVariables => {
    'enable_thinking': enableThinking,
  };

  bool thinks({bool alwaysThinks = false}) => enableThinking || alwaysThinks;

  /// Context size for the chats of the knowledge and agentic suites.
  int chatContextSize({bool alwaysThinks = false}) =>
      thinks(alwaysThinks: alwaysThinks) ? thinkingContextSize : contextSize;

  /// Max streamed tokens for short-answer tasks. Models that always think get
  /// the thinking budget even when thinking is off. The budget is derived from
  /// the context so prompt + answer always fit: a budget above the context
  /// makes llama.cpp fail with "context shift failed".
  int answerTokenLimit({bool alwaysThinks = false}) =>
      thinks(alwaysThinks: alwaysThinks) ? thinkingContextSize - 2048 : 96;

  /// Max streamed tokens for agentic cases; leaves room for the 15 tool
  /// definitions and the tool results, which also sit in the context.
  int agenticTokenLimit({bool alwaysThinks = false}) =>
      thinks(alwaysThinks: alwaysThinks) ? thinkingContextSize - 3072 : 512;

  /// Sampling for the knowledge and agentic suites. Greedy without thinking
  /// (deterministic). With thinking allowed: the model's own sampling from its
  /// GGUF metadata (`general.sampling.*`), because greedy decoding makes
  /// reasoning models loop until they run out of tokens.
  String get samplingDescription =>
      enableThinking ? "model's own (GGUF metadata)" : 'greedy';

  Map<String, dynamic> toJson() => {
    'run_knowledge': runKnowledge,
    'run_hallucination': runHallucination,
    'run_performance': runPerformance,
    'run_agentic': runAgentic,
    'enable_thinking': enableThinking,
    'update_score': updateScore,
    'context_size': contextSize,
    'thinking_context_size': thinkingContextSize,
    'sampling': samplingDescription,
    'perf_repetitions': perfRepetitions,
  };
}
