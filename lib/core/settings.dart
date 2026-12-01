class BenchSettings {
  bool runKnowledge;
  bool runHallucination;
  bool runPerformance;
  bool runAgentic;
  bool enableThinking;

  int contextSize;
  int perfRepetitions;

  BenchSettings({
    this.runKnowledge = true,
    this.runHallucination = true,
    this.runPerformance = true,
    this.runAgentic = true,
    this.enableThinking = false,
    this.contextSize = 4096,
    this.perfRepetitions = 3,
  });

  Map<String, bool> get templateVariables => {
    'enable_thinking': enableThinking,
  };

  /// Max streamed tokens for short-answer tasks. Models that always think
  /// get the thinking budget even when thinking is off.
  int answerTokenLimit({bool alwaysThinks = false}) => enableThinking || alwaysThinks ? 1536 : 96;

  /// Max streamed tokens for agentic (tool-calling) cases.
  int agenticTokenLimit({bool alwaysThinks = false}) => enableThinking || alwaysThinks ? 3072 : 512;

  Map<String, dynamic> toJson() => {
    'run_knowledge': runKnowledge,
    'run_hallucination': runHallucination,
    'run_performance': runPerformance,
    'run_agentic': runAgentic,
    'enable_thinking': enableThinking,
    'context_size': contextSize,
    'perf_repetitions': perfRepetitions,
  };
}
