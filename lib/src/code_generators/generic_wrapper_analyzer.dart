import 'package:recase/recase.dart';
import 'package:swagger_dart_code_generator/src/code_generators/constants.dart';
import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';

/// Represents a generic type argument inside a collapsed wrapper class.
sealed class GenericArgSpec {
  const GenericArgSpec();

  String toDartType({String? importPrefix, bool useEnumPrefix = true});

  /// Returns a Dart expression that decodes a JSON value into this type.
  /// If [paramName] is provided, returns the inline body expression; otherwise
  /// returns a closure `(v) => ...`.
  String fromJsonExpr([String? paramName]);

  /// Returns a Dart expression suitable for user-space code (without `$jsonDecoder`)
  /// that decodes a JSON value into this type.
  String userFromJsonExpr([String? paramName, String? importPrefix]);

  void collectInnerRegistrations(List<String> outLines, Set<String> seen);
}

class PrimitiveGenericArg extends GenericArgSpec {
  const PrimitiveGenericArg(this.dartType);

  final String dartType;

  @override
  String toDartType({String? importPrefix, bool useEnumPrefix = true}) =>
      dartType;

  @override
  String fromJsonExpr([String? paramName]) {
    final v = paramName ?? 'v';
    final body = switch (dartType) {
      'bool' => '$v as bool',
      'String' => '$v as String',
      'int' => '($v as num).toInt()',
      'double' => '($v as num).toDouble()',
      'num' => '$v as num',
      'DateTime' => 'DateTime.parse($v as String)',
      'Map<String, dynamic>' => '$v as Map<String, dynamic>',
      'Object' => '$v as Object',
      _ => v,
    };
    return paramName != null ? body : '(v) => $body';
  }

  @override
  String userFromJsonExpr([String? paramName, String? importPrefix]) =>
      fromJsonExpr(paramName);

  @override
  void collectInnerRegistrations(List<String> outLines, Set<String> seen) {}
}

class ModelGenericArg extends GenericArgSpec {
  const ModelGenericArg(this.className);

  final String className;

  @override
  String toDartType({String? importPrefix, bool useEnumPrefix = true}) =>
      importPrefix != null ? '$importPrefix.$className' : className;

  @override
  String fromJsonExpr([String? paramName]) {
    final v = paramName ?? 'v';
    final body = '\$jsonDecoder.decode<$className>($v) as $className';
    return paramName != null ? body : '(v) => $body';
  }

  @override
  String userFromJsonExpr([String? paramName, String? importPrefix]) {
    final v = paramName ?? 'v';
    final qualified = toDartType(importPrefix: importPrefix);
    final body = '$qualified.fromJson($v as Map<String, dynamic>)';
    return paramName != null ? body : '(v) => $body';
  }

  @override
  void collectInnerRegistrations(List<String> outLines, Set<String> seen) {
    if (seen.add('model:$className')) {
      outLines.add(
        'generatedMapping.putIfAbsent($className, () => $className.fromJsonFactory);',
      );
    }
  }
}

class EnumGenericArg extends GenericArgSpec {
  const EnumGenericArg(this.enumName);

  final String enumName;

  @override
  String toDartType({String? importPrefix, bool useEnumPrefix = true}) {
    if (importPrefix != null) {
      return '$importPrefix.$enumName';
    }
    return useEnumPrefix ? 'enums.$enumName' : enumName;
  }

  @override
  String fromJsonExpr([String? paramName]) {
    final v = paramName ?? 'v';
    final fnName = '${enumName.camelCase}FromJson';
    final body = '$fnName($v)';
    return paramName != null ? body : '(v) => $body';
  }

  @override
  String userFromJsonExpr([String? paramName, String? importPrefix]) {
    final v = paramName ?? 'v';
    final fnName = '${enumName.camelCase}FromJson';
    final qualifiedFn = importPrefix != null ? '$importPrefix.$fnName' : fnName;
    final body = '$qualifiedFn($v)';
    return paramName != null ? body : '(v) => $body';
  }

  @override
  void collectInnerRegistrations(List<String> outLines, Set<String> seen) {}
}

class ListGenericArg extends GenericArgSpec {
  const ListGenericArg(this.item);

  final GenericArgSpec item;

  @override
  String toDartType({String? importPrefix, bool useEnumPrefix = true}) =>
      'List<${item.toDartType(importPrefix: importPrefix, useEnumPrefix: useEnumPrefix)}>';

  @override
  String fromJsonExpr([String? paramName]) {
    final v = paramName ?? 'v';
    final itemExpr = item.fromJsonExpr('e');
    final body = '($v as List<dynamic>).map((e) => $itemExpr).toList()';
    return paramName != null ? body : '(v) => $body';
  }

  @override
  String userFromJsonExpr([String? paramName, String? importPrefix]) {
    final v = paramName ?? 'v';
    final itemExpr = item.userFromJsonExpr('e', importPrefix);
    final body = '($v as List<dynamic>).map((e) => $itemExpr).toList()';
    return paramName != null ? body : '(v) => $body';
  }

  @override
  void collectInnerRegistrations(List<String> outLines, Set<String> seen) {
    item.collectInnerRegistrations(outLines, seen);
  }
}

class NestedWrapperGenericArg extends GenericArgSpec {
  const NestedWrapperGenericArg(this.wrapper);

  final GenericTypeRef wrapper;

  @override
  String toDartType({String? importPrefix, bool useEnumPrefix = true}) =>
      wrapper.toDartType(
        importPrefix: importPrefix,
        useEnumPrefix: useEnumPrefix,
      );

  @override
  String fromJsonExpr([String? paramName]) {
    final v = paramName ?? 'v';
    final dartType = wrapper.toDartType();
    final body = '\$jsonDecoder.decode<$dartType>($v) as $dartType';
    return paramName != null ? body : '(v) => $body';
  }

  @override
  String userFromJsonExpr([String? paramName, String? importPrefix]) {
    final v = paramName ?? 'v';
    final dartType = wrapper.toDartType(
      importPrefix: importPrefix,
      useEnumPrefix: false,
    );
    final innerFromJson = wrapper.userFromJsonArgExpr(
      importPrefix: importPrefix,
    );
    final body = '$dartType.fromJson($v as Map<String, dynamic>, $innerFromJson)';
    return paramName != null ? body : '(v) => $body';
  }

  @override
  void collectInnerRegistrations(List<String> outLines, Set<String> seen) {
    wrapper.collectRegistrations(outLines, seen);
  }
}

/// Represents a concrete instantiation of a collapsed generic wrapper class,
/// such as `ResponseOf<IPaginateOf<DriverOrderDto>>`.
class GenericTypeRef {
  const GenericTypeRef({
    required this.wrapperName,
    required this.isList,
    required this.arg,
    this.isArgNullable = false,
  });

  final String wrapperName;
  final bool isList;
  final GenericArgSpec arg;
  final bool isArgNullable;

  String toDartType({String? importPrefix, bool useEnumPrefix = true}) {
    final inner = arg.toDartType(
      importPrefix: importPrefix,
      useEnumPrefix: useEnumPrefix,
    );
    final qualifiedArg =
        isArgNullable && !inner.endsWith('?') && inner != 'dynamic'
        ? '$inner?'
        : inner;
    final qualifiedWrapper = importPrefix != null
        ? '$importPrefix.$wrapperName'
        : wrapperName;
    return '$qualifiedWrapper<$qualifiedArg>';
  }

  String fromJsonArgExpr() {
    if (!isArgNullable) {
      return arg.fromJsonExpr();
    }
    return '(v) => v == null ? null : ${arg.fromJsonExpr('v')}';
  }

  String userFromJsonArgExpr({String? importPrefix}) {
    if (!isArgNullable) {
      return arg.userFromJsonExpr(null, importPrefix);
    }
    return '(v) => v == null ? null : ${arg.userFromJsonExpr('v', importPrefix)}';
  }

  void collectRegistrations(List<String> outLines, Set<String> seen) {
    arg.collectInnerRegistrations(outLines, seen);
    final fullType = toDartType();
    if (seen.add('wrapper:$fullType')) {
      outLines.add(
        'generatedMapping.putIfAbsent($fullType, () => (json) => $fullType.fromJson(json, ${fromJsonArgExpr()}));',
      );
    }
  }
}

/// Template metadata for generating one generic wrapper class `<Name><T>`.
class GenericWrapperTemplate {
  const GenericWrapperTemplate({
    required this.config,
    required this.outerSchema,
    required this.isGenericFieldNullable,
    required this.collapsedSchemaKeys,
  });

  final GenericWrapperConfig config;
  final SwaggerSchema outerSchema;
  final bool isGenericFieldNullable;
  final Set<String> collapsedSchemaKeys;
}

/// Complete result of generic wrapper analysis for a [SwaggerRoot].
class GenericWrapperAnalysis {
  const GenericWrapperAnalysis({
    required this.templates,
    required this.schemaToGenericType,
    required this.validatedNameToGenericType,
    required this.warnings,
  });

  static const empty = GenericWrapperAnalysis(
    templates: {},
    schemaToGenericType: {},
    validatedNameToGenericType: {},
    warnings: [],
  );

  final Map<String, GenericWrapperTemplate> templates;
  final Map<String, GenericTypeRef> schemaToGenericType;
  final Map<String, GenericTypeRef> validatedNameToGenericType;
  final List<String> warnings;

  bool get isEmpty => schemaToGenericType.isEmpty;
}

/// Analyzes [root] for schemas matching [options.genericWrappers] and produces
/// reusable generic wrapper templates plus concrete-to-generic type mappings.
GenericWrapperAnalysis analyzeGenericWrappers({
  required SwaggerRoot root,
  required GeneratorOptions options,
  required String Function(String) getValidatedClassName,
  required Set<String> enumNames,
  Set<String>? reachableSchemaKeys,
}) {
  if (options.genericWrappers.isEmpty) {
    return GenericWrapperAnalysis.empty;
  }

  final allSchemas = <String, SwaggerSchema>{
    ...root.definitions,
    ...?root.components?.schemas,
  };
  if (reachableSchemaKeys != null) {
    allSchemas.removeWhere((key, _) => !reachableSchemaKeys.contains(key));
  }
  if (allSchemas.isEmpty) {
    return GenericWrapperAnalysis.empty;
  }

  final warnings = <String>[];
  final matchedByWrapper =
      <String, ({GenericWrapperConfig config, List<String> keys})>{};

  for (final config in options.genericWrappers) {
    final regex = RegExp(config.pattern);
    final keys = <String>[];
    for (final entry in allSchemas.entries) {
      if (regex.hasMatch(entry.key) &&
          entry.value.properties.containsKey(config.genericField)) {
        keys.add(entry.key);
      }
    }
    if (keys.isEmpty) {
      continue;
    }

    // Group by outer envelope shape (all properties except genericField)
    final outerGroups = <String, List<String>>{};
    for (final k in keys) {
      final outerSig = _outerEnvelopeSignature(
        allSchemas[k]!,
        config.genericField,
      );
      outerGroups.putIfAbsent(outerSig, () => []).add(k);
    }

    // Keep the dominant outer group; warn and skip any divergent schemas
    final sortedGroups = outerGroups.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));
    final dominantKeys = sortedGroups.first.value;
    if (sortedGroups.length > 1) {
      final skipped = sortedGroups.skip(1).expand((e) => e.value).toList();
      warnings.add(
        'Generic wrapper ${config.name}: kept ${skipped.length} divergent '
        'schema(s) concrete (${skipped.take(5).join(', ')})',
      );
    }

    matchedByWrapper[config.name] = (config: config, keys: dominantKeys);
  }

  if (matchedByWrapper.isEmpty) {
    return GenericWrapperAnalysis.empty;
  }

  final keyToWrapperName = <String, String>{};
  for (final entry in matchedByWrapper.entries) {
    for (final k in entry.value.keys) {
      keyToWrapperName[k] = entry.key;
    }
  }

  final templates = <String, GenericWrapperTemplate>{};
  for (final entry in matchedByWrapper.entries) {
    final config = entry.value.config;
    final keys = entry.value.keys;
    final templateSource = allSchemas[keys.first]!;

    var hasNullable = false;
    var hasNonNullable = false;
    for (final k in keys) {
      final s = allSchemas[k]!;
      final prop = s.properties[config.genericField];
      final isReq = s.required.contains(config.genericField);
      if (!isReq ||
          prop?.isNullable == true ||
          prop?.shouldBeNullable == true) {
        hasNullable = true;
      } else {
        hasNonNullable = true;
      }
    }
    final isGenericNullable = config.isList
        ? hasNullable
        : (hasNullable && !hasNonNullable);

    // Build outer schema without genericField
    final outerProps = <String, SwaggerSchema>{...templateSource.properties}
      ..remove(config.genericField);
    final outerRequired = templateSource.required
        .where((r) => r != config.genericField)
        .toList();

    final outerSchema = SwaggerSchema(
      type: 'object',
      properties: outerProps,
      required: outerRequired,
      description: templateSource.description,
      title: templateSource.title,
    );

    templates[config.name] = GenericWrapperTemplate(
      config: config,
      outerSchema: outerSchema,
      isGenericFieldNullable: isGenericNullable,
      collapsedSchemaKeys: keys.toSet(),
    );
  }

  final schemaToGenericType = <String, GenericTypeRef>{};
  final validatedNameToGenericType = <String, GenericTypeRef>{};
  final visiting = <String>{};

  late GenericTypeRef? Function(String key) resolveWrapper;

  GenericArgSpec resolveArg(SwaggerSchema propSchema) {
    var effective = propSchema.unwrappedNullableUnion ?? propSchema;
    if (!effective.hasRef &&
        effective.allOf.length == 1 &&
        effective.allOf.first.hasRef) {
      effective = effective.allOf.first;
    }
    if (effective.hasRef) {
      final targetKey = effective.ref.getUnformattedRef();
      final nestedWrapper = resolveWrapper(targetKey);
      if (nestedWrapper != null) {
        return NestedWrapperGenericArg(nestedWrapper);
      }
      final validated = getValidatedClassName(targetKey);
      if (enumNames.contains(validated)) {
        return EnumGenericArg(validated);
      }
      final targetSchema = allSchemas[targetKey];
      if (targetSchema != null &&
          (targetSchema.isEnum || targetSchema.isListEnum)) {
        return EnumGenericArg(validated);
      }
      return ModelGenericArg('$validated${options.modelPostfix}');
    }
    if (effective.type == 'array' && effective.items != null) {
      return ListGenericArg(resolveArg(effective.items!));
    }
    if (effective.type == kObject &&
        effective.properties.isEmpty &&
        effective.hasAdditionalProperties) {
      return const PrimitiveGenericArg('Map<String, dynamic>');
    }
    final mapped = _mapPrimitiveType(effective.type, effective.format, options);
    return PrimitiveGenericArg(mapped);
  }

  resolveWrapper = (String key) {
    final cached = schemaToGenericType[key];
    if (cached != null) {
      return cached;
    }
    final wrapperName = keyToWrapperName[key];
    if (wrapperName == null || !visiting.add(key)) {
      return null;
    }
    final template = templates[wrapperName]!;
    final schema = allSchemas[key]!;
    final fieldProp = schema.properties[template.config.genericField]!;

    final GenericArgSpec arg;
    if (template.config.isList) {
      var effective = fieldProp.unwrappedNullableUnion ?? fieldProp;
      if (!effective.hasRef &&
          effective.allOf.length == 1 &&
          effective.allOf.first.hasRef) {
        effective = effective.allOf.first;
      }
      final itemSchema = effective.items;
      arg = itemSchema != null
          ? resolveArg(itemSchema)
          : const PrimitiveGenericArg('dynamic');
    } else {
      arg = resolveArg(fieldProp);
    }

    visiting.remove(key);
    final isFieldNullable = !template.config.isList &&
        !template.isGenericFieldNullable &&
        (!schema.required.contains(template.config.genericField) ||
            fieldProp.isNullable == true ||
            fieldProp.shouldBeNullable == true);
    final ref = GenericTypeRef(
      wrapperName: wrapperName,
      isList: template.config.isList,
      arg: arg,
      isArgNullable: isFieldNullable,
    );
    schemaToGenericType[key] = ref;
    validatedNameToGenericType[getValidatedClassName(key)] = ref;
    return ref;
  };

  for (final k in keyToWrapperName.keys) {
    resolveWrapper(k);
  }

  return GenericWrapperAnalysis(
    templates: templates,
    schemaToGenericType: schemaToGenericType,
    validatedNameToGenericType: validatedNameToGenericType,
    warnings: warnings,
  );
}

GenericTypeRef? resolveWrapperOrNull(
  String name,
  GenericWrapperAnalysis? analysis,
) {
  if (analysis == null || analysis.isEmpty) {
    return null;
  }
  return analysis.schemaToGenericType[name] ??
      analysis.validatedNameToGenericType[name];
}

String _outerEnvelopeSignature(SwaggerSchema schema, String genericField) {
  final keys = schema.properties.keys.where((k) => k != genericField).toList()
    ..sort();
  final req = schema.required.where((r) => r != genericField).toList()..sort();
  final parts = keys
      .map((k) {
        final p = schema.properties[k]!;
        return '$k:${p.type}:${p.format}:${p.ref.getUnformattedRef()}:${p.items?.ref.getUnformattedRef() ?? p.items?.type ?? ''}:${p.isNullable}';
      })
      .join(';');
  return 'P=[$parts];R=[${req.join(',')}]';
}

String _mapPrimitiveType(String type, String format, GeneratorOptions options) {
  if (type == kString) {
    final scalar = options.scalars[format];
    if (scalar != null) {
      return scalar.type;
    }
    if (format == kDateTimeFormat || format == 'date') {
      return kDateTimeType;
    }
    return 'String';
  }
  if (type == kInteger) {
    return 'int';
  }
  if (type == 'number') {
    return 'double';
  }
  if (type == 'boolean') {
    return 'bool';
  }
  if (type == kObject) {
    return 'Map<String, dynamic>';
  }
  return 'Object';
}
