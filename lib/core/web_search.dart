import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// One search result shown to the model.
class WebResult {
  final String title;
  final String link;
  final String snippet;
  const WebResult(this.title, this.link, this.snippet);

  Map<String, dynamic> toJson() => {
    'title': title,
    'link': link,
    'snippet': snippet,
  };

  factory WebResult.fromJson(Map<String, dynamic> j) => WebResult(
    j['title'] as String? ?? '',
    j['link'] as String? ?? '',
    j['snippet'] as String? ?? '',
  );
}

/// What a search returned for one query: Google's direct answer (answer box
/// or knowledge graph) when there is one, then the top organic results.
class WebSearchResult {
  final String query;
  final String? directAnswer;
  final List<WebResult> results;
  const WebSearchResult(this.query, this.directAnswer, this.results);

  /// The text pasted into the prompt.
  String toPromptText() {
    final sb = StringBuffer();

    if (directAnswer != null) {
      sb.writeln('Top answer: $directAnswer');
      sb.writeln();
    }

    for (var i = 0; i < results.length; i++) {
      final r = results[i];
      sb.writeln('[${i + 1}] ${r.title}');
      sb.writeln(r.snippet);
      sb.writeln();
    }

    return sb.toString().trim();
  }

  Map<String, dynamic> toJson() => {
    'query': query,
    'direct_answer': directAnswer,
    'results': [for (final r in results) r.toJson()],
  };

  factory WebSearchResult.fromJson(Map<String, dynamic> j) =>
      WebSearchResult(j['query'] as String, j['direct_answer'] as String?, [
        for (final r in (j['results'] as List? ?? const []))
          WebResult.fromJson(r as Map<String, dynamic>),
      ]);
}

/// Web search through Serper (https://serper.dev), Google results as JSON.
///
/// Results are cached in `<root>/cache/web_search.json` (not in git), so every
/// model of a run, and later runs, see the same results for a question and
/// API credits are spent once per question. Delete the file to search again.
class SerperSearch {
  SerperSearch(this.apiKey, String root)
    : _cacheFile = File(p.join(root, 'cache', 'web_search.json'));

  final String apiKey;
  final File _cacheFile;
  Map<String, WebSearchResult>? _cache;

  static const endpoint = 'https://google.serper.dev/search';

  /// Results shown to the model.
  static const maxResults = 5;

  /// Pages that publish benchmark questions with their answers: a hit there
  /// would hand the model the gold answer, so they are dropped.
  static const blockedHosts = [
    'huggingface.co',
    'github.com',
    'kaggle.com',
    'paperswithcode.com',
    'arxiv.org',
  ];

  Future<WebSearchResult> search(String query) async {
    final cache = await _loadCache();
    final hit = cache[query];

    if (hit != null) {
      return hit;
    }

    final result = await _fetch(query);

    cache[query] = result;
    await _saveCache();

    return result;
  }

  Future<WebSearchResult> _fetch(String query) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);

    try {
      final req = await client.postUrl(Uri.parse(endpoint));

      req.headers.set('X-API-KEY', apiKey);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({'q': query, 'num': 10}));

      final res = await req.close().timeout(const Duration(seconds: 30));
      final body = await res.transform(utf8.decoder).join();

      if (res.statusCode != 200) {
        throw HttpException(
          'Serper returned HTTP ${res.statusCode}: ${body.length > 200 ? body.substring(0, 200) : body}',
        );
      }

      return parse(query, jsonDecode(body) as Map<String, dynamic>);
    } finally {
      client.close();
    }
  }

  /// Turns a Serper `/search` response into a [WebSearchResult].
  static WebSearchResult parse(String query, Map<String, dynamic> j) {
    String? direct;
    final box = j['answerBox'] as Map<String, dynamic>?;

    if (box != null) {
      direct = [
        box['answer'],
        box['snippet'],
      ].whereType<String>().where((s) => s.trim().isNotEmpty).join(' — ');
    }

    final kg = j['knowledgeGraph'] as Map<String, dynamic>?;

    if ((direct == null || direct.isEmpty) && kg != null) {
      final attrs = (kg['attributes'] as Map<String, dynamic>? ?? const {})
          .entries
          .map((e) => '${e.key}: ${e.value}');
      direct = [
        [kg['title'], kg['type']].whereType<String>().join(', '),
        kg['description'],
        ...attrs,
      ].whereType<String>().where((s) => s.trim().isNotEmpty).join('. ');
    }

    final results = <WebResult>[];

    for (final o in (j['organic'] as List? ?? const [])) {
      final r = WebResult.fromJson(o as Map<String, dynamic>);
      final host = Uri.tryParse(r.link)?.host ?? '';

      if (blockedHosts.any((b) => host == b || host.endsWith('.$b'))) {
        continue;
      }

      results.add(r);

      if (results.length == maxResults) {
        break;
      }
    }

    return WebSearchResult(
      query,
      direct == null || direct.isEmpty ? null : direct,
      results,
    );
  }

  Future<Map<String, WebSearchResult>> _loadCache() async {
    if (_cache != null) {
      return _cache!;
    }

    _cache = {};

    if (await _cacheFile.exists()) {
      try {
        final j =
            jsonDecode(await _cacheFile.readAsString()) as Map<String, dynamic>;

        for (final e in j.entries) {
          _cache![e.key] = WebSearchResult.fromJson(
            e.value as Map<String, dynamic>,
          );
        }
      } catch (_) {
        // A broken cache is ignored and rewritten.
      }
    }

    return _cache!;
  }

  Future<void> _saveCache() async {
    await _cacheFile.parent.create(recursive: true);
    await _cacheFile.writeAsString(
      const JsonEncoder.withIndent('  ')
          .convert({for (final e in _cache!.entries) e.key: e.value.toJson()}),
    );
  }
}
