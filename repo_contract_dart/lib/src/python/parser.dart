import 'package:repo_contract/src/python/expressions.dart';
import 'package:repo_contract/src/python/node.dart';
import 'package:repo_contract/src/python/patterns.dart';
import 'package:repo_contract/src/python/tokens.dart';

const Set<String> _changes = {
  '+=', '-=', '*=', '/=', '//=', '%=', '@=', //
  '&=', '|=', '^=', '>>=', '<<=', '**=',
};

/// The tree of a Python file, as `ast.parse` gives it. Throws a
/// [PySyntaxError] for a file that Python does not read.
PyNode parsePython(String source) => _Statements(PyTokens(source).read()).all();

class _Statements extends PyPatterns {
  _Statements(super.tokens);

  PyNode _node(String kind, int line, List<PyNode> children) =>
      PyNode(kind, line, children);

  PyNode all() {
    final body = <PyNode>[];
    while (!takesKind(PyKind.end)) {
      body.addAll(_statement());
    }
    return _node('Module', 1, body);
  }

  List<PyNode> _statement() {
    if (sees('@')) return [_decorated()];
    if (seesName('match')) {
      final start = line;
      final subject = attempt(_subject);
      if (subject != null) return [_match(start, subject)];
    }
    final compound = switch (token.kind == PyKind.keyword ? token.text : '') {
      'def' || 'class' => _definition(const []),
      'async' => _async(const []),
      'if' => _if(),
      'for' => _for('For'),
      'while' => _while(),
      'with' => _with('With'),
      'try' => _try(),
      _ => null,
    };
    return compound == null ? _line() : [compound];
  }

  /// Statements up to the end of the line.
  List<PyNode> _line() {
    final all = [_simple()];
    while (takes(';') && token.kind != PyKind.newline) {
      all.add(_simple());
    }
    needKind(PyKind.newline);
    return all;
  }

  /// What stands after a `:`.
  List<PyNode> _block() {
    need(':');
    if (!takesKind(PyKind.newline)) return _line();
    needKind(PyKind.indent);
    final body = <PyNode>[];
    while (!takesKind(PyKind.dedent)) {
      body.addAll(_statement());
    }
    return body;
  }

  bool _ends() => token.kind == PyKind.newline || sees(';');

  PyNode _simple() {
    final start = line;
    if (seesName('type') && following.kind == PyKind.name) return _alias();
    if (seesName('lazy') && (seesNext('import') || seesNext('from'))) at++;
    final word = token.kind == PyKind.keyword ? token.text : '';
    switch (word) {
      case 'pass' || 'break' || 'continue':
        at++;
        return _node('${word[0].toUpperCase()}${word.substring(1)}', start, []);
      case 'return':
        at++;
        return _node('Return', start, [if (!_ends()) starExpressions()]);
      case 'raise':
        at++;
        return _node('Raise', start, [
          if (!_ends()) expression(),
          if (!_ends() && takes('from')) expression(),
        ]);
      case 'assert':
        at++;
        return _node('Assert', start, [
          expression(),
          if (takes(',')) expression(),
        ]);
      case 'global' || 'nonlocal':
        at++;
        do {
          name();
        } while (takes(','));
        return _node(word == 'global' ? 'Global' : 'Nonlocal', start, []);
      case 'del':
        at++;
        final goals = goal(starExpressions(), PyGoal.delete);
        // `del (a, b)` has one goal, `del a, b` has two.
        final several = identical(goals, bare);
        return _node('Delete', start, several ? goals.children : [goals]);
      case 'import':
        return _import();
      case 'from':
        return _from();
    }
    return _assignment();
  }

  PyNode _assignment() {
    final start = line;
    final first = annotated();
    if (takes(':')) {
      goal(first, PyGoal.single);
      final type = expression();
      return _node('AnnAssign', start, [
        first,
        type,
        if (takes('=')) annotated(),
      ]);
    }
    if (seesAny(_changes)) {
      goal(first, PyGoal.single);
      at++;
      return _node('AugAssign', start, [first, annotated()]);
    }
    if (!sees('=')) return _node('Expr', start, [first]);
    final parts = [first];
    while (takes('=')) {
      goal(parts.last, PyGoal.assign);
      parts.add(annotated());
    }
    return _node('Assign', start, parts);
  }

  PyNode _alias() {
    final start = line;
    at++;
    final target = PyNode('Name', line, const [], name: name());
    final types = _types();
    need('=');
    return _node('TypeAlias', start, [target, ...types, expression()]);
  }

  /// `[T: int = str, *A, **C]`.
  List<PyNode> _types() {
    final all = <PyNode>[];
    if (!takes('[')) return all;
    do {
      final start = line;
      if (takes('**')) {
        name();
        all.add(_node('ParamSpec', start, [if (takes('=')) expression()]));
      } else if (takes('*')) {
        name();
        final usual = [if (takes('=')) starExpression()];
        all.add(_node('TypeVarTuple', start, usual));
      } else {
        name();
        all.add(
          _node('TypeVar', start, [
            if (takes(':')) expression(),
            if (takes('=')) expression(),
          ]),
        );
      }
      if (!sees(']')) need(',');
    } while (!sees(']'));
    need(']');
    return all;
  }

  void _module() {
    do {
      name();
    } while (takes('.'));
  }

  PyNode _import() {
    final start = line;
    need('import');
    do {
      _module();
      if (takes('as')) name();
    } while (takes(','));
    return _node('Import', start, []);
  }

  PyNode _from() {
    final start = line;
    need('from');
    var up = false;
    while (takes('.') || takes('...')) {
      up = true;
    }
    if (!up || !sees('import')) _module();
    need('import');
    if (!takes('*')) {
      final round = takes('(');
      do {
        name();
        if (takes('as')) name();
      } while (takes(',') && !(round && sees(')')));
      if (round) need(')');
    }
    return _node('ImportFrom', start, []);
  }

  PyNode _decorated() {
    final decorators = <PyNode>[];
    while (takes('@')) {
      decorators.add(named());
      needKind(PyKind.newline);
    }
    return sees('async') ? _async(decorators) : _definition(decorators);
  }

  PyNode _async(List<PyNode> decorators) {
    final start = line;
    need('async');
    if (sees('def')) return _definition(decorators, asyncFrom: start);
    if (decorators.isNotEmpty) fail();
    if (sees('for')) return _for('AsyncFor', start);
    if (sees('with')) return _with('AsyncWith', start);
    fail();
  }

  PyNode _definition(List<PyNode> decorators, {int? asyncFrom}) {
    final start = asyncFrom ?? line;
    if (asyncFrom == null && takes('class')) {
      name();
      final types = _types();
      final bases = sees('(') ? arguments(ofClass: true) : const <PyNode>[];
      return _node('ClassDef', start, [
        ...bases, ..._block(), ...decorators, ...types, //
      ]);
    }
    need('def');
    name();
    final types = _types();
    need('(');
    final args = parameters(')', annotations: true);
    need(')');
    final returns = [if (takes('->')) expression()];
    return _node(
      asyncFrom == null ? 'FunctionDef' : 'AsyncFunctionDef',
      start,
      [args, ..._block(), ...decorators, ...returns, ...types],
    );
  }

  PyNode _if() {
    final start = line;
    at++;
    final test = named();
    final body = _block();
    return _node('If', start, [
      test,
      ...body,
      if (sees('elif')) _if() else ..._else(),
    ]);
  }

  List<PyNode> _else() => takes('else') ? _block() : const [];

  PyNode _while() {
    final start = line;
    at++;
    return _node('While', start, [named(), ..._block(), ..._else()]);
  }

  PyNode _for(String kind, [int? from]) {
    final start = from ?? line;
    need('for');
    final target = starTargets();
    need('in');
    final source = starExpressions();
    return _node(kind, start, [target, source, ..._block(), ..._else()]);
  }

  PyNode _with(String kind, [int? from]) {
    final start = from ?? line;
    need('with');
    final items =
        attempt(() {
          need('(');
          final items = [_item()];
          while (takes(',') && !sees(')')) {
            items.add(_item());
          }
          need(')');
          return sees(':') ? items : fail();
        }) ??
        _items();
    return _node(kind, start, [...items, ..._block()]);
  }

  List<PyNode> _items() {
    final items = [_item()];
    while (takes(',')) {
      items.add(_item());
    }
    return items;
  }

  PyNode _item() {
    final start = line;
    return _node('withitem', start, [
      expression(),
      if (takes('as')) starTarget(),
    ]);
  }

  PyNode _try() {
    final start = line;
    at++;
    final body = _block();
    final handlers = <PyNode>[];
    bool? star;
    while (sees('except')) {
      final at = line;
      next();
      final starred = takes('*');
      if (starred != (star ?? starred)) fail('cannot mix except and except*');
      star = starred;
      final type = <PyNode>[];
      if (starred || !sees(':')) {
        type.add(expressions());
        if (takes('as')) {
          if (identical(type.single, bare)) fail('these types need brackets');
          name();
        }
      }
      handlers.add(_node('ExceptHandler', at, [...type, ..._block()]));
    }
    final otherwise = handlers.isEmpty ? const <PyNode>[] : _else();
    final last = takes('finally') ? _block() : const <PyNode>[];
    if (handlers.isEmpty && last.isEmpty) fail("expected 'except'");
    return _node(star ?? false ? 'TryStar' : 'Try', start, [
      ...body, ...handlers, ...otherwise, ...last, //
    ]);
  }

  PyNode _subject() {
    at++;
    final start = line;
    var subject = starNamed();
    if (sees(',')) {
      final parts = [subject];
      while (takes(',') && !sees(':')) {
        parts.add(starNamed());
      }
      subject = _node('Tuple', start, parts);
    } else if (subject.kind == 'Starred') {
      fail();
    }
    need(':');
    needKind(PyKind.newline);
    needKind(PyKind.indent);
    return seesName('case') ? subject : fail();
  }

  PyNode _match(int start, PyNode subject) {
    final cases = <PyNode>[];
    while (!takesKind(PyKind.dedent)) {
      final at = line;
      if (!seesName('case')) fail("expected 'case'");
      next();
      cases.add(
        _node('match_case', at, [
          patterns(),
          if (takes('if')) named(),
          ..._block(),
        ]),
      );
    }
    return _node('Match', start, [subject, ...cases]);
  }
}
