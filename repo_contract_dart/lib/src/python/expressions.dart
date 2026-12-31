import 'package:repo_contract/src/python/node.dart';
import 'package:repo_contract/src/python/reader.dart';
import 'package:repo_contract/src/python/tokens.dart';

const Map<String, int> _strength = {
  '|': 1, '^': 2, '&': 3, '<<': 4, '>>': 4, '+': 5, '-': 5, //
  '*': 6, '/': 6, '//': 6, '%': 6, '@': 6,
};
const Set<String> _compares = {
  '==', '!=', '<', '>', '<=', '>=', 'in', 'not', 'is', //
};

/// What may stand before `=`, after `for` or after `del`.
enum PyGoal {
  /// Any goal: a name, a part of a thing, or a row of them.
  assign,

  /// One name or part, as before `+=` and `:`.
  single,

  /// What `del` takes.
  delete,
}

/// Reads expressions; each method is named after its rule in Python's grammar.
class PyExpressions extends PyReader {
  /// Starts at the first of [tokens].
  PyExpressions(super.tokens);

  PyNode _node(String kind, int line, List<PyNode> children) =>
      PyNode(kind, line, children);

  /// [node], if it can take a value.
  PyNode goal(PyNode node, PyGoal use) =>
      _fits(node, use) ? node : fail('cannot assign to ${node.kind}');

  static bool _fits(PyNode node, PyGoal use) => switch (node.kind) {
    'Name' || 'Attribute' || 'Subscript' => true,
    'Tuple' ||
    'List' => use != PyGoal.single && node.children.every((n) => _fits(n, use)),
    'Starred' =>
      use == PyGoal.assign &&
          node.children.single.kind != 'Starred' &&
          _fits(node.children.single, use),
    _ => false,
  };

  /// The last tuple read that has no brackets.
  PyNode? bare;

  /// Items with commas between them: one item, or a `Tuple` of them.
  PyNode _several(PyNode Function() item, bool Function() ends) {
    final start = line;
    final first = item();
    if (!sees(',')) return first;
    final items = [first];
    while (takes(',') && !ends()) {
      items.add(item());
    }
    return bare = _node('Tuple', start, items);
  }

  bool _noExpression() => switch (token.kind) {
    PyKind.op => !const {
      '(',
      '[',
      '{',
      '-',
      '+',
      '~',
      '...',
      '*',
    }.contains(token.text),
    PyKind.keyword => !const {
      'None', 'True', 'False', 'not', 'lambda', 'await', //
    }.contains(token.text),
    PyKind.name || PyKind.number || PyKind.string || PyKind.begin => false,
    _ => true,
  };

  /// `a, *b`.
  PyNode starExpressions() => _several(starExpression, _noExpression);

  /// `a, b` with no stars.
  PyNode expressions() =>
      _several(expression, () => _noExpression() || sees('*'));

  /// What stands after `for`.
  PyNode starTargets() => goal(
    _several(() => sees('*') ? _starred(binary) : binary(), _noExpression),
    PyGoal.assign,
  );

  /// What stands after `as` in a `with`.
  PyNode starTarget() =>
      goal(sees('*') ? _starred(binary) : binary(), PyGoal.assign);

  PyNode _starred(PyNode Function() inner) {
    final start = line;
    need('*');
    return _node('Starred', start, [inner()]);
  }

  /// `*a` or an expression.
  PyNode starExpression() => sees('*') ? _starred(binary) : expression();

  /// `*a` or `a := b`.
  PyNode starNamed() => sees('*') ? _starred(binary) : named();

  /// What stands after `=`.
  PyNode annotated() => sees('yield') ? _yield() : starExpressions();

  /// `a := b` or an expression.
  PyNode named() {
    if (!seesName() || !seesNext(':=')) return expression();
    final target = _atom();
    need(':=');
    return _node('NamedExpr', target.line, [target, expression()]);
  }

  PyNode _yield() {
    final start = line;
    need('yield');
    if (takes('from')) return _node('YieldFrom', start, [expression()]);
    return _node('Yield', start, [if (!_noExpression()) starExpressions()]);
  }

  /// One expression with no star.
  PyNode expression() {
    if (sees('lambda')) return _lambda();
    final start = line;
    final body = _or();
    if (!takes('if')) return body;
    final test = _or();
    need('else');
    return _node('IfExp', start, [test, body, expression()]);
  }

  PyNode _lambda() {
    final start = line;
    need('lambda');
    final args = parameters(':', annotations: false);
    need(':');
    return _node('Lambda', start, [args, expression()]);
  }

  /// The names a function takes, up to the sign [end].
  PyNode parameters(String end, {required bool annotations}) {
    final start = line;
    final (before, plain, defaults) = (<PyNode>[], <PyNode>[], <PyNode>[]);
    final (only, onlyDefaults) = (<PyNode>[], <PyNode>[]);
    final (rest, more) = (<PyNode>[], <PyNode>[]);
    var (slash, star) = (false, false);
    PyNode arg({bool starred = false}) {
      final at = line;
      name();
      return _node('arg', at, [
        if (annotations && takes(':'))
          starred && sees('*') ? _starred(binary) : expression(),
      ]);
    }

    while (!sees(end)) {
      if (more.isNotEmpty) fail('arguments cannot follow **');
      if (takes('**')) {
        more.add(arg());
      } else if (takes('*')) {
        if (star) fail('* argument may appear only once');
        star = true;
        if (!sees(',')) {
          rest.add(arg(starred: true));
        } else if (following.kind != PyKind.name) {
          fail('named parameters must follow bare *');
        }
      } else if (takes('/')) {
        if (slash || star || plain.isEmpty) fail('misplaced /');
        slash = true;
        before.addAll(plain);
        plain.clear();
      } else {
        (star ? only : plain).add(arg());
        if (takes('=')) {
          (star ? onlyDefaults : defaults).add(expression());
        } else if (!star && defaults.isNotEmpty) {
          fail('parameter without a default follows one with a default');
        }
      }
      if (!sees(end)) need(',');
    }
    return _node('arguments', start, [
      ...before, ...plain, ...rest, ...only, ...onlyDefaults, ...more, //
      ...defaults,
    ]);
  }

  PyNode _or() => _chain('or', () => _chain('and', _not));

  PyNode _chain(String word, PyNode Function() part) {
    final start = line;
    final first = part();
    if (!sees(word)) return first;
    final parts = [first];
    while (takes(word)) {
      parts.add(part());
    }
    return _node('BoolOp', start, parts);
  }

  PyNode _not() {
    final start = line;
    return takes('not') ? _node('UnaryOp', start, [_not()]) : _comparison();
  }

  PyNode _comparison() {
    final start = line;
    final parts = [binary()];
    while (seesAny(_compares)) {
      final word = next().text;
      if (word == 'not') need('in');
      if (word == 'is') takes('not');
      parts.add(binary());
    }
    return parts.length == 1 ? parts.single : _node('Compare', start, parts);
  }

  /// `a | b + c`: Python's `bitwise_or`.
  PyNode binary([int least = 1]) {
    final start = line;
    var left = _factor();
    while (token.kind == PyKind.op) {
      final sign = token.text;
      final strength = _strength[sign] ?? 0;
      if (strength < least) break;
      at++;
      left = PyNode('BinOp', start, [left, binary(strength + 1)], name: sign);
    }
    return left;
  }

  PyNode _factor() {
    final start = line;
    if (takes('-') || takes('+') || takes('~')) {
      return _node('UnaryOp', start, [_factor()]);
    }
    final base = takes('await')
        ? _node('Await', start, [primary()])
        : primary();
    if (!takes('**')) return base;
    return PyNode('BinOp', start, [base, _factor()], name: '**');
  }

  /// An atom with its calls, attributes and subscripts.
  PyNode primary() {
    final start = line;
    var node = _atom();
    while (true) {
      if (takes('.')) {
        node = PyNode('Attribute', start, [node], name: name());
      } else if (sees('(')) {
        node = _node('Call', start, [node, ...arguments()]);
      } else if (takes('[')) {
        node = _node('Subscript', start, [node, _slices()]);
        need(']');
      } else {
        return node;
      }
    }
  }

  PyNode _slices() {
    final start = line;
    final starred = sees('*');
    final slices = _several(
      () => sees('*') ? _starred(expression) : _slice(),
      () => sees(']'),
    );
    return starred && slices.kind == 'Starred'
        ? _node('Tuple', start, [slices])
        : slices;
  }

  PyNode _slice() {
    final start = line;
    bool ends() => sees(':') || sees(',') || sees(']');
    if (!sees(':')) {
      final first = named();
      if (first.kind == 'NamedExpr' || !sees(':')) return first;
      need(':');
      return _node('Slice', start, [first, ..._sliceRest(ends)]);
    }
    need(':');
    return _node('Slice', start, _sliceRest(ends));
  }

  List<PyNode> _sliceRest(bool Function() ends) => [
    if (!ends()) expression(),
    if (takes(':') && !ends()) expression(),
  ];

  /// What a call or a class gets, brackets included: values, then `keyword`s.
  List<PyNode> arguments({bool ofClass = false}) {
    final open = line;
    need('(');
    final (values, keywords) = (<PyNode>[], <PyNode>[]);
    var (named, doubled) = (false, false);
    while (!sees(')')) {
      final start = line;
      if (takes('**')) {
        doubled = true;
        keywords.add(_node('keyword', start, [expression()]));
      } else if (seesName() && seesNext('=')) {
        named = true;
        final word = name();
        need('=');
        keywords.add(PyNode('keyword', start, [expression()], name: word));
      } else {
        final starred = sees('*');
        if (doubled || (named && !starred)) {
          fail('positional argument follows keyword argument');
        }
        final value = starred ? _starred(expression) : this.named();
        if (_seesFor()) {
          if (ofClass || values.isNotEmpty || named) {
            fail('Generator expression must be parenthesized');
          }
          final all = _node('GeneratorExp', open, [value, ..._generators()]);
          need(')');
          return [all];
        }
        values.add(value);
      }
      if (!sees(')')) need(',');
    }
    need(')');
    return [...values, ...keywords];
  }

  bool _seesFor() => sees('for') || (sees('async') && seesNext('for'));

  List<PyNode> _generators() {
    final all = <PyNode>[];
    while (_seesFor()) {
      final start = line;
      takes('async');
      need('for');
      final target = starTargets();
      need('in');
      final source = _or();
      all.add(
        _node('comprehension', start, [
          target,
          source,
          for (; takes('if');) _or(),
        ]),
      );
    }
    return all;
  }

  PyNode _atom() {
    final start = line;
    switch (token.kind) {
      case PyKind.name:
        return PyNode('Name', start, const [], name: next().text);
      case PyKind.number:
        return PyNode('Constant', start, const [], name: next().type);
      case PyKind.string || PyKind.begin:
        return strings();
      case PyKind.keyword || PyKind.op:
        switch (next().text) {
          case 'True' || 'False':
            return PyNode('Constant', start, const [], name: 'int');
          case 'None' || '...':
            return PyNode('Constant', start, const [], name: 'other');
          case '(':
            return _round(start);
          case '[':
            return _square(start);
          case '{':
            return _curly(start);
        }
        at--;
        fail();
      case _:
        fail();
    }
  }

  PyNode _round(int start) {
    if (takes(')')) return _node('Tuple', start, []);
    if (sees('yield')) {
      final inner = _yield();
      need(')');
      return inner;
    }
    final first = starNamed();
    if (_seesFor()) {
      final all = _node('GeneratorExp', start, [first, ..._generators()]);
      need(')');
      return all;
    }
    if (sees(',')) return _node('Tuple', start, _items(first, ')'));
    if (first.kind == 'Starred') fail('cannot use starred expression here');
    need(')');
    return first;
  }

  /// [first] and the items after it, up to and with the sign [end].
  List<PyNode> _items(PyNode first, String end) {
    final items = [first];
    while (!sees(end)) {
      need(',');
      if (!sees(end)) items.add(starNamed());
    }
    need(end);
    return items;
  }

  PyNode _square(int start) {
    if (takes(']')) return _node('List', start, []);
    final first = starNamed();
    if (!_seesFor()) return _node('List', start, _items(first, ']'));
    final all = _node('ListComp', start, [first, ..._generators()]);
    need(']');
    return all;
  }

  PyNode _curly(int start) {
    if (takes('}')) return _node('Dict', start, []);
    if (!sees('**')) {
      final first = starNamed();
      if (first.kind == 'Starred' || first.kind == 'NamedExpr' || !sees(':')) {
        if (!_seesFor()) return _node('Set', start, _items(first, '}'));
        final all = _node('SetComp', start, [first, ..._generators()]);
        need('}');
        return all;
      }
      need(':');
      return _dict(start, first, expression());
    }
    need('**');
    return _dict(start, null, binary());
  }

  PyNode _dict(int start, PyNode? firstKey, PyNode firstValue) {
    if (_seesFor()) {
      final all = _node('DictComp', start, [
        ?firstKey,
        firstValue,
        ..._generators(),
      ]);
      need('}');
      return all;
    }
    final keys = [firstKey];
    final values = [firstValue];
    while (!sees('}')) {
      need(',');
      if (sees('}')) break;
      if (takes('**')) {
        keys.add(null);
        values.add(binary());
      } else {
        keys.add(expression());
        need(':');
        values.add(expression());
      }
    }
    need('}');
    return PyNode('Dict', start, [...keys.nonNulls, ...values], keys: keys);
  }

  /// One or more literals side by side.
  PyNode strings() {
    final start = line;
    final kinds = <String>{};
    final parts = <PyNode>[];
    final text = StringBuffer();
    void flush() {
      if (text.isEmpty) return;
      parts.add(_text(start, '$text'));
      text.clear();
    }

    while (token.kind == PyKind.string || token.kind == PyKind.begin) {
      final literal = next();
      if (literal.kind == PyKind.string) {
        kinds.add(literal.type);
        text.write(literal.text);
        continue;
      }
      final template = literal.type.contains('t');
      kinds.add(template ? 'template' : 'format');
      _pieces(PyKind.finish, text, flush, parts, template: template);
      needKind(PyKind.finish);
    }
    if (kinds.length > 1 &&
        (kinds.contains('bytes') || kinds.contains('template'))) {
      fail('cannot mix these literals');
    }
    if (kinds.contains('bytes')) {
      return PyNode('Constant', start, const [], name: 'bytes');
    }
    if (kinds.length == 1 && kinds.single == 'str') {
      return _text(start, '$text');
    }
    flush();
    return _node(
      kinds.contains('template') ? 'TemplateStr' : 'JoinedStr',
      start,
      parts,
    );
  }

  PyNode _text(int line, String text) =>
      PyNode('Constant', line, const [], name: 'str', text: text);

  void _pieces(
    PyKind? end,
    StringBuffer text,
    void Function() flush,
    List<PyNode> parts, {
    required bool template,
  }) {
    while (end == null ? !sees('}') : token.kind != end) {
      if (token.kind == PyKind.middle) {
        text.write(next().text);
        continue;
      }
      final start = line;
      need('{');
      final value = annotated();
      if (takes('=')) {
        if (token.kind != PyKind.source) fail();
        text.write(next().text);
      }
      if (takes('!')) name();
      final colon = line;
      final spec = takes(':') ? _spec(colon, template: template) : null;
      need('}');
      flush();
      parts.add(
        _node(template ? 'Interpolation' : 'FormattedValue', start, [
          value,
          ?spec,
        ]),
      );
    }
  }

  PyNode _spec(int start, {required bool template}) {
    final parts = <PyNode>[];
    final text = StringBuffer();
    void flush() {
      if (text.isEmpty) return;
      parts.add(_text(start, '$text'));
      text.clear();
    }

    _pieces(null, text, flush, parts, template: template);
    flush();
    return _node('JoinedStr', start, parts);
  }
}
