import 'package:nobodywho/nobodywho.dart' as nw;

import 'package:llm_bench/suites/agentic/calculator.dart';
import 'package:llm_bench/utils/text_utils.dart';

// Tool parameter names are snake_case on purpose: they are the names the model sees.
// ignore_for_file: non_constant_identifier_names

class RecordedCall {
  final String name;
  final Map<String, dynamic> args;
  RecordedCall(this.name, this.args);
  Map<String, dynamic> toJson() => {'name': name, 'args': args};
  @override
  String toString() => '$name(${args.entries.map((e) => '${e.key}: ${e.value}').join(', ')})';
}

class ToolRecorder {
  final calls = <RecordedCall>[];
  static const maxCalls = 8;

  /// Called when the model loops on tools; stops generation.
  void Function()? onRunaway;

  String record(String name, Map<String, dynamic> args, String result) {
    calls.add(RecordedCall(name, args));
    if (calls.length >= maxCalls) onRunaway?.call();
    return result;
  }
}

/// Mock world: the user is in Copenhagen, today is 2026-11-26 (Thursday).
const benchToday = '2026-11-26';

List<nw.Tool> buildTools(ToolRecorder rec) => [
  nw.Tool(
    name: 'get_location',
    description: "Get the user's current location (city, country, coordinates).",
    function: () => rec.record('get_location', {},
        '{"city": "Copenhagen", "country": "Denmark", "latitude": 55.68, "longitude": 12.57, "timezone": "Europe/Copenhagen"}'),
  ),
  nw.Tool(
    name: 'get_weather',
    description: 'Get the current weather for a city.',
    parameterDescriptions: {'city': 'City name, e.g. "Paris"'},
    function: ({required String city}) => rec.record('get_weather', {'city': city},
        '{"city": "$city", "temperature_c": 7, "condition": "light rain", "wind_kmh": 18}'),
  ),
  nw.Tool(
    name: 'get_current_time',
    description: 'Get the current local time in a timezone.',
    parameterDescriptions: {'timezone': 'IANA timezone, e.g. "Europe/Paris"'},
    function: ({required String timezone}) => rec.record(
        'get_current_time', {'timezone': timezone}, '{"timezone": "$timezone", "time": "14:32"}'),
  ),
  nw.Tool(
    name: 'search_contacts',
    description: "Search the user's address book by name. Returns name and email.",
    parameterDescriptions: {'name': 'Name (or part of it) to search for'},
    function: ({required String name}) => rec.record('search_contacts', {'name': name},
        normalize(name).contains('alice')
            ? '[{"name": "Alice Martin", "email": "alice.martin@example.com"}]'
            : '[]'),
  ),
  nw.Tool(
    name: 'send_email',
    description: 'Send an email.',
    parameterDescriptions: {
      'to': 'Recipient email address',
      'subject': 'Email subject',
      'body': 'Email body',
    },
    function: ({required String to, required String subject, required String body}) =>
        rec.record('send_email', {'to': to, 'subject': subject, 'body': body}, '{"status": "sent"}'),
  ),
  nw.Tool(
    name: 'calculate',
    description: 'Evaluate an arithmetic expression (+, -, *, /, parentheses).',
    parameterDescriptions: {'expression': 'Expression, e.g. "(2 + 3) * 4"'},
    function: ({required String expression}) {
      String result;
      try {
        result = Calculator(expression).parse().toString();
      } catch (e) {
        result = 'Error: invalid expression';
      }
      return rec.record('calculate', {'expression': expression}, result);
    },
  ),
  nw.Tool(
    name: 'convert_currency',
    description: 'Convert an amount of money between currencies (ISO codes like EUR, USD).',
    parameterDescriptions: {
      'amount': 'Amount to convert',
      'from_currency': 'Source currency ISO code',
      'to_currency': 'Target currency ISO code',
    },
    function: ({required double amount, required String from_currency, required String to_currency}) =>
        rec.record('convert_currency',
            {'amount': amount, 'from_currency': from_currency, 'to_currency': to_currency},
            '{"result": ${(amount * 1.08).toStringAsFixed(2)}, "currency": "$to_currency"}'),
  ),
  nw.Tool(
    name: 'set_timer',
    description: 'Start a countdown timer.',
    parameterDescriptions: {'minutes': 'Duration in minutes'},
    function: ({required int minutes}) =>
        rec.record('set_timer', {'minutes': minutes}, '{"status": "timer set", "minutes": $minutes}'),
  ),
  nw.Tool(
    name: 'create_calendar_event',
    description: "Create an event in the user's calendar.",
    parameterDescriptions: {
      'title': 'Event title',
      'date': 'Date as YYYY-MM-DD',
      'time': 'Start time as HH:MM (24h)',
    },
    function: ({required String title, required String date, required String time}) =>
        rec.record('create_calendar_event', {'title': title, 'date': date, 'time': time},
            '{"status": "created"}'),
  ),
];
