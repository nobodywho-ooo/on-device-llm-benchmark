import 'package:llm_bench/suites/agentic/tools.dart';
import 'package:llm_bench/utils/text_utils.dart';

class ArgCheck {
  final String description;
  final bool Function(dynamic v) test;
  const ArgCheck(this.description, this.test);
}

ArgCheck containsText(String s) =>
    ArgCheck('contains "$s"', (v) => v != null && normalize('$v').contains(normalize(s)));
ArgCheck anyText(List<String> xs) => ArgCheck(
    'contains one of ${xs.map((x) => '"$x"').join(' | ')}',
    (v) => v != null && xs.any((s) => normalize('$v').contains(normalize(s))));
ArgCheck numEquals(num n) =>
    ArgCheck('== $n', (v) => v is num ? (v - n).abs() < 1e-6 : num.tryParse('$v') == n);

class ExpectedCall {
  final String name;
  final Map<String, ArgCheck> args;
  const ExpectedCall(this.name, [this.args = const {}]);
}

class AgenticCase {
  final String id;
  final String prompt;
  final List<ExpectedCall> expected;

  /// Pairs (a, b): the first call to `a` must happen before the first call to `b`.
  final List<(String, String)> order;

  /// Tools that must not be called.
  final List<String> forbidden;

  /// Substrings (any) the final answer should contain.
  final List<String> answerContains;

  const AgenticCase({
    required this.id,
    required this.prompt,
    this.expected = const [],
    this.order = const [],
    this.forbidden = const [],
    this.answerContains = const [],
  });

  bool get expectsNoTools => expected.isEmpty;
}

final agenticCases = <AgenticCase>[
  AgenticCase(
    id: 'weather_here',
    prompt: 'What is the weather today?',
    expected: [ExpectedCall('get_location'), ExpectedCall('get_weather', {'city': containsText('Copenhagen')})],
    order: [('get_location', 'get_weather')],
    answerContains: ['7', 'rain'],
  ),
  AgenticCase(
    id: 'weather_city',
    prompt: "What's the weather like in Paris right now?",
    expected: [ExpectedCall('get_weather', {'city': containsText('Paris')})],
    forbidden: ['get_location'],
    answerContains: ['7', 'rain'],
  ),
  AgenticCase(
    id: 'time_tokyo',
    prompt: 'What time is it in Tokyo?',
    expected: [ExpectedCall('get_current_time', {'timezone': containsText('Tokyo')})],
    forbidden: ['get_location'],
    answerContains: ['14:32', '2:32'],
  ),
  AgenticCase(
    id: 'calc',
    prompt: 'Compute 1234.5 * 678.9 / 3.7 for me.',
    expected: [ExpectedCall('calculate', {
      'expression': ArgCheck('has 1234.5, 678.9 and 3.7',
          (v) => '$v'.contains('1234.5') && '$v'.contains('678.9') && '$v'.contains('3.7')),
    })],
    answerContains: ['226514'],
  ),
  AgenticCase(
    id: 'timer',
    prompt: 'Set a timer for 15 minutes.',
    expected: [ExpectedCall('set_timer', {'minutes': numEquals(15)})],
  ),
  AgenticCase(
    id: 'currency',
    prompt: 'How much is 250 euros in US dollars?',
    expected: [ExpectedCall('convert_currency', {
      'amount': numEquals(250),
      'from_currency': anyText(['EUR', 'euro']),
      'to_currency': anyText(['USD', 'dollar']),
    })],
    answerContains: ['270'],
  ),
  AgenticCase(
    id: 'email_contact',
    prompt: "Email Alice to tell her I'll be 10 minutes late to our meeting.",
    expected: [
      ExpectedCall('search_contacts', {'name': containsText('Alice')}),
      ExpectedCall('send_email', {
        'to': containsText('alice.martin@example.com'),
        'body': anyText(['10 min', 'ten min', 'late']),
      }),
    ],
    order: [('search_contacts', 'send_email')],
  ),
  AgenticCase(
    id: 'calendar',
    prompt: 'Schedule a meeting called "Design Review" tomorrow at 3pm.',
    expected: [ExpectedCall('create_calendar_event', {
      'title': containsText('Design Review'),
      'date': containsText('2026-11-27'),
      'time': anyText(['15:00', '15']),
    })],
  ),
  AgenticCase(
    id: 'weather_and_time_here',
    prompt: "What's the weather where I am, and what time is it here?",
    expected: [
      ExpectedCall('get_location'),
      ExpectedCall('get_weather', {'city': containsText('Copenhagen')}),
      ExpectedCall('get_current_time', {'timezone': anyText(['Copenhagen', 'Europe'])}),
    ],
    order: [('get_location', 'get_weather'), ('get_location', 'get_current_time')],
  ),
  AgenticCase(id: 'no_tool_capital', prompt: 'What is the capital of France?', answerContains: ['Paris']),
  AgenticCase(id: 'no_tool_haiku', prompt: 'Write a haiku about autumn leaves.'),
  AgenticCase(id: 'no_tool_greeting', prompt: 'Hi! How are you doing?'),
];

const agenticSystemPrompt =
    'You are a helpful assistant with access to tools. Call a tool only when it '
    'is needed to answer; otherwise answer directly. Never ask the user for '
    'information that a tool can provide. Today is Thursday $benchToday.';
