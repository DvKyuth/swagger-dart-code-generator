import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/source/line_info.dart';
import 'package:path/path.dart' as p;
import 'package:swagger_dart_code_generator/src/code_generators/migration_model.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:universal_io/io.dart';
import 'package:yaml/yaml.dart';

/// AST-safe, import-confirmed migrator that updates existing Dart source files
/// when schemas, enums, or generic wrappers are deduplicated/collapsed.
class CodebaseMigrator {
  static const _generatedSuffixes = [
    '.swagger.dart',
    '.models.swagger.dart',
    '.enums.swagger.dart',
    '.g.dart',
    '.chopper.dart',
    '.freezed.dart',
  ];

  MigrationReport migrate({
    required String projectRoot,
    required MigrationSymbolMap symbolMap,
    required GeneratorOptions options,
  }) {
    if (symbolMap.isEmpty) {
      return MigrationReport.empty;
    }

    final packageName = _readPackageName(projectRoot);
    final excludeRegexes = options.autoMigrateExclude
        .where((e) => e.isNotEmpty)
        .map(RegExp.new)
        .toList();
    final outputPrefix = _normalizePosixDir(options.outputFolder);

    final discoveredFiles = _discoverDartFiles(
      projectRoot: projectRoot,
      searchPaths: options.autoMigratePaths,
      outputFolderPosix: outputPrefix,
      excludeRegexes: excludeRegexes,
    );

    if (discoveredFiles.isEmpty) {
      return MigrationReport(
        filesScanned: 0,
        filesModified: 0,
        dryRun: options.autoMigrateDryRun,
        changes: const [],
        warnings: const [],
        widenedNullableFields: symbolMap.widenedNullableFields,
      );
    }

    // Pass 1: Parse all discovered files once and build export graph.
    final parsedFiles = <String, _ParsedFile>{};
    final exportGraph = <String, List<_ExportEdge>>{};

    for (final relPosix in discoveredFiles) {
      final absPath = p.join(projectRoot, p.fromUri(relPosix));
      final content = File(absPath).readAsStringSync();
      final result = parseString(content: content, throwIfDiagnostics: false);
      final unit = result.unit;
      final edges = <_ExportEdge>[];

      for (final directive in unit.directives) {
        if (directive is ExportDirective) {
          final target = _resolveUri(
            directive.uri.stringValue,
            relPosix,
            packageName,
          );
          if (target != null) {
            final combinators = _extractCombinators(directive.combinators);
            edges.add(
              _ExportEdge(
                targetPath: target,
                shown: combinators.shown,
                hidden: combinators.hidden,
              ),
            );
          }
        }
      }

      parsedFiles[relPosix] = _ParsedFile(
        absPath: absPath,
        relPosix: relPosix,
        content: content,
        unit: unit,
        lineInfo: result.lineInfo,
      );
      if (edges.isNotEmpty) {
        exportGraph[relPosix] = edges;
      }
    }

    final allSwaggerTargets = <String>{
      ...symbolMap.targetGeneratedFilePaths,
      ...symbolMap.importUriReplacements.keys,
    };

    // Transitive barrel resolution cache: file -> list of effective combinators
    final barrelCache = <String, List<_CombinatorFilter>>{};

    List<_CombinatorFilter> resolveTargetFilters(
      String targetPath, [
      Set<String>? visiting,
    ]) {
      final cached = barrelCache[targetPath];
      if (cached != null) {
        return cached;
      }
      if (allSwaggerTargets.contains(targetPath)) {
        const direct = [_CombinatorFilter(shown: null, hidden: {})];
        barrelCache[targetPath] = direct;
        return direct;
      }
      final edges = exportGraph[targetPath];
      if (edges == null || edges.isEmpty) {
        barrelCache[targetPath] = const [];
        return const [];
      }
      final activeVisit = visiting ?? <String>{};
      if (!activeVisit.add(targetPath)) {
        return const [];
      }
      final combined = <_CombinatorFilter>[];
      for (final edge in edges) {
        final subFilters = resolveTargetFilters(edge.targetPath, activeVisit);
        for (final sub in subFilters) {
          combined.add(
            _CombinatorFilter(
              shown: _intersectShown(edge.shown, sub.shown),
              hidden: {...edge.hidden, ...sub.hidden},
            ),
          );
        }
      }
      activeVisit.remove(targetPath);
      barrelCache[targetPath] = combined;
      return combined;
    }

    // Pass 2: Per-file import confirmation & AST rewriting
    final changes = <MigrationFileChange>[];
    final warnings = <MigrationWarning>[];

    ({
      Map<String?, List<_CombinatorFilter>> confirmedPrefixes,
      Set<ImportDirective> confirmedImportNodes,
      Set<ExportDirective> confirmedExportNodes,
      Set<String> nonSwaggerShownNames,
    })
    collectDirectives(String relPosix, _ParsedFile parsed) {
      final confirmedPrefixes = <String?, List<_CombinatorFilter>>{};
      final confirmedImportNodes = <ImportDirective>{};
      final confirmedExportNodes = <ExportDirective>{};
      final nonSwaggerShownNames = <String>{};

      for (final directive in parsed.unit.directives) {
        if (directive is ImportDirective) {
          final target = _resolveUri(
            directive.uri.stringValue,
            relPosix,
            packageName,
          );
          final prefix = directive.prefix?.name;
          final importComb = _extractCombinators(directive.combinators);

          if (target != null) {
            final targetFilters = resolveTargetFilters(target);
            if (targetFilters.isNotEmpty) {
              confirmedImportNodes.add(directive);
              final list = confirmedPrefixes.putIfAbsent(prefix, () => []);
              for (final tf in targetFilters) {
                list.add(
                  _CombinatorFilter(
                    shown: _intersectShown(importComb.shown, tf.shown),
                    hidden: {...importComb.hidden, ...tf.hidden},
                  ),
                );
              }
              continue;
            }
          }

          if (prefix == null && importComb.shown != null) {
            nonSwaggerShownNames.addAll(importComb.shown!);
          }
        } else if (directive is ExportDirective) {
          final target = _resolveUri(
            directive.uri.stringValue,
            relPosix,
            packageName,
          );
          if (target != null && resolveTargetFilters(target).isNotEmpty) {
            confirmedExportNodes.add(directive);
          }
        } else if (directive is PartOfDirective && directive.uri != null) {
          final parentTarget = _resolveUri(
            directive.uri!.stringValue,
            relPosix,
            packageName,
          );
          final parentParsed = parentTarget != null
              ? parsedFiles[parentTarget]
              : null;
          if (parentParsed != null) {
            final parentCtx = collectDirectives(parentTarget!, parentParsed);
            for (final entry in parentCtx.confirmedPrefixes.entries) {
              confirmedPrefixes
                  .putIfAbsent(entry.key, () => [])
                  .addAll(entry.value);
            }
            nonSwaggerShownNames.addAll(parentCtx.nonSwaggerShownNames);
          }
        }
      }

      return (
        confirmedPrefixes: confirmedPrefixes,
        confirmedImportNodes: confirmedImportNodes,
        confirmedExportNodes: confirmedExportNodes,
        nonSwaggerShownNames: nonSwaggerShownNames,
      );
    }

    for (final relPosix in discoveredFiles) {
      final parsed = parsedFiles[relPosix]!;
      final ctx = collectDirectives(relPosix, parsed);
      final confirmedPrefixes = ctx.confirmedPrefixes;
      final confirmedImportNodes = ctx.confirmedImportNodes;
      final confirmedExportNodes = ctx.confirmedExportNodes;
      final nonSwaggerShownNames = ctx.nonSwaggerShownNames;

      if (confirmedPrefixes.isEmpty && confirmedExportNodes.isEmpty) {
        continue;
      }

      final localTopLevelNames = <String>{};
      for (final decl in parsed.unit.declarations) {
        if (decl is ClassDeclaration) {
          localTopLevelNames.add(decl.namePart.typeName.lexeme);
        } else if (decl is EnumDeclaration) {
          localTopLevelNames.add(decl.namePart.typeName.lexeme);
        } else if (decl is MixinDeclaration) {
          localTopLevelNames.add(decl.name.lexeme);
        } else if (decl is TypeAlias) {
          localTopLevelNames.add(decl.name.lexeme);
        }
      }

      final collector = _ReferenceCollector();
      parsed.unit.accept(collector);
      final usesUnprefixedError =
          collector.unprefixedErrorRefs &&
          !localTopLevelNames.contains('Error') &&
          !symbolMap.modelRenames.containsKey('Error');

      final visitor = _MigrationAstVisitor(
        fileRelPosix: relPosix,
        packageName: packageName,
        lineInfo: parsed.lineInfo,
        symbolMap: symbolMap,
        options: options,
        confirmedPrefixes: confirmedPrefixes,
        confirmedImportNodes: confirmedImportNodes,
        confirmedExportNodes: confirmedExportNodes,
        localTopLevelNames: localTopLevelNames,
        nonSwaggerShownNames: nonSwaggerShownNames,
        usesUnprefixedError: usesUnprefixedError,
      );
      parsed.unit.accept(visitor);

      warnings.addAll(visitor.warnings);
      if (visitor.edits.isEmpty) {
        continue;
      }

      final sortedEdits = [...visitor.edits]
        ..sort((a, b) => b.offset.compareTo(a.offset));

      var updated = parsed.content;
      var lastAppliedStart = updated.length + 1;
      final appliedEdits = <MigrationEdit>[];

      for (final edit in sortedEdits) {
        if (edit.offset + edit.length > lastAppliedStart) {
          continue;
        }
        updated = updated.replaceRange(
          edit.offset,
          edit.offset + edit.length,
          edit.replacement,
        );
        lastAppliedStart = edit.offset;
        appliedEdits.add(edit);
      }

      if (updated != parsed.content) {
        if (!options.autoMigrateDryRun) {
          File(parsed.absPath).writeAsStringSync(updated);
        }
        changes.add(
          MigrationFileChange(
            filePath: relPosix,
            edits: appliedEdits.reversed.toList(),
          ),
        );
      }
    }

    return MigrationReport(
      filesScanned: discoveredFiles.length,
      filesModified: changes.length,
      dryRun: options.autoMigrateDryRun,
      changes: changes,
      warnings: warnings,
      widenedNullableFields: symbolMap.widenedNullableFields,
    );
  }

  String? _readPackageName(String projectRoot) {
    final pubspecFile = File(p.join(projectRoot, 'pubspec.yaml'));
    if (!pubspecFile.existsSync()) {
      return null;
    }
    try {
      final doc = loadYaml(pubspecFile.readAsStringSync());
      if (doc is YamlMap) {
        final name = doc['name'];
        return name is String && name.isNotEmpty ? name : null;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  String _normalizePosixDir(String path) {
    final normalized = p.posix
        .normalize(path.replaceAll('\\', '/'))
        .replaceAll(RegExp(r'^\./'), '');
    return normalized == '.' ? '' : normalized;
  }

  List<String> _discoverDartFiles({
    required String projectRoot,
    required List<String> searchPaths,
    required String outputFolderPosix,
    required List<RegExp> excludeRegexes,
  }) {
    final found = <String>{};
    for (final rawDir in searchPaths) {
      final normDir = _normalizePosixDir(rawDir);
      final absDir = normDir.isEmpty
          ? Directory(projectRoot)
          : Directory(p.join(projectRoot, p.fromUri(normDir)));
      if (!absDir.existsSync()) {
        continue;
      }
      for (final entity in absDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) {
          continue;
        }
        final relPosix = p.posix.normalize(
          p.relative(entity.path, from: projectRoot).replaceAll('\\', '/'),
        );
        if (relPosix.startsWith('.dart_tool/') ||
            relPosix.contains('/.dart_tool/')) {
          continue;
        }
        if (outputFolderPosix.isNotEmpty &&
            (relPosix == outputFolderPosix ||
                relPosix.startsWith('$outputFolderPosix/'))) {
          continue;
        }
        if (_generatedSuffixes.any(relPosix.endsWith)) {
          continue;
        }
        if (excludeRegexes.any((r) => r.hasMatch(relPosix))) {
          continue;
        }
        found.add(relPosix);
      }
    }
    return found.toList()..sort();
  }

  String? _resolveUri(
    String? rawUri,
    String currentFileRelPosix,
    String? packageName,
  ) {
    if (rawUri == null || rawUri.isEmpty || rawUri.startsWith('dart:')) {
      return null;
    }
    if (rawUri.startsWith('package:')) {
      if (packageName != null && rawUri.startsWith('package:$packageName/')) {
        return p.posix.normalize(
          'lib/${rawUri.substring('package:$packageName/'.length)}',
        );
      }
      return null;
    }
    return p.posix.normalize(
      p.posix.join(p.posix.dirname(currentFileRelPosix), rawUri),
    );
  }

  _CombinatorFilter _extractCombinators(NodeList<Combinator> combinators) {
    Set<String>? shown;
    final hidden = <String>{};
    for (final c in combinators) {
      if (c is ShowCombinator) {
        final names = c.shownNames.map((n) => n.name).toSet();
        shown = shown == null ? names : shown.intersection(names);
      } else if (c is HideCombinator) {
        hidden.addAll(c.hiddenNames.map((n) => n.name));
      }
    }
    return _CombinatorFilter(shown: shown, hidden: hidden);
  }

  Set<String>? _intersectShown(Set<String>? a, Set<String>? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.intersection(b);
  }
}

class _ParsedFile {
  const _ParsedFile({
    required this.absPath,
    required this.relPosix,
    required this.content,
    required this.unit,
    required this.lineInfo,
  });

  final String absPath;
  final String relPosix;
  final String content;
  final CompilationUnit unit;
  final LineInfo lineInfo;
}

class _ExportEdge {
  const _ExportEdge({
    required this.targetPath,
    required this.shown,
    required this.hidden,
  });

  final String targetPath;
  final Set<String>? shown;
  final Set<String> hidden;
}

class _CombinatorFilter {
  const _CombinatorFilter({required this.shown, required this.hidden});

  final Set<String>? shown;
  final Set<String> hidden;

  bool allows(String symbol) {
    if (hidden.contains(symbol)) return false;
    if (shown != null && !shown!.contains(symbol)) return false;
    return true;
  }
}

class _ReferenceCollector extends RecursiveAstVisitor<void> {
  bool unprefixedErrorRefs = false;

  @override
  void visitNamedType(NamedType node) {
    if (node.importPrefix == null && node.name.lexeme == 'Error') {
      unprefixedErrorRefs = true;
    }
    super.visitNamedType(node);
  }
}

class _MigrationAstVisitor extends RecursiveAstVisitor<void> {
  _MigrationAstVisitor({
    required this.fileRelPosix,
    required this.packageName,
    required this.lineInfo,
    required this.symbolMap,
    required this.options,
    required this.confirmedPrefixes,
    required this.confirmedImportNodes,
    required this.confirmedExportNodes,
    required this.localTopLevelNames,
    required this.nonSwaggerShownNames,
    required this.usesUnprefixedError,
  });

  final String fileRelPosix;
  final String? packageName;
  final LineInfo lineInfo;
  final MigrationSymbolMap symbolMap;
  final GeneratorOptions options;
  final Map<String?, List<_CombinatorFilter>> confirmedPrefixes;
  final Set<ImportDirective> confirmedImportNodes;
  final Set<ExportDirective> confirmedExportNodes;
  final Set<String> localTopLevelNames;
  final Set<String> nonSwaggerShownNames;
  final bool usesUnprefixedError;

  final List<MigrationEdit> edits = [];
  final List<MigrationWarning> warnings = [];
  final Set<int> _editedOffsets = {};
  final List<Set<String>> _localScopes = [];

  bool _isLocalVariable(String name) {
    for (var i = _localScopes.length - 1; i >= 0; i--) {
      if (_localScopes[i].contains(name)) {
        return true;
      }
    }
    return false;
  }

  bool _isSymbolConfirmed(String oldName, String? prefix) {
    final filters = confirmedPrefixes[prefix];
    if (filters == null || filters.isEmpty) {
      return false;
    }
    return filters.any((f) => f.allows(oldName));
  }

  String _baseSymbolName(String symbol) {
    final idx = symbol.indexOf('<');
    return idx == -1 ? symbol : symbol.substring(0, idx);
  }

  String? _lookupReplacement(String oldName) {
    final modelTarget = symbolMap.modelRenames[oldName];
    if (modelTarget != null) {
      return modelTarget;
    }
    final enumTarget = symbolMap.enumRenames[oldName];
    if (enumTarget != null) {
      return enumTarget;
    }
    if (options.autoMigrateGenericWrappers) {
      final wrapperTarget = symbolMap.genericWrapperTypes[oldName];
      if (wrapperTarget != null) {
        return wrapperTarget;
      }
    }
    return null;
  }

  bool _hasUnprefixedConflict(
    String newName,
    String? prefix,
    int offset,
    String oldName,
  ) {
    if (prefix != null) {
      return false;
    }
    final baseNew = _baseSymbolName(newName);
    if (localTopLevelNames.contains(baseNew) ||
        nonSwaggerShownNames.contains(baseNew)) {
      _addWarning(
        offset,
        'Skipped renaming `$oldName` -> `$newName` because `$baseNew` '
        'conflicts with a local or non-swagger symbol in this file.',
      );
      return true;
    }
    if (baseNew == 'Error' && usesUnprefixedError) {
      _addWarning(
        offset,
        'Skipped renaming unprefixed `$oldName` -> `Error` because this file '
        'references `dart:core.Error`. Use a prefixed import (`as api`) to migrate.',
      );
      return true;
    }
    return false;
  }

  void _recordEdit(
    int offset,
    int length,
    String replacement,
    String oldSymbol,
  ) {
    if (!_editedOffsets.add(offset)) {
      return;
    }
    final line = lineInfo.getLocation(offset).lineNumber;
    edits.add(
      MigrationEdit(
        offset: offset,
        length: length,
        replacement: replacement,
        oldSymbol: oldSymbol,
        newSymbol: replacement,
        line: line,
      ),
    );
  }

  void _addWarning(int offset, String message) {
    final line = lineInfo.getLocation(offset).lineNumber;
    warnings.add(
      MigrationWarning(filePath: fileRelPosix, line: line, message: message),
    );
  }

  String? _resolveImportUri(String? rawUri) {
    if (rawUri == null || rawUri.isEmpty || rawUri.startsWith('dart:')) {
      return null;
    }
    if (rawUri.startsWith('package:')) {
      if (packageName != null && rawUri.startsWith('package:$packageName/')) {
        return p.posix.normalize(
          'lib/${rawUri.substring('package:$packageName/'.length)}',
        );
      }
      return null;
    }
    return p.posix.normalize(
      p.posix.join(p.posix.dirname(fileRelPosix), rawUri),
    );
  }

  @override
  void visitImportDirective(ImportDirective node) {
    if (options.autoMigrateImports &&
        symbolMap.importUriReplacements.isNotEmpty) {
      final rawUri = node.uri.stringValue;
      final resolved = _resolveImportUri(rawUri);
      final replacementTarget = resolved != null
          ? symbolMap.importUriReplacements[resolved]
          : null;
      if (rawUri != null && replacementTarget != null) {
        final String newUri;
        if (rawUri.startsWith('package:') &&
            packageName != null &&
            replacementTarget.startsWith('lib/')) {
          newUri =
              'package:$packageName/${replacementTarget.substring('lib/'.length)}';
        } else {
          newUri = p.posix.relative(
            replacementTarget,
            from: p.posix.dirname(fileRelPosix),
          );
        }
        if (newUri != rawUri) {
          _recordEdit(node.uri.offset, node.uri.length, "'$newUri'", rawUri);
        }
      }
    }

    if (confirmedImportNodes.contains(node)) {
      for (final combinator in node.combinators) {
        _rewriteCombinator(combinator);
      }
    }
  }

  @override
  void visitExportDirective(ExportDirective node) {
    if (confirmedExportNodes.contains(node)) {
      for (final combinator in node.combinators) {
        _rewriteCombinator(combinator);
      }
    }
  }

  void _rewriteCombinator(Combinator combinator) {
    final NodeList<SimpleIdentifier> names;
    if (combinator is ShowCombinator) {
      names = combinator.shownNames;
    } else if (combinator is HideCombinator) {
      names = combinator.hiddenNames;
    } else {
      return;
    }

    final existingNames = names.map((n) => n.name).toSet();
    final newNames = <String>[];
    var changed = false;

    for (final id in names) {
      final replacement =
          _lookupReplacement(id.name) ?? symbolMap.enumHelperRenames[id.name];
      final target = replacement != null
          ? _baseSymbolName(replacement)
          : id.name;
      if (target != id.name) {
        changed = true;
      }
      if (!newNames.contains(target)) {
        // Avoid adding duplicate if canonical already existed in original list
        if (target == id.name ||
            !existingNames.contains(target) ||
            !newNames.contains(target)) {
          newNames.add(target);
        }
      }
    }

    if (changed && names.isNotEmpty) {
      final start = names.first.offset;
      final end = names.last.end;
      _recordEdit(
        start,
        end - start,
        newNames.join(', '),
        names.map((n) => n.name).join(', '),
      );
    }
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    final scope = <String>{};
    if (node.parameters != null) {
      for (final param in node.parameters!.parameters) {
        final name = param.name?.lexeme;
        if (name != null) scope.add(name);
      }
    }
    _localScopes.add(scope);
    super.visitMethodDeclaration(node);
    _localScopes.removeLast();
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    final scope = <String>{};
    final params = node.functionExpression.parameters;
    if (params != null) {
      for (final param in params.parameters) {
        final name = param.name?.lexeme;
        if (name != null) scope.add(name);
      }
    }
    _localScopes.add(scope);
    super.visitFunctionDeclaration(node);
    _localScopes.removeLast();
  }

  @override
  void visitConstructorDeclaration(ConstructorDeclaration node) {
    final scope = <String>{};
    for (final param in node.parameters.parameters) {
      final name = param.name?.lexeme;
      if (name != null) scope.add(name);
    }
    _localScopes.add(scope);
    super.visitConstructorDeclaration(node);
    _localScopes.removeLast();
  }

  @override
  void visitBlock(Block node) {
    _localScopes.add(<String>{});
    super.visitBlock(node);
    _localScopes.removeLast();
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    if (_localScopes.isNotEmpty) {
      _localScopes.last.add(node.name.lexeme);
    }
    super.visitVariableDeclaration(node);
  }

  @override
  void visitCatchClause(CatchClause node) {
    final scope = <String>{};
    if (node.exceptionParameter != null) {
      scope.add(node.exceptionParameter!.name.lexeme);
    }
    if (node.stackTraceParameter != null) {
      scope.add(node.stackTraceParameter!.name.lexeme);
    }
    _localScopes.add(scope);
    super.visitCatchClause(node);
    _localScopes.removeLast();
  }

  @override
  void visitNamedType(NamedType node) {
    final prefix = node.importPrefix?.name.lexeme;
    final oldName = node.name.lexeme;
    final newName = _lookupReplacement(oldName);

    if (newName != null &&
        _isSymbolConfirmed(oldName, prefix) &&
        !_hasUnprefixedConflict(newName, prefix, node.name.offset, oldName)) {
      final parent = node.parent;
      if (parent is ConstructorName &&
          parent.name?.name == 'fromJson' &&
          symbolMap.genericWrapperTypes.containsKey(oldName)) {
        _addWarning(
          node.name.offset,
          'Collapsed generic wrapper `$oldName.fromJson(...)` now requires '
          '`fromJsonT` on `$newName.fromJson(json, ...)`. Update manually.',
        );
      } else if (prefix != null &&
          symbolMap.genericWrapperRefs.containsKey(oldName)) {
        final wrapperRef = symbolMap.genericWrapperRefs[oldName]!;
        final qualifiedType = wrapperRef.toDartType(
          importPrefix: prefix,
          useEnumPrefix: false,
        );
        _recordEdit(
          node.offset,
          node.name.end - node.offset,
          qualifiedType,
          '$prefix.$oldName',
        );
      } else {
        _recordEdit(node.name.offset, node.name.length, newName, oldName);
      }
    }

    super.visitNamedType(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (node.parent is NamedType) {
      return;
    }

    final prefixName = node.prefix.name;
    final idName = node.identifier.name;

    // Case 1: `api.ExpressError` or `enums.FoodPayByEnum`
    if (confirmedPrefixes.containsKey(prefixName)) {
      final replacement =
          _lookupReplacement(idName) ?? symbolMap.enumHelperRenames[idName];
      if (replacement != null && _isSymbolConfirmed(idName, prefixName)) {
        final parent = node.parent;
        if (parent is MethodInvocation &&
            parent.target == node &&
            parent.methodName.name == 'fromJson' &&
            symbolMap.genericWrapperTypes.containsKey(idName)) {
          final wrapperRef = symbolMap.genericWrapperRefs[idName];
          final args = parent.argumentList.arguments;
          if (wrapperRef != null && args.length == 1) {
            final targetType = wrapperRef.toDartType(
              importPrefix: prefixName,
              useEnumPrefix: false,
            );
            _recordEdit(
              node.offset,
              node.length,
              targetType,
              '$prefixName.$idName',
            );
            final fromJsonArg = wrapperRef.arg.userFromJsonExpr(
              null,
              prefixName,
            );
            _recordEdit(args.first.end, 0, ', $fromJsonArg', '');
          } else {
            _addWarning(
              node.identifier.offset,
              'Collapsed generic wrapper `$prefixName.$idName.fromJson(...)` now '
              'requires `fromJsonT` on `$prefixName.$replacement.fromJson(json, ...)`. Update manually.',
            );
          }
        } else {
          _recordEdit(
            node.identifier.offset,
            node.identifier.length,
            replacement,
            idName,
          );
        }
        return;
      }
    }

    // Case 2: Unprefixed `ExpressPayByEnum.sender` or `ExpressOrderDto.fromJsonFactory`
    if (!_isLocalVariable(prefixName)) {
      final replacement = _lookupReplacement(prefixName);
      if (replacement != null &&
          _isSymbolConfirmed(prefixName, null) &&
          !_hasUnprefixedConflict(
            replacement,
            null,
            node.prefix.offset,
            prefixName,
          )) {
        _recordEdit(
          node.prefix.offset,
          node.prefix.length,
          replacement,
          prefixName,
        );
      }
    }
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final target = node.target;
    final methodName = node.methodName.name;

    if (target == null) {
      // Unprefixed enum helper call or constructor invocation without `new`
      final replacement =
          symbolMap.enumHelperRenames[methodName] ??
          _lookupReplacement(methodName);
      if (replacement != null &&
          !_isLocalVariable(methodName) &&
          _isSymbolConfirmed(methodName, null) &&
          !_hasUnprefixedConflict(
            replacement,
            null,
            node.methodName.offset,
            methodName,
          )) {
        _recordEdit(
          node.methodName.offset,
          node.methodName.length,
          replacement,
          methodName,
        );
      }
    } else if (target is SimpleIdentifier) {
      final targetName = target.name;
      if (confirmedPrefixes.containsKey(targetName)) {
        // Prefixed call: api.foodPayByEnumFromJson(x) or api.ExpressOrderDto(...)
        final replacement =
            symbolMap.enumHelperRenames[methodName] ??
            _lookupReplacement(methodName);
        if (replacement != null && _isSymbolConfirmed(methodName, targetName)) {
          _recordEdit(
            node.methodName.offset,
            node.methodName.length,
            replacement,
            methodName,
          );
        }
      } else if (!_isLocalVariable(targetName)) {
        // Unprefixed static/factory call: ExpressOrderDto.fromJson(json)
        final replacement = _lookupReplacement(targetName);
        if (replacement != null &&
            _isSymbolConfirmed(targetName, null) &&
            !_hasUnprefixedConflict(
              replacement,
              null,
              target.offset,
              targetName,
            )) {
          if (methodName == 'fromJson' &&
              symbolMap.genericWrapperTypes.containsKey(targetName)) {
            final wrapperRef = symbolMap.genericWrapperRefs[targetName];
            final args = node.argumentList.arguments;
            if (wrapperRef != null && args.length == 1) {
              final targetType = wrapperRef.toDartType(useEnumPrefix: false);
              _recordEdit(target.offset, target.length, targetType, targetName);
              final fromJsonArg = wrapperRef.arg.userFromJsonExpr();
              _recordEdit(args.first.end, 0, ', $fromJsonArg', '');
            } else {
              _addWarning(
                target.offset,
                'Collapsed generic wrapper `$targetName.fromJson(...)` now '
                'requires `fromJsonT` on `$replacement.fromJson(json, ...)`. Update manually.',
              );
            }
          } else {
            _recordEdit(target.offset, target.length, replacement, targetName);
          }
        }
      }
    }

    super.visitMethodInvocation(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (_editedOffsets.contains(node.offset)) {
      return;
    }
    final parent = node.parent;
    if (parent is NamedType ||
        parent is ImportDirective ||
        parent is ExportDirective ||
        parent is ShowCombinator ||
        parent is HideCombinator ||
        parent is Label ||
        parent is PrefixedIdentifier) {
      return;
    }
    if (parent is PropertyAccess && parent.propertyName == node) {
      return;
    }
    if (parent is MethodInvocation &&
        (parent.methodName == node || parent.target == node)) {
      return;
    }
    if (parent is Declaration) {
      return;
    }
    if (_isLocalVariable(node.name)) {
      return;
    }

    final replacement =
        _lookupReplacement(node.name) ?? symbolMap.enumHelperRenames[node.name];
    if (replacement != null &&
        _isSymbolConfirmed(node.name, null) &&
        !_hasUnprefixedConflict(replacement, null, node.offset, node.name)) {
      _recordEdit(node.offset, node.length, replacement, node.name);
    }
  }
}
