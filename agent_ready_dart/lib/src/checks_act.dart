import 'dart:convert';

import 'package:agent_ready/src/context.dart';
import 'package:agent_ready/src/formats.dart';
import 'package:agent_ready/src/site.dart';

const Map<String, Object> _initialize = {
  'jsonrpc': '2.0',
  'id': 1,
  'method': 'initialize',
  'params': {
    'protocolVersion': '2025-06-18',
    'capabilities': <String, Object>{},
    'clientInfo': {'name': 'agentready-check', 'version': '1'},
  },
};

const Set<String> _methods = {'get', 'post', 'put', 'patch', 'delete'};

Future<Object?> _json(Context context, String path) async {
  final answer = await context.site.get(path);
  if (answer.status != 200) return null;
  try {
    return jsonOf(answer.body);
  } on FormatException {
    return null;
  }
}

Future<void> _checkAuth(Context context) async {
  final resource = await _json(
    context,
    '/.well-known/oauth-protected-resource',
  );
  final server = await _json(
    context,
    '/.well-known/oauth-authorization-server',
  );
  final found =
      (resource is Map && resource.containsKey('resource')) ||
      (server is Map && server.containsKey('issuer'));
  const missing =
      'no OAuth metadata under /.well-known '
      '(oauth-protected-resource / oauth-authorization-server)';
  context.report.verdict('AR-ACT-01', [
    if (!found) missing,
  ], 'OAuth metadata discoverable under /.well-known');
}

/// Whether Python takes [value] for true.
bool _truthy(Object? value) => switch (value) {
  null || false || '' => false,
  final num number => number != 0,
  final List<Object?> list => list.isNotEmpty,
  final Map<Object?, Object?> map => map.isNotEmpty,
  _ => true,
};

Future<void> _checkOpenApi(Context context) async {
  final report = context.report;
  final document = await _json(context, '/openapi.json');
  if (document is! Map || document['openapi'] is! String) {
    report.fail(
      'AR-ACT-02',
      '/openapi.json missing or not an OpenAPI document',
    );
    return;
  }
  final operations = [
    if (document['paths'] case final Map<Object?, Object?> paths)
      for (final item in paths.values)
        if (item is Map)
          for (final MapEntry(:key, :value) in item.entries)
            if (_methods.contains(key)) value,
  ];
  final missing = operations
      .where((o) => o is! Map || !_truthy(o['operationId']))
      .length;
  report.verdict('AR-ACT-02', [
    if (operations.isEmpty) 'no operations in paths',
    if (missing > 0) '$missing operations lack operationId',
  ], '/openapi.json describes ${operations.length} operations');
}

/// Whether `/mcp` answers `initialize`, or asks for a login as it should.
Future<bool> _mcpAnswers(HttpSite site) async {
  final answer = await site.request(
    '/mcp',
    data: jsonEncode(_initialize),
    headers: {
      'content-type': 'application/json',
      'accept': 'application/json, text/event-stream',
    },
  );
  if (answer.status == 401) {
    return answer.headers.containsKey('www-authenticate');
  }
  return answer.status == 200 &&
      answer.text.contains('"jsonrpc"') &&
      answer.text.contains('"result"');
}

/// AR-ACT-03 MCP at `/mcp`, 04 its card in the catalog, 10 some interface.
Future<void> checkMcp(Context context) async {
  final Context(:site, :report) = context;
  if (site is HttpSite) {
    final answers = await _mcpAnswers(site);
    const silent =
        '/mcp does not answer an MCP initialize (nor 401 + WWW-Authenticate)';
    report
      ..verdict('AR-ACT-03', [
        if (!answers) silent,
      ], '/mcp answers MCP initialize')
      ..verdict('AR-ACT-10', [
        if (!answers)
          'no MCP server at /mcp; a CLI (AR-ACT-06) cannot be auto-detected',
      ], 'agents can act through /mcp');
  } else {
    report
      ..skip('AR-ACT-03', '/mcp is a server endpoint: check in url mode')
      ..skip('AR-ACT-10', 'MCP/CLI interface: check in url mode');
  }
  final types = catalogValues(await _json(context, catalog), 'type');
  report.verdict('AR-ACT-04', [
    if (!types.contains('application/mcp-server-card+json'))
      'AI Catalog lists no application/mcp-server-card+json entry',
  ], 'AI Catalog lists an MCP server card');
}

Future<void> _checkWebMcp(Context context) async {
  final site = context.site;
  final (answer, scan) = await context.page(home);
  final sources = [answer.text];
  for (final source in scan.scripts.take(10)) {
    if (site.toPath(source) case final path?) {
      sources.add((await site.get(path)).text);
    }
  }
  context.report.verdict('AR-ACT-07', [
    if (!sources.any((source) => source.contains('modelContext')))
      'no document.modelContext usage in homepage HTML/scripts',
  ], 'homepage registers WebMCP tools');
}

/// Every act check, or one SKIP when the stage is off.
Future<void> runAct(Context context) async {
  final report = context.report;
  if (!context.act) {
    report.skip(
      'AR-ACT-10',
      'act stage off (pass --act for sites with user actions)',
    );
    return;
  }
  await report.guard('AR-ACT-01', () => _checkAuth(context));
  await report.guard('AR-ACT-02', () => _checkOpenApi(context));
  await report.guard('AR-ACT-03', () => checkMcp(context));
  await report.guard('AR-ACT-07', () => _checkWebMcp(context));
  report
    ..skip('AR-ACT-05', 'MCP Apps ui:// view: manual review')
    ..skip('AR-ACT-06', 'SDKs on npm/PyPI and a CLI: manual review')
    ..skip('AR-ACT-08', 'agent payments: n/a unless the product charges')
    ..skip('AR-ACT-09', 'NLWeb /ask endpoint: manual review');
}
