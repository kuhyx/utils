import 'package:repo_contract/src/python/expressions.dart';
import 'package:repo_contract/src/python/node.dart';
import 'package:repo_contract/src/python/tokens.dart';

/// Reads what stands after `case`.
class PyPatterns extends PyExpressions {
  /// Starts at the first of [tokens].
  PyPatterns(super.tokens);

  /// `case a, *rest`: a pattern, or a row of them without brackets.
  PyNode patterns() {
    final start = line;
    final first = _starOrPattern();
    if (!sees(',')) {
      return first.kind == 'MatchStar' ? fail('a star needs a list') : first;
    }
    final all = [first];
    while (takes(',') && !sees(':') && !sees('if')) {
      all.add(_starOrPattern());
    }
    return PyNode('MatchSequence', start, all);
  }

  PyNode _starOrPattern() {
    final start = line;
    if (!takes('*')) return pattern();
    name();
    return PyNode('MatchStar', start, const []);
  }

  /// One pattern, perhaps with a name: `A | B as c`.
  PyNode pattern() {
    final start = line;
    final first = _closed();
    final parts = [first];
    while (takes('|')) {
      parts.add(_closed());
    }
    final all = parts.length == 1 ? first : PyNode('MatchOr', start, parts);
    if (!takes('as')) return all;
    if (name() == '_' || sees('.')) fail('cannot use this as a target');
    return PyNode('MatchAs', start, [all]);
  }

  PyNode _closed() {
    final start = line;
    if (seesName()) return _named();
    if (takes('[')) {
      return PyNode('MatchSequence', start, _row(']'));
    }
    if (takes('(')) return _round(start);
    if (takes('{')) return _mapping(start);
    if (sees('None') || sees('True') || sees('False')) {
      at++;
      return PyNode('MatchSingleton', start, const []);
    }
    return PyNode('MatchValue', start, [_literal()]);
  }

  /// A string or a number, perhaps `-1 + 2j`.
  PyNode _literal() {
    if (token.kind == PyKind.string || token.kind == PyKind.begin) {
      return strings();
    }
    final start = line;
    final left = _signed();
    if (!sees('+') && !sees('-')) return left;
    final sign = next().text;
    if (!token.text.toLowerCase().endsWith('j')) {
      fail('imaginary number needed');
    }
    return PyNode('BinOp', start, [left, _number()], name: sign);
  }

  PyNode _signed() {
    final start = line;
    if (!takes('-')) return _number();
    return PyNode('UnaryOp', start, [_number()]);
  }

  PyNode _number() => token.kind == PyKind.number
      ? PyNode('Constant', line, const [], name: next().type)
      : fail();

  PyNode _dotted() {
    final start = line;
    var node = PyNode('Name', start, const [], name: name());
    while (takes('.')) {
      node = PyNode('Attribute', start, [node], name: name());
    }
    return node;
  }

  PyNode _named() {
    final start = line;
    final node = _dotted();
    if (takes('(')) return _class(start, node);
    return node.kind == 'Name'
        ? PyNode('MatchAs', start, const [])
        : PyNode('MatchValue', start, [node]);
  }

  PyNode _class(int start, PyNode type) {
    final (plain, named) = (<PyNode>[], <PyNode>[]);
    while (!sees(')')) {
      if (seesName() && seesNext('=')) {
        at += 2;
        named.add(pattern());
      } else {
        if (named.isNotEmpty) fail('positional patterns follow keyword ones');
        plain.add(pattern());
      }
      if (!sees(')')) need(',');
    }
    need(')');
    return PyNode('MatchClass', start, [type, ...plain, ...named]);
  }

  /// Patterns up to and with the sign [end].
  List<PyNode> _row(String end) {
    final all = <PyNode>[];
    while (!sees(end)) {
      all.add(_starOrPattern());
      if (!sees(end)) need(',');
    }
    need(end);
    return all;
  }

  PyNode _round(int start) {
    if (takes(')')) return PyNode('MatchSequence', start, const []);
    final first = _starOrPattern();
    if (takes(',')) {
      return PyNode('MatchSequence', start, [first, ..._row(')')]);
    }
    need(')');
    return first.kind == 'MatchStar' ? fail('a star needs a list') : first;
  }

  PyNode _mapping(int start) {
    final (keys, values) = (<PyNode>[], <PyNode>[]);
    while (!sees('}')) {
      if (takes('**')) {
        if (name() == '_') fail();
        takes(',');
        break;
      }
      keys.add(_key());
      need(':');
      values.add(pattern());
      if (!sees('}')) need(',');
    }
    need('}');
    return PyNode('MatchMapping', start, [...keys, ...values]);
  }

  PyNode _key() {
    if (sees('None') || sees('True') || sees('False')) return primary();
    if (!seesName()) return _literal();
    final node = _dotted();
    return node.kind == 'Attribute' ? node : fail();
  }
}
