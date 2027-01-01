/// Every Arabic text of the app is ready for English: it goes through `tr` /
/// `tx` and `lib/l10n/en.dart` has its line, with the same values in it.
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/l10n/en.dart';

final _arabic = RegExp('[\u0600-\u06FF]');

/// Left Arabic on purpose: sample data, the developer's own panel, and the
/// files the shop hands out (invoices, reports, backups).
const _out = ['lib/data/fake/', 'lib/data/chat/detect_language.dart', 'lib/features/admin/', 'lib/features/export/', 'lib/shops/', 'lib/l10n/', 'lib/features/storage/backup_data.dart'];
const _in = ['lib/features/admin/license_gate.dart', 'lib/features/export/home_export_slot.dart', 'packages/gold_core/lib/src/payments.dart', 'packages/gold_core/lib/src/format.dart'];

/// Arabic that is data or a log line, never shown as a text of the app.
const _data = {'مزامنة متوقفة', 'عملية مرفوضة', 'إيجار', 'كهرباء', 'رواتب', 'أخرى', 'ريال', 'دولار', 'يورو', 'العربية'};

/// Texts nobody sees: the old WhatsApp wording of a statement and an invoice.
const _unused = {'statementText', 'invoiceText'};

/// Stands for a `$value` inside a text.
const _value = '\u0000';

class _Texts extends RecursiveAstVisitor<void> {
  _Texts(this.path, this.unit);
  final String path;
  final CompilationUnit unit;
  final keys = <String>{}, bare = <String>[];

  static List<StringLiteral> _parts(StringLiteral s) => s is AdjacentStrings ? [for (final x in s.strings) ..._parts(x)] : [s];
  static String _text(StringLiteral s) => [
    for (final p in _parts(s))
      if (p is SimpleStringLiteral) p.value else for (final e in (p as StringInterpolation).elements) e is InterpolationString ? e.value : _value,
  ].join();

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) => _check(node);
  @override
  void visitAdjacentStrings(AdjacentStrings node) => _check(node);
  @override
  void visitStringInterpolation(StringInterpolation node) {
    if (!_check(node)) super.visitStringInterpolation(node);
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    if (!_unused.contains(node.name.lexeme)) super.visitFunctionDeclaration(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final args = node.argumentList.arguments;
    // `gx` (diamond_page.dart) is `tr` with the Syrian market's gram words.
    if (node.target == null && const {'tr', 'gx'}.contains(node.methodName.name)) {
      final a = args.first;
      if (a is StringLiteral) _key(a);
      if (args.length > 1 || a is! StringLiteral) (args.last as AstNode).accept(this);
      return;
    }
    if (node.target == null && node.methodName.name == 'tx') {
      final saudi = args[1];
      saudi is StringLiteral && !_text(saudi).contains(_value) ? _key(saudi) : (saudi as AstNode).accept(this);
      return;
    }
    super.visitMethodInvocation(node);
  }

  void _key(StringLiteral s) {
    if (_arabic.hasMatch(_text(s))) keys.add(_text(s));
  }

  bool _check(StringLiteral s) {
    if (!_arabic.hasMatch(_text(s))) return false;
    final up = s.parent, call = up is ArgumentList ? up.parent : null;
    final name = switch (call) { MethodInvocation(:final methodName) => methodName.name, InstanceCreationExpression(:final constructorName) => constructorName.type.name.lexeme, _ => '' };
    // Shown through `messageAr`, which looks the text up.
    if (name == 'DataException') {
      _key(s);
      return true;
    }
    if (const {'RegExp', 'contains', 'startsWith', 'replaceAll', 'replaceFirst', 'ValueKey', 'debugPrint'}.contains(name)) return true;
    if (up is BinaryExpression && const {'==', '!='}.contains(up.operator.lexeme)) return true;
    for (AstNode? p = up; p != null; p = p.parent) {
      if (p is EnumConstantDeclaration) {
        _key(s); // shown through a getter with `tr`
        return true;
      }
      if (p is FormalParameterDefaultClause || (p is VariableDeclarationList && p.keyword?.lexeme == 'const') || (p is FieldDeclaration && p.isStatic && p.fields.keyword?.lexeme == 'const')) return true;
      if (p is FunctionBody) break;
    }
    if (!_data.contains(_text(s))) bare.add('$path:${unit.lineInfo.getLocation(s.offset).lineNumber} ${_text(s)}');
    return true;
  }
}

void main() {
  final keys = <String>{}, bare = <String>[];
  setUpAll(() {
    final files = Directory('lib').listSync(recursive: true).map((f) => f.path.replaceAll(r'\', '/')).where((p) => p.endsWith('.dart') && !_out.any(p.startsWith)).followedBy(_in);
    for (final path in files) {
      final source = File(path).readAsStringSync();
      if (!_arabic.hasMatch(source)) continue;
      final unit = parseString(content: source, featureSet: FeatureSet.latestLanguageVersion(), throwIfDiagnostics: false).unit;
      final texts = _Texts(path, unit);
      unit.accept(texts);
      keys.addAll(texts.keys);
      bare.addAll(texts.bare);
    }
  });

  test('every Arabic text goes through tr / tx', () => expect(bare, isEmpty));

  test('every text has its English', () {
    expect(keys.length, greaterThan(1000));
    expect(keys.where((k) => !english.containsKey(k)).toList(), isEmpty);
  });

  test('the English keeps the values and has no Arabic left', () {
    Set<String> slots(String s) => RegExp(r'\{(\d+)').allMatches(s).map((m) => m[1]!).toSet();
    expect([for (final MapEntry(:key, :value) in english.entries) if (!slots(value).containsAll(slots(key)) || !slots(key).containsAll(slots(value))) key], isEmpty);
    expect([for (final MapEntry(:key, :value) in english.entries) if (key != 'العربية' && _arabic.hasMatch(value)) key], isEmpty);
  });
}
