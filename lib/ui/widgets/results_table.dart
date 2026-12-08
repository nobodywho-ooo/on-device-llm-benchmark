import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:llm_bench/core/runner.dart';
import 'package:llm_bench/utils/text_utils.dart';

String _pct(double? v) =>
    v == null || v.isNaN ? '–' : '${(v * 100).toStringAsFixed(0)}%';

class ResultsTable extends StatelessWidget {
  final RunReport report;
  const ResultsTable({super.key, required this.report});

  @override
  Widget build(BuildContext context) {
    final eq = report.equivalence;
    const headers = [
      'Model',
      'Params',
      'Q',
      'TTFT short',
      'TTFT long',
      'Decode',
      'Prefill',
      'Model alone',
      'With web search',
      'Search-equivalent size',
      'Hallucination-free',
      'Agentic',
    ];
    const widths = [
      210.0,
      85.0,
      90.0,
      100.0,
      100.0,
      100.0,
      100.0,
      120.0,
      100.0,
      170.0,
      150.0,
      90.0,
    ];

    final rows = <List<String>>[
      for (final m in report.models)
        () {
          final short = m.performance?.summary('short_prompt');
          final long = m.performance?.summary('long_prompt');
          final cb = m.knowledge?.modelAlone;
          final ws = m.knowledge?.withWebSearch;
          final eqCell = eq != null && ws != null && m.paramsB != null ? eq.rate(ws, m.paramsB!).label : '–';
          return [
            '${m.displayName}${m.error != null ? '  ⚠ ${m.error}' : ''}',
            '${fmt(m.paramsB, 2)}B',
            m.entry.info?.quantization ?? '?',
            short == null ? '–' : '${fmt(short.ttftMs, 0)} ms',
            long == null ? '–' : '${fmt(long.ttftMs, 0)} ms',
            short == null ? '–' : '${fmt(short.decodeTokPerSec)} t/s',
            long == null ? '–' : '${fmt(long.prefillTokPerSec, 0)} t/s',
            _pct(cb),
            _pct(ws),
            eqCell,
            _pct(m.hallucination?.hallucinationFree),
            m.agentic == null ? '–' : _pct(m.agentic!.passRate),
          ];
        }(),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ShadTable.list(
            columnSpanExtent: (i) => FixedTableSpanExtent(widths[i]),
            header: [
              for (final h in headers) ShadTableCell.header(child: Text(h)),
            ],
            children: [
              for (final r in rows)
                [
                  for (final c in r)
                    ShadTableCell(
                      child: Text(c, overflow: TextOverflow.ellipsis),
                    ),
                ],
            ],
          ),
        ),
      ],
    );
  }
}
