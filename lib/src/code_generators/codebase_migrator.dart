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

    final fileContexts =
        <
          String,
          ({
            Map<String?, List<_CombinatorFilter>> confirmedPrefixes,
            Set<ImportDirective> confirmedImportNodes,
            Set<ExportDirective> confirmedExportNodes,
            Set<String> nonSwaggerShownNames,
          })
        >{};

    for (final relPosix in discoveredFiles) {
      fileContexts[relPosix] = collectDirectives(relPosix, parsedFiles[relPosix]!);
    }

    // Build cross-file callable parameter enum signature index for dot-shorthand migration.
    final callableSignatures = <String, _CallableEnumSignature>{};
    if (symbolMap.enumValueRenames.isNotEmpty) {
      final ambiguousKeys = <String>{};

      void recordSignature(String key, FormalParameterList? paramList) {
        if (paramList == null || ambiguousKeys.contains(key)) {
          return;
        }
        final sig = _extractCallableEnumSignature(paramList, symbolMap);
        if (sig.isEmpty) {
          return;
        }
        final existing = callableSignatures[key];
        if (existing == null) {
          callableSignatures[key] = sig;
        } else if (!existing.matches(sig)) {
          callableSignatures.remove(key);
          ambiguousKeys.add(key);
        }
      }

      // Build cross-file callable return-wrapper index for `.data?.` migration.
    final callableReturnWrappers = <String, String>{};
    if (symbolMap.wrapperNullableFields.isNotEmpty) {
      final ambiguousReturnKeys = <String>{};

      void recordReturnWrapper(String key, TypeAnnotation? returnType) {
        if (ambiguousReturnKeys.contains(key)) return;
        final retName = _extractUnwrappedReturnTypeName(returnType);
        final wrapperName = retName != null &&
                symbolMap.wrapperNullableFields.containsKey(retName)
            ? retName
            : null;
        if (wrapperName == null) return;
        final existing = callableReturnWrappers[key];
        if (existing == null) {
          callableReturnWrappers[key] = wrapperName;
        } else if (existing != wrapperName) {
          callableReturnWrappers.remove(key);
          ambiguousReturnKeys.add(key);
        }
      }

      for (final relPosix in discoveredFiles) {
        final ctx = fileContexts[relPosix]!;
        if (ctx.confirmedPrefixes.isEmpty) {
          continue;
        }
        final unit = parsedFiles[relPosix]!.unit;
        for (final decl in unit.declarations) {
          if (decl is ClassDeclaration) {
            final className = decl.namePart.typeName.lexeme;
            for (final member in decl.body.members) {
              if (member is MethodDeclaration) {
                final methodName = member.name.lexeme;
                recordReturnWrapper('$className.$methodName', member.returnType);
                recordReturnWrapper(methodName, member.returnType);
              }
            }
          } else if (decl is FunctionDeclaration) {
            recordReturnWrapper(
              decl.name.lexeme,
              decl.returnType,
            );
          }
        }
      }
    }

    for (final relPosix in discoveredFiles) {
        final ctx = fileContexts[relPosix]!;
        if (ctx.confirmedPrefixes.isEmpty) {
          continue;
        }
        final unit = parsedFiles[relPosix]!.unit;
        for (final decl in unit.declarations) {
          if (decl is ClassDeclaration) {
            final className = decl.namePart.typeName.lexeme;
            for (final member in decl.body.members) {
              if (member is MethodDeclaration) {
                final methodName = member.name.lexeme;
                recordSignature('$className.$methodName', member.parameters);
                recordSignature(methodName, member.parameters);
              } else if (member is ConstructorDeclaration) {
                final ctorName = member.name?.lexeme;
                final full = ctorName == null ? className : '$className.$ctorName';
                recordSignature(full, member.parameters);
              }
            }
          } else if (decl is FunctionDeclaration) {
            recordSignature(
              decl.name.lexeme,
              decl.functionExpression.parameters,
            );
          }
        }
      }
    }

    // Build cross-file callable return-wrapper index for `.data?.` migration.
    final callableReturnWrappers = <String, String>{};
    if (symbolMap.wrapperNullableFields.isNotEmpty) {
      final ambiguousReturnKeys = <String>{};

      void recordReturnWrapper(String key, TypeAnnotation? returnType) {
        if (ambiguousReturnKeys.contains(key)) return;
        final retName = _extractUnwrappedReturnTypeName(returnType);
        final wrapperName = retName != null &&
                symbolMap.wrapperNullableFields.containsKey(retName)
            ? retName
            : null;
        if (wrapperName == null) return;
        final existing = callableReturnWrappers[key];
        if (existing == null) {
          callableReturnWrappers[key] = wrapperName;
        } else if (existing != wrapperName) {
          callableReturnWrappers.remove(key);
          ambiguousReturnKeys.add(key);
        }
      }

      for (final relPosix in discoveredFiles) {
        final ctx = fileContexts[relPosix]!;
        if (ctx.confirmedPrefixes.isEmpty) {
          continue;
        }
        final unit = parsedFiles[relPosix]!.unit;
        for (final decl in unit.declarations) {
          if (decl is ClassDeclaration) {
            final className = decl.namePart.typeName.lexeme;
            for (final member in decl.body.members) {
              if (member is MethodDeclaration) {
                final methodName = member.name.lexeme;
                recordReturnWrapper('$className.$methodName', member.returnType);
                recordReturnWrapper(methodName, member.returnType);
              }
            }
          } else if (decl is FunctionDeclaration) {
            recordReturnWrapper(
              decl.name.lexeme,
              decl.returnType,
            );
          }
        }
      }
    }

    for (final relPosix in discoveredFiles) {
      final parsed = parsedFiles[relPosix]!;
      final ctx = fileContexts[relPosix]!;
      final confirmedPrefixes = ctx.confirmedPrefixes;
      final confirmedImportNodes = ctx.confirmedImportNodes;
      final confirmedExportNodes = ctx.confirmedExportNodes;
      final nonSwaggerShownNames = ctx.nonSwaggerShownNames;

      final canMigrateCrossFile =
          (callableSignatures.isNotEmpty ||
              callableReturnWrappers.isNotEmpty) &&
          parsed.content.contains('.');
      if (confirmedPrefixes.isEmpty &&
          confirmedExportNodes.isEmpty &&
          !canMigrateCrossFile) {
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
        callableSignatures: callableSignatures,
        callableReturnWrappers: callableReturnWrappers,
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

class _CallableEnumSignature {
  const _CallableEnumSignature({
    required this.positional,
    required this.named,
  });

  final Map<int, String> positional;
  final Map<String, String> named;

  bool get isEmpty => positional.isEmpty && named.isEmpty;

  bool matches(_CallableEnumSignature other) {
    if (positional.length != other.positional.length ||
        named.length != other.named.length) {
      return false;
    }
    for (final e in positional.entries) {
      if (other.positional[e.key] != e.value) return false;
    }
    for (final e in named.entries) {
      if (other.named[e.key] != e.value) return false;
    }
    return true;
  }
}

String? _extractUnwrappedReturnTypeName(TypeAnnotation? type) {
  if (type is NamedType) {
    final base = type.name.lexeme;
    if ((base == 'Future' || base == 'FutureOr') &&
        type.typeArguments != null &&
        type.typeArguments!.arguments.length == 1) {
      return _extractUnwrappedReturnTypeName(
        type.typeArguments!.arguments.first,
      );
    }
    return base;
  }
  return null;
}

String? _extractTypeAnnotationName(TypeAnnotation? type) {
  if (type is NamedType) {
    final base = type.name.lexeme;
    if ((base == 'List' || base == 'Iterable' || base == 'Set') &&
        type.typeArguments != null &&
        type.typeArguments!.arguments.length == 1) {
      final inner = _extractTypeAnnotationName(
        type.typeArguments!.arguments.first,
      );
      return inner != null ? 'List<$inner>' : null;
    }
    return base;
  }
  return null;
}

(String? name, String? typeName) _extractParamNameAndType(
  FormalParameter param,
) {
  if (param is RegularFormalParameter) {
    return (param.name?.lexeme, _extractTypeAnnotationName(param.type));
  }
  if (param is FieldFormalParameter) {
    return (param.name.lexeme, _extractTypeAnnotationName(param.type));
  }
  return (param.name?.lexeme, null);
}

_CallableEnumSignature _extractCallableEnumSignature(
  FormalParameterList paramList,
  MigrationSymbolMap symbolMap,
) {
  final positional = <int, String>{};
  final named = <String, String>{};
  var posIndex = 0;

  for (final param in paramList.parameters) {
    final (name, typeName) = _extractParamNameAndType(param);
    final resolvedEnum = typeName != null
        ? (symbolMap.enumValueRenames.containsKey(typeName)
              ? typeName
              : (symbolMap.enumRenames[typeName] != null &&
                        symbolMap.enumValueRenames.containsKey(
                          symbolMap.enumRenames[typeName],
                        )
                    ? symbolMap.enumRenames[typeName]
                    : null))
        : null;
    if (param.isNamed) {
      if (name != null && resolvedEnum != null) {
        named[name] = resolvedEnum;
      }
    } else {
      if (resolvedEnum != null) {
        positional[posIndex] = resolvedEnum;
      }
      posIndex++;
    }
  }

  return _CallableEnumSignature(positional: positional, named: named);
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
    required this.callableSignatures,
    this.callableReturnWrappers = const {},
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
  final Map<String, _CallableEnumSignature> callableSignatures;
  final Map<String, String> callableReturnWrappers;

  final List<MigrationEdit> edits = [];
  final List<MigrationWarning> warnings = [];
  final Set<int> _editedOffsets = {};
  final List<Set<String>> _localScopes = [];
  final List<Map<String, String>> _typeScopes = [];

  bool _isLocalVariable(String name) {
    for (var i = _localScopes.length - 1; i >= 0; i--) {
      if (_localScopes[i].contains(name)) {
        return true;
      }
    }
    return false;
  }

  String? _lookupVarType(String name) {
    for (var i = _typeScopes.length - 1; i >= 0; i--) {
      final t = _typeScopes[i][name];
      if (t != null) return t;
    }
    return null;
  }

  String? _resolveSwaggerTypeName(String? rawType) {
    if (rawType == null) return null;
    if (symbolMap.enumValueRenames.containsKey(rawType) ||
        symbolMap.modelFieldRenames.containsKey(rawType) ||
        symbolMap.modelPropertyTypes.containsKey(rawType) ||
        symbolMap.wrapperNullableFields.containsKey(rawType) ||
        symbolMap.widenedNullableFields.containsKey(rawType)) {
      return rawType;
    }
    final modelAlias = symbolMap.modelRenames[rawType];
    if (modelAlias != null) return modelAlias;
    final enumAlias = symbolMap.enumRenames[rawType];
    if (enumAlias != null) return enumAlias;
    return null;
  }

  String? _unwrapListType(String? typeName) {
    if (typeName == null) return null;
    if (typeName.startsWith('List<') && typeName.endsWith('>')) {
      return typeName.substring(5, typeName.length - 1);
    }
    return null;
  }

  String? _inferExpressionType(Expression? expr) {
    if (expr == null) return null;
    if (expr is ParenthesizedExpression) {
      return _inferExpressionType(expr.expression);
    }
    if (expr is PostfixExpression && expr.operator.lexeme == '!') {
      return _inferExpressionType(expr.operand);
    }
    if (expr is BinaryExpression && expr.operator.lexeme == '??') {
      return _inferExpressionType(expr.leftOperand);
    }
    if (expr is AwaitExpression) {
      return _inferExpressionType(expr.expression);
    }
    if (expr is SimpleIdentifier) {
      return _lookupVarType(expr.name);
    }
    if (expr is PrefixedIdentifier) {
      final targetType = _lookupVarType(expr.prefix.name);
      if (targetType != null) {
        if (expr.identifier.name == 'body' &&
            targetType.startsWith('ChopperResponse<') &&
            targetType.endsWith('>')) {
          return targetType.substring('ChopperResponse<'.length, targetType.length - 1);
        }
        return symbolMap.modelPropertyTypes[targetType]?[expr.identifier.name];
      }
      return null;
    }
    if (expr is PropertyAccess) {
      final targetType = _inferExpressionType(expr.target);
      if (targetType != null) {
        if (expr.propertyName.name == 'body' &&
            targetType.startsWith('ChopperResponse<') &&
            targetType.endsWith('>')) {
          return targetType.substring('ChopperResponse<'.length, targetType.length - 1);
        }
        return symbolMap.modelPropertyTypes[targetType]?[expr.propertyName.name];
      }
      return null;
    }
    if (expr is InstanceCreationExpression) {
      final name = expr.constructorName.type.name.lexeme;
      return _resolveSwaggerTypeName(name);
    }
    if (expr is MethodInvocation) {
      final target = expr.target;
      final method = expr.methodName.name;
      final clientWrapper = symbolMap.clientMethodReturnWrappers[method];
      if (clientWrapper != null) {
        return 'ChopperResponse<$clientWrapper>';
      }
      if (target == null) {
        final helperWrapper = callableReturnWrappers[method];
        if (helperWrapper != null) return helperWrapper;
        return _resolveSwaggerTypeName(method);
      }
      if (target is SimpleIdentifier) {
        if (confirmedPrefixes.containsKey(target.name)) {
          return _resolveSwaggerTypeName(method);
        }
        final helperWrapper =
            callableReturnWrappers['${target.name}.$method'] ??
            callableReturnWrappers[method];
        if (helperWrapper != null) return helperWrapper;
      }
      if (method == 'copyWith' || method == 'copyWithWrapped') {
        return _inferExpressionType(target);
      }
      final fallbackWrapper = callableReturnWrappers[method];
      if (fallbackWrapper != null) return fallbackWrapper;
    }
    return null;
  }

  String? _inferIterableElementType(Expression? expr) {
    if (expr == null) return null;
    if (expr is ParenthesizedExpression) {
      return _inferIterableElementType(expr.expression);
    }
    if (expr is PostfixExpression && expr.operator.lexeme == '!') {
      return _inferIterableElementType(expr.operand);
    }
    if (expr is BinaryExpression && expr.operator.lexeme == '??') {
      return _inferIterableElementType(expr.leftOperand);
    }
    if (expr is SimpleIdentifier) {
      final t = _lookupVarType(expr.name);
      return _unwrapListType(t) ?? _resolveSwaggerTypeName(t);
    }
    if (expr is PrefixedIdentifier) {
      final targetType = _lookupVarType(expr.prefix.name);
      if (targetType != null) {
        return symbolMap.modelPropertyTypes[targetType]?[expr.identifier.name];
      }
    }
    if (expr is PropertyAccess) {
      final targetType = _inferExpressionType(expr.target);
      if (targetType != null) {
        return symbolMap.modelPropertyTypes[targetType]?[expr.propertyName.name];
      }
    }
    return null;
  }

  void _rewriteModelNamedArgs(String modelName, ArgumentList argumentList) {
    final fieldRenames = symbolMap.modelFieldRenames[modelName];
    if (fieldRenames == null || fieldRenames.isEmpty) {
      return;
    }
    for (final arg in argumentList.arguments) {
      if (arg is NamedArgument) {
        final label = arg.name;
        final escaped = fieldRenames[label.lexeme];
        if (escaped != null) {
          _recordEdit(label.offset, label.length, escaped, label.lexeme);
        }
      }
    }
  }

  bool _isWidenedNullableAccess(Expression? expr) {
    if ((symbolMap.widenedNullableFields.isEmpty &&
            symbolMap.wrapperNullableFields.isEmpty) ||
        expr == null) {
      return false;
    }
    var cur = expr;
    while (cur is ParenthesizedExpression) {
      cur = cur.expression;
    }
    if (cur is PrefixedIdentifier) {
      final objType = _lookupVarType(cur.prefix.name);
      if (objType == null) return false;
      if (symbolMap.wrapperNullableFields[objType] == cur.identifier.name) {
        return true;
      }
      return symbolMap.widenedNullableFields[objType]?.contains(
            cur.identifier.name,
          ) ??
          false;
    }
    if (cur is PropertyAccess) {
      final objType = _inferExpressionType(cur.target);
      if (objType == null) return false;
      if (symbolMap.wrapperNullableFields[objType] == cur.propertyName.name) {
        return true;
      }
      return symbolMap.widenedNullableFields[objType]?.contains(
            cur.propertyName.name,
          ) ??
          false;
    }
    return false;
  }

  bool _isNullGuarded(Expression target) {
    final targetSource = target.toSource();
    // Dart does not type-promote null-aware chains (`result.body?.data != null`)
    // or getter chains on `body`.
    if (targetSource.contains('?.') || target is PropertyAccess) {
      return false;
    }
    bool conditionGuardsTarget(Expression cond) {
      if (cond is BinaryExpression) {
        if (cond.operator.lexeme == '!=' &&
            cond.rightOperand is NullLiteral &&
            cond.leftOperand.toSource() == targetSource) {
          return true;
        }
        if (cond.operator.lexeme == '&&') {
          return conditionGuardsTarget(cond.leftOperand) ||
              conditionGuardsTarget(cond.rightOperand);
        }
      }
      return false;
    }

    AstNode? cur = target.parent;
    while (cur != null) {
      if (cur is IfStatement && conditionGuardsTarget(cur.expression)) {
        return true;
      }
      if (cur is ConditionalExpression &&
          conditionGuardsTarget(cur.condition)) {
        return true;
      }
      if (cur is BinaryExpression &&
          cur.operator.lexeme == '&&' &&
          conditionGuardsTarget(cur.leftOperand)) {
        return true;
      }
      if (cur is FunctionBody) {
        break;
      }
      cur = cur.parent;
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

  void _pushParamsScope(FormalParameterList? paramList) {
    final scope = <String>{};
    final typeScope = <String, String>{};
    if (paramList != null) {
      for (final param in paramList.parameters) {
        final (name, typeName) = _extractParamNameAndType(param);
        if (name != null) {
          scope.add(name);
          if (typeName != null) {
            final inner = _unwrapListType(typeName);
            if (inner != null) {
              final resolvedInner = _resolveSwaggerTypeName(inner);
              if (resolvedInner != null) {
                typeScope[name] = 'List<$resolvedInner>';
              }
            } else {
              final resolved = _resolveSwaggerTypeName(typeName);
              if (resolved != null) {
                typeScope[name] = resolved;
              }
            }
          }
        }
      }
    }
    _localScopes.add(scope);
    _typeScopes.add(typeScope);
  }

  void _popScope() {
    _localScopes.removeLast();
    _typeScopes.removeLast();
  }

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    final typeScope = <String, String>{};
    for (final member in node.body.members) {
      if (member is FieldDeclaration) {
        final typeName = _extractTypeAnnotationName(member.fields.type);
        if (typeName != null) {
          final inner = _unwrapListType(typeName);
          final resolved = inner != null
              ? (_resolveSwaggerTypeName(inner) != null
                    ? 'List<${_resolveSwaggerTypeName(inner)}>'
                    : null)
              : _resolveSwaggerTypeName(typeName);
          if (resolved != null) {
            for (final v in member.fields.variables) {
              typeScope[v.name.lexeme] = resolved;
            }
          }
        }
      }
    }
    _localScopes.add(<String>{});
    _typeScopes.add(typeScope);
    super.visitClassDeclaration(node);
    _popScope();
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    _pushParamsScope(node.parameters);
    super.visitMethodDeclaration(node);
    _popScope();
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    _pushParamsScope(node.functionExpression.parameters);
    super.visitFunctionDeclaration(node);
    _popScope();
  }

  @override
  void visitConstructorDeclaration(ConstructorDeclaration node) {
    _pushParamsScope(node.parameters);
    super.visitConstructorDeclaration(node);
    _popScope();
  }

  @override
  void visitBlock(Block node) {
    _localScopes.add(<String>{});
    _typeScopes.add(<String, String>{});
    super.visitBlock(node);
    _popScope();
  }

  @override
  void visitForStatement(ForStatement node) {
    final scope = <String>{};
    final typeScope = <String, String>{};
    final parts = node.forLoopParts;
    if (parts is ForEachPartsWithDeclaration) {
      final name = parts.loopVariable.name.lexeme;
      scope.add(name);
      final explicitType = _extractTypeAnnotationName(parts.loopVariable.type);
      final resolved = _resolveSwaggerTypeName(explicitType) ??
          _inferIterableElementType(parts.iterable);
      if (resolved != null) {
        typeScope[name] = resolved;
      }
    }
    _localScopes.add(scope);
    _typeScopes.add(typeScope);
    super.visitForStatement(node);
    _popScope();
  }

  @override
  void visitForElement(ForElement node) {
    final scope = <String>{};
    final typeScope = <String, String>{};
    final parts = node.forLoopParts;
    if (parts is ForEachPartsWithDeclaration) {
      final name = parts.loopVariable.name.lexeme;
      scope.add(name);
      final explicitType = _extractTypeAnnotationName(parts.loopVariable.type);
      final resolved = _resolveSwaggerTypeName(explicitType) ??
          _inferIterableElementType(parts.iterable);
      if (resolved != null) {
        typeScope[name] = resolved;
      }
    }
    _localScopes.add(scope);
    _typeScopes.add(typeScope);
    super.visitForElement(node);
    _popScope();
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    final scope = <String>{};
    final typeScope = <String, String>{};
    final params = node.parameters;
    if (params != null && params.parameters.isNotEmpty) {
      for (final param in params.parameters) {
        final (name, typeName) = _extractParamNameAndType(param);
        if (name != null) {
          scope.add(name);
          final resolved = _resolveSwaggerTypeName(typeName);
          if (resolved != null) {
            typeScope[name] = resolved;
          }
        }
      }
      // Infer first parameter type from iterable method call: items.map((e) => ...)
      final firstParamName = params.parameters.first.name?.lexeme;
      if (firstParamName != null && !typeScope.containsKey(firstParamName)) {
        final argList = node.parent;
        final invocation = argList is ArgumentList ? argList.parent : null;
        if (invocation is MethodInvocation &&
            const {
              'map',
              'where',
              'forEach',
              'expand',
              'firstWhere',
              'firstWhereOrNull',
              'lastWhere',
              'any',
              'every',
            }.contains(invocation.methodName.name)) {
          final elemType = _inferIterableElementType(invocation.target);
          if (elemType != null) {
            typeScope[firstParamName] = elemType;
          }
        }
      }
    }
    _localScopes.add(scope);
    _typeScopes.add(typeScope);
    super.visitFunctionExpression(node);
    _popScope();
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    final name = node.name.lexeme;
    if (_localScopes.isNotEmpty) {
      _localScopes.last.add(name);
    }
    if (_typeScopes.isNotEmpty) {
      String? resolved;
      final parent = node.parent;
      if (parent is VariableDeclarationList) {
        final explicitType = _extractTypeAnnotationName(parent.type);
        if (explicitType != null) {
          final inner = _unwrapListType(explicitType);
          if (inner != null) {
            final ri = _resolveSwaggerTypeName(inner);
            resolved = ri != null ? 'List<$ri>' : null;
          } else {
            resolved = _resolveSwaggerTypeName(explicitType);
          }
        }
      }
      resolved ??= _inferExpressionType(node.initializer);
      if (resolved != null) {
        _typeScopes.last[name] = resolved;
      }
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
    _typeScopes.add(<String, String>{});
    super.visitCatchClause(node);
    _popScope();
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
            final fromJsonArg = wrapperRef.userFromJsonArgExpr(
              importPrefix: prefixName,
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

    // Case 2: Unprefixed `ExpressPayByEnum.sender` or `TranslationFields.name` or `variant.required`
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

      if (_isSymbolConfirmed(prefixName, null)) {
        final valRename = symbolMap.enumValueRenames[prefixName]?[idName];
        if (valRename != null) {
          _recordEdit(
            node.identifier.offset,
            node.identifier.length,
            valRename,
            idName,
          );
        }
      }
    }

    // Case 3: Property access on a typed local variable / parameter / field (`variant.required`)
    final varType = _lookupVarType(prefixName);
    if (varType != null) {
      final fieldRename = symbolMap.modelFieldRenames[varType]?[idName];
      if (fieldRename != null) {
        _recordEdit(
          node.identifier.offset,
          node.identifier.length,
          fieldRename,
          idName,
        );
      }
    }
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    final propName = node.propertyName.name;
    final target = node.target;

    if (target is PrefixedIdentifier &&
        confirmedPrefixes.containsKey(target.prefix.name)) {
      final prefixName = target.prefix.name;
      final enumName = target.identifier.name;
      if (_isSymbolConfirmed(enumName, prefixName)) {
        final valRename = symbolMap.enumValueRenames[enumName]?[propName];
        if (valRename != null) {
          _recordEdit(
            node.propertyName.offset,
            node.propertyName.length,
            valRename,
            propName,
          );
        }
      }
    } else {
      if (!node.isNullAware &&
          node.operator.lexeme == '.' &&
          target != null &&
          _isWidenedNullableAccess(target) &&
          !_isNullGuarded(target)) {
        _recordEdit(node.operator.offset, node.operator.length, '?.', '.');
      }
      final targetType = _inferExpressionType(target);
      if (targetType != null) {
        final fieldRename = symbolMap.modelFieldRenames[targetType]?[propName];
        if (fieldRename != null) {
          _recordEdit(
            node.propertyName.offset,
            node.propertyName.length,
            fieldRename,
            propName,
          );
        }
      }
    }

    super.visitPropertyAccess(node);
  }

  @override
  void visitIndexExpression(IndexExpression node) {
    final target = node.target;
    if (!node.isNullAware &&
        node.question == null &&
        target != null &&
        _isWidenedNullableAccess(target) &&
        !_isNullGuarded(target)) {
      _recordEdit(node.leftBracket.offset, 0, '?', '');
    }
    super.visitIndexExpression(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final typeName = node.constructorName.type.name.lexeme;
    final prefix = node.constructorName.type.importPrefix?.name.lexeme;
    if (_isSymbolConfirmed(typeName, prefix)) {
      _rewriteModelNamedArgs(typeName, node.argumentList);
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitDotShorthandPropertyAccess(DotShorthandPropertyAccess node) {
    final propName = node.propertyName.name;
    final enumName = _inferDotShorthandEnumType(node);
    if (enumName != null) {
      final valRename = symbolMap.enumValueRenames[enumName]?[propName];
      if (valRename != null) {
        _recordEdit(
          node.propertyName.offset,
          node.propertyName.length,
          valRename,
          propName,
        );
      }
    }
    super.visitDotShorthandPropertyAccess(node);
  }

  String? _inferDotShorthandEnumType(DotShorthandPropertyAccess node) {
    final parent = node.parent;
    if (parent is NamedArgument) {
      final argName = parent.name.lexeme;
      final argList = parent.parent;
      if (argList is ArgumentList) {
        final call = argList.parent;
        if (call is InstanceCreationExpression) {
          final modelName = _resolveSwaggerTypeName(
            call.constructorName.type.name.lexeme,
          );
          if (modelName != null) {
            final t = symbolMap.modelPropertyTypes[modelName]?[argName];
            if (t != null && symbolMap.enumValueRenames.containsKey(t)) {
              return t;
            }
          }
          final sig =
              callableSignatures[call.constructorName.type.name.lexeme];
          return sig?.named[argName];
        }
        if (call is MethodInvocation) {
          final target = call.target;
          final methodName = call.methodName.name;
          if (target == null) {
            final modelName = _resolveSwaggerTypeName(methodName);
            if (modelName != null) {
              final t = symbolMap.modelPropertyTypes[modelName]?[argName];
              if (t != null && symbolMap.enumValueRenames.containsKey(t)) {
                return t;
              }
            }
            return callableSignatures[methodName]?.named[argName];
          }
          if (target is SimpleIdentifier &&
              confirmedPrefixes.containsKey(target.name)) {
            final modelName = _resolveSwaggerTypeName(methodName);
            if (modelName != null) {
              final t = symbolMap.modelPropertyTypes[modelName]?[argName];
              if (t != null && symbolMap.enumValueRenames.containsKey(t)) {
                return t;
              }
            }
          }
          if (methodName == 'copyWith' || methodName == 'copyWithWrapped') {
            final targetType = _inferExpressionType(target);
            if (targetType != null) {
              final t = symbolMap.modelPropertyTypes[targetType]?[argName];
              if (t != null && symbolMap.enumValueRenames.containsKey(t)) {
                return t;
              }
            }
          }
          if (target is SimpleIdentifier) {
            final sig =
                callableSignatures['${target.name}.$methodName'] ??
                callableSignatures[methodName];
            if (sig != null && sig.named.containsKey(argName)) {
              return sig.named[argName];
            }
          } else {
            final targetType = _inferExpressionType(target);
            if (targetType != null) {
              final sig =
                  callableSignatures['$targetType.$methodName'] ??
                  callableSignatures[methodName];
              if (sig != null && sig.named.containsKey(argName)) {
                return sig.named[argName];
              }
            } else {
              final sig = callableSignatures[methodName];
              if (sig != null && sig.named.containsKey(argName)) {
                return sig.named[argName];
              }
            }
          }
        }
      }
    } else if (parent is ArgumentList) {
      var posIndex = 0;
      for (final arg in parent.arguments) {
        if (identical(arg, node)) break;
        if (arg is! NamedArgument) posIndex++;
      }
      final call = parent.parent;
      if (call is MethodInvocation) {
        final target = call.target;
        final methodName = call.methodName.name;
        if (target == null) {
          return callableSignatures[methodName]?.positional[posIndex];
        }
        if (target is SimpleIdentifier) {
          final sig =
              callableSignatures['${target.name}.$methodName'] ??
              callableSignatures[methodName];
          if (sig != null && sig.positional.containsKey(posIndex)) {
            return sig.positional[posIndex];
          }
        } else {
          final targetType = _inferExpressionType(target);
          final sig =
              (targetType != null
                  ? callableSignatures['$targetType.$methodName']
                  : null) ??
              callableSignatures[methodName];
          if (sig != null && sig.positional.containsKey(posIndex)) {
            return sig.positional[posIndex];
          }
        }
      } else if (call is InstanceCreationExpression) {
        final sig = callableSignatures[call.constructorName.type.name.lexeme];
        return sig?.positional[posIndex];
      }
    } else if (parent is BinaryExpression &&
        (parent.operator.lexeme == '==' || parent.operator.lexeme == '!=')) {
      final other = identical(parent.leftOperand, node)
          ? parent.rightOperand
          : parent.leftOperand;
      final t = _inferExpressionType(other);
      if (t != null && symbolMap.enumValueRenames.containsKey(t)) {
        return t;
      }
    } else if (parent is AssignmentExpression &&
        identical(parent.rightHandSide, node)) {
      final t = _inferExpressionType(parent.leftHandSide);
      if (t != null && symbolMap.enumValueRenames.containsKey(t)) {
        return t;
      }
    } else if (parent is VariableDeclaration &&
        identical(parent.initializer, node)) {
      final list = parent.parent;
      if (list is VariableDeclarationList) {
        final explicit = _resolveSwaggerTypeName(
          _extractTypeAnnotationName(list.type),
        );
        if (explicit != null && symbolMap.enumValueRenames.containsKey(explicit)) {
          return explicit;
        }
      }
    } else {
      // Check enclosing switch statement / expression
      AstNode? cur = parent;
      while (cur != null) {
        if (cur is SwitchStatement) {
          final t = _inferExpressionType(cur.expression);
          if (t != null && symbolMap.enumValueRenames.containsKey(t)) {
            return t;
          }
          break;
        }
        if (cur is SwitchExpression) {
          final t = _inferExpressionType(cur.expression);
          if (t != null && symbolMap.enumValueRenames.containsKey(t)) {
            return t;
          }
          break;
        }
        if (cur is FunctionBody || cur is ArgumentList) {
          break;
        }
        cur = cur.parent;
      }
    }
    return null;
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
      if (!_isLocalVariable(methodName) &&
          _isSymbolConfirmed(methodName, null)) {
        _rewriteModelNamedArgs(methodName, node.argumentList);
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
        if (_isSymbolConfirmed(methodName, targetName)) {
          _rewriteModelNamedArgs(methodName, node.argumentList);
        }
      } else if (methodName == 'copyWith' || methodName == 'copyWithWrapped') {
        final targetType = _inferExpressionType(target);
        if (targetType != null) {
          _rewriteModelNamedArgs(targetType, node.argumentList);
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
              final fromJsonArg = wrapperRef.userFromJsonArgExpr();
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
    } else if (methodName == 'copyWith' || methodName == 'copyWithWrapped') {
      final targetType = _inferExpressionType(target);
      if (targetType != null) {
        _rewriteModelNamedArgs(targetType, node.argumentList);
      }
    }

    if (!node.isNullAware &&
        node.operator?.lexeme == '.' &&
        target != null &&
        _isWidenedNullableAccess(target) &&
        !_isNullGuarded(target)) {
      _recordEdit(node.operator!.offset, node.operator!.length, '?.', '.');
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
