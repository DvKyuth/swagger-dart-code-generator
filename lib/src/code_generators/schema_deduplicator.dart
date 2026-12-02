import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request_items.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request_parameter.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_response.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_components.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_path.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';

/// Result of normalizing and deduplicating schemas on a [SwaggerRoot].
class SchemaNormalizationResult {
  const SchemaNormalizationResult({
    required this.root,
    required this.schemaAliases,
    required this.enumAliases,
    required this.warnings,
    this.widenedNullableFields = const {},
  });

  final SwaggerRoot root;
  final Map<String, String> schemaAliases;
  final Map<String, String> enumAliases;
  final List<String> warnings;
  final Map<String, Set<String>> widenedNullableFields;
}

/// Normalizes, deduplicates, and safely merges compatible schemas across
/// service prefixes without mutating the input [root].
SchemaNormalizationResult normalizeSchemas(
  SwaggerRoot root,
  GeneratorOptions options,
) {
  if (options.deduplicatePrefixes.isEmpty && options.schemaAliases.isEmpty) {
    return SchemaNormalizationResult(
      root: root,
      schemaAliases: const {},
      enumAliases: const {},
      warnings: const [],
    );
  }

  final hasComponentSchemas = root.components?.schemas.isNotEmpty == true;
  final allSchemas = <String, SwaggerSchema>{
    ...root.definitions,
    ...?root.components?.schemas,
  };
  if (allSchemas.isEmpty) {
    return SchemaNormalizationResult(
      root: root,
      schemaAliases: const {},
      enumAliases: const {},
      warnings: const [],
    );
  }

  final wrapperPatterns = options.genericWrappers
      .map((w) => RegExp(w.pattern))
      .toList();
  bool isWrapperSchema(String key) =>
      wrapperPatterns.any((r) => r.hasMatch(key));

  final sortedPrefixes = [...options.deduplicatePrefixes]
    ..sort((a, b) => b.length.compareTo(a.length));
  final explicitAliasRules = options.schemaAliases.entries
      .map((e) => (regex: RegExp(e.key), target: e.value))
      .toList();

  ({String baseName, bool isExplicit}) computeBaseName(String key) {
    if (isWrapperSchema(key)) {
      return (baseName: key, isExplicit: false);
    }
    for (final rule in explicitAliasRules) {
      final match = rule.regex.firstMatch(key);
      if (match != null) {
        var resolved = rule.target;
        for (var i = 0; i <= match.groupCount; i++) {
          resolved = resolved.replaceAll('\$$i', match.group(i) ?? '');
        }
        return (baseName: resolved, isExplicit: true);
      }
    }
    for (final prefix in sortedPrefixes) {
      if (key.startsWith(prefix) && key.length > prefix.length) {
        final nextCode = key.codeUnitAt(prefix.length);
        final isUpper = nextCode >= 65 && nextCode <= 90;
        if (isUpper && key.length - prefix.length >= 3) {
          return (baseName: key.substring(prefix.length), isExplicit: false);
        }
      }
    }
    return (baseName: key, isExplicit: false);
  }

  // Working state
  final activeSchemas = <String, SwaggerSchema>{
    for (final e in allSchemas.entries) e.key: _cloneSchema(e.value),
  };
  // Maps original key -> current canonical key
  final aliasMap = <String, String>{for (final k in allSchemas.keys) k: k};
  final widenedByKey = <String, Set<String>>{};
  final warnings = <String>[];

  String resolveAlias(String key) {
    var current = key;
    final seen = <String>{};
    while (aliasMap.containsKey(current) &&
        aliasMap[current] != current &&
        seen.add(current)) {
      current = aliasMap[current]!;
    }
    return current;
  }

  String pickCanonicalName(
    List<String> members,
    String baseName,
    bool hasExplicitRule,
    Set<String> reservedByOthers,
  ) {
    if (hasExplicitRule && !reservedByOthers.contains(baseName)) {
      return baseName;
    }
    if (members.contains(baseName)) {
      return baseName;
    }
    if (!reservedByOthers.contains(baseName)) {
      return baseName;
    }
    final sorted = [...members]..sort();
    return sorted.first;
  }

  void applyClusterCollapse(
    List<String> members,
    String canonical,
    SwaggerSchema canonicalSchema,
  ) {
    for (final m in members) {
      if (m != canonical) {
        activeSchemas.remove(m);
      }
    }
    activeSchemas[canonical] = canonicalSchema;
    final memberSet = members.toSet();
    for (final origKey in aliasMap.keys.toList()) {
      final resolved = resolveAlias(origKey);
      if (memberSet.contains(resolved)) {
        aliasMap[origKey] = canonical;
      }
    }
    aliasMap[canonical] = canonical;
  }

  // Fixed-point bottom-up deduplication and safe superset merging
  for (var pass = 0; pass < 12; pass++) {
    var changed = false;
    final orderedKeys = _topologicalBottomUpOrder(activeSchemas, resolveAlias);

    // Phase A: Exact structural sub-clustering within each baseName
    final exactGroups = <({String baseName, String sig}), List<String>>{};
    final explicitByKey = <String, bool>{};
    final baseByKey = <String, String>{};

    for (final key in orderedKeys) {
      if (isWrapperSchema(key)) {
        continue;
      }
      final info = computeBaseName(key);
      baseByKey[key] = info.baseName;
      explicitByKey[key] = info.isExplicit;
      final sig = _exactSignature(
        activeSchemas[key]!,
        resolveAlias,
        <String>{},
      );
      exactGroups
          .putIfAbsent((baseName: info.baseName, sig: sig), () => [])
          .add(key);
    }

    for (final entry in exactGroups.entries) {
      final members = entry.value;
      final baseName = entry.key.baseName;
      final isExplicit = members.any((m) => explicitByKey[m] == true);
      if (members.length == 1 && !(isExplicit && members.first != baseName)) {
        continue;
      }
      final memberSet = members.toSet();
      final reservedByOthers = activeSchemas.keys
          .where((k) => !memberSet.contains(k))
          .toSet();
      final canonical = pickCanonicalName(
        members,
        baseName,
        isExplicit,
        reservedByOthers,
      );
      if (members.length > 1 || canonical != members.first) {
        final template = activeSchemas[members.first]!;
        applyClusterCollapse(members, canonical, template);
        changed = true;
      }
    }

    // Phase B: Safe non-breaking superset merging (if enabled)
    if (options.mergeCompatibleModels) {
      final postExactOrder = _topologicalBottomUpOrder(
        activeSchemas,
        resolveAlias,
      );
      final objectGroups = <String, List<String>>{};
      for (final key in postExactOrder) {
        if (isWrapperSchema(key)) {
          continue;
        }
        final schema = activeSchemas[key];
        if (schema == null || !_isMergeableObject(schema)) {
          continue;
        }
        final info = computeBaseName(key);
        objectGroups.putIfAbsent(info.baseName, () => []).add(key);
      }

      for (final entry in objectGroups.entries) {
        final baseName = entry.key;
        final candidates = entry.value;
        if (candidates.length < 2) {
          continue;
        }

        // Sort largest property set first (preserving relative bottom-up stability)
        candidates.sort((a, b) {
          final lenCmp = (activeSchemas[b]?.properties.length ?? 0).compareTo(
            activeSchemas[a]?.properties.length ?? 0,
          );
          return lenCmp != 0 ? lenCmp : a.compareTo(b);
        });

        final mergedClusters =
            <
              ({
                List<String> members,
                SwaggerSchema schema,
                Set<String> widenedFields,
              })
            >[];

        for (final key in candidates) {
          final schema = activeSchemas[key]!;
          var mergedIntoExisting = false;

          for (var i = 0; i < mergedClusters.length; i++) {
            final cluster = mergedClusters[i];
            final combined = _tryMergeCompatibleObjects(
              cluster.schema,
              schema,
              resolveAlias: resolveAlias,
              minSharedFieldsRatio: options.minSharedFieldsRatio,
            );
            if (combined != null) {
              mergedClusters[i] = (
                members: [...cluster.members, key],
                schema: combined.schema,
                widenedFields: {
                  ...cluster.widenedFields,
                  ...combined.widenedFields,
                },
              );
              mergedIntoExisting = true;
              break;
            }
          }

          if (!mergedIntoExisting) {
            mergedClusters.add((
              members: [key],
              schema: schema,
              widenedFields: <String>{},
            ));
          }
        }

        for (final cluster in mergedClusters) {
          if (cluster.members.length < 2) {
            continue;
          }
          final memberSet = cluster.members.toSet();
          final reservedByOthers = activeSchemas.keys
              .where((k) => !memberSet.contains(k))
              .toSet();
          final hasExplicit = cluster.members.any(
            (m) => computeBaseName(m).isExplicit,
          );
          final canonical = pickCanonicalName(
            cluster.members,
            baseName,
            hasExplicit,
            reservedByOthers,
          );
          final combinedWidened = <String>{...cluster.widenedFields};
          for (final m in cluster.members) {
            final prev = widenedByKey.remove(m);
            if (prev != null) {
              combinedWidened.addAll(prev);
            }
          }
          if (combinedWidened.isNotEmpty) {
            widenedByKey[canonical] = combinedWidened;
          }
          applyClusterCollapse(cluster.members, canonical, cluster.schema);
          changed = true;
        }
      }
    }

    if (!changed) {
      break;
    }
  }

  // Build final alias maps (only changed entries)
  final finalSchemaAliases = <String, String>{};
  final finalEnumAliases = <String, String>{};
  for (final origKey in allSchemas.keys) {
    final canonical = resolveAlias(origKey);
    if (canonical != origKey) {
      final origSchema = allSchemas[origKey];
      if (origSchema != null && (origSchema.isEnum || origSchema.isListEnum)) {
        finalEnumAliases[origKey] = canonical;
      } else {
        finalSchemaAliases[origKey] = canonical;
      }
    }
  }

  if (finalSchemaAliases.isEmpty && finalEnumAliases.isEmpty) {
    return SchemaNormalizationResult(
      root: root,
      schemaAliases: const {},
      enumAliases: const {},
      warnings: warnings,
    );
  }

  final combinedAliases = <String, String>{
    ...finalSchemaAliases,
    ...finalEnumAliases,
  };

  final rewrittenRoot = _rewriteRoot(
    root: root,
    activeSchemas: activeSchemas,
    aliases: combinedAliases,
    hasComponentSchemas: hasComponentSchemas,
  );

  final finalWidened = <String, Set<String>>{};
  widenedByKey.forEach((key, fields) {
    final resolved = resolveAlias(key);
    finalWidened.putIfAbsent(resolved, () => <String>{}).addAll(fields);
  });

  return SchemaNormalizationResult(
    root: rewrittenRoot,
    schemaAliases: finalSchemaAliases,
    enumAliases: finalEnumAliases,
    warnings: warnings,
    widenedNullableFields: finalWidened,
  );
}

bool _isMergeableObject(SwaggerSchema schema) {
  return !schema.isEnum &&
      !schema.isListEnum &&
      schema.properties.isNotEmpty &&
      schema.allOf.isEmpty &&
      schema.oneOf.isEmpty &&
      schema.anyOf.isEmpty &&
      schema.ref.isEmpty;
}

({SwaggerSchema schema, Set<String> widenedFields})? _tryMergeCompatibleObjects(
  SwaggerSchema a,
  SwaggerSchema b, {
  required String Function(String) resolveAlias,
  required double minSharedFieldsRatio,
}) {
  final aKeys = a.properties.keys.toSet();
  final bKeys = b.properties.keys.toSet();
  final sharedKeys = aKeys.intersection(bKeys);
  if (sharedKeys.isEmpty) {
    return null;
  }
  final unionKeys = aKeys.union(bKeys);
  if (sharedKeys.length / unionKeys.length < minSharedFieldsRatio) {
    return null;
  }

  // Strict matched-field type & generic argument equality
  for (final k in sharedKeys) {
    final sigA = _baseTypeSignature(a.properties[k]!, resolveAlias, <String>{});
    final sigB = _baseTypeSignature(b.properties[k]!, resolveAlias, <String>{});
    if (sigA != sigB) {
      return null;
    }
  }

  final mergedProps = <String, SwaggerSchema>{};
  final mergedRequired = <String>[];
  final widenedFields = <String>{};
  final aRequired = a.required.toSet();
  final bRequired = b.required.toSet();

  for (final k in unionKeys) {
    final inA = a.properties[k];
    final inB = b.properties[k];
    if (inA != null && inB != null) {
      final aOptOrNull =
          !aRequired.contains(k) ||
          inA.isNullable == true ||
          inA.shouldBeNullable;
      final bOptOrNull =
          !bRequired.contains(k) ||
          inB.isNullable == true ||
          inB.shouldBeNullable;
      final cloned = _cloneSchema(inA);
      if (aOptOrNull || bOptOrNull) {
        cloned.isNullable = true;
        if (!aOptOrNull || !bOptOrNull) {
          widenedFields.add(k);
        }
      } else {
        mergedRequired.add(k);
      }
      mergedProps[k] = cloned;
    } else {
      final source = (inA ?? inB)!;
      final sourceReq = inA != null ? aRequired : bRequired;
      final wasNonNullReq =
          sourceReq.contains(k) &&
          source.isNullable != true &&
          !source.shouldBeNullable;
      if (wasNonNullReq) {
        widenedFields.add(k);
      }
      final extra = _cloneSchema(source);
      extra.isNullable = true;
      mergedProps[k] = extra;
    }
  }

  return (
    schema: SwaggerSchema(
      type: 'object',
      properties: mergedProps,
      required: mergedRequired,
      description: a.description.isNotEmpty ? a.description : b.description,
      title: a.title.isNotEmpty ? a.title : b.title,
      isNullable: (a.isNullable == true || b.isNullable == true) ? true : null,
      hasAdditionalProperties:
          a.hasAdditionalProperties || b.hasAdditionalProperties,
      additionalPropertiesSchema:
          a.additionalPropertiesSchema ?? b.additionalPropertiesSchema,
    ),
    widenedFields: widenedFields,
  );
}

List<String> _topologicalBottomUpOrder(
  Map<String, SwaggerSchema> schemas,
  String Function(String) resolveAlias,
) {
  final visited = <String>{};
  final result = <String>[];

  void dfs(String key) {
    if (!visited.add(key)) {
      return;
    }
    final schema = schemas[key];
    if (schema != null) {
      final deps = <String>{};
      _collectDirectRefs(schema, deps);
      for (final rawDep in deps) {
        final dep = resolveAlias(rawDep);
        if (schemas.containsKey(dep)) {
          dfs(dep);
        }
      }
    }
    result.add(key);
  }

  for (final key in schemas.keys) {
    dfs(key);
  }
  return result;
}

void _collectDirectRefs(SwaggerSchema? schema, Set<String> out) {
  if (schema == null) {
    return;
  }
  if (schema.ref.isNotEmpty) {
    out.add(schema.ref.getUnformattedRef());
  }
  if (schema.originalRef.isNotEmpty) {
    out.add(schema.originalRef.getUnformattedRef());
  }
  _collectDirectRefs(schema.schema, out);
  _collectDirectRefs(schema.items, out);
  _collectDirectRefs(schema.additionalPropertiesSchema, out);
  for (final p in schema.properties.values) {
    _collectDirectRefs(p, out);
  }
  for (final sub in schema.allOf) {
    _collectDirectRefs(sub, out);
  }
  for (final sub in schema.oneOf) {
    _collectDirectRefs(sub, out);
  }
  for (final sub in schema.anyOf) {
    _collectDirectRefs(sub, out);
  }
}

String _baseTypeSignature(
  SwaggerSchema schema,
  String Function(String) resolveAlias,
  Set<String> visiting,
) {
  final effective = schema.unwrappedNullableUnion ?? schema;
  if (effective.ref.isNotEmpty) {
    final target = resolveAlias(effective.ref.getUnformattedRef());
    return 'REF($target)';
  }
  if (effective.originalRef.isNotEmpty) {
    final target = resolveAlias(effective.originalRef.getUnformattedRef());
    return 'REF($target)';
  }
  if (effective.isEnum || effective.isListEnum) {
    return 'ENUM(${effective.type},${effective.enumValues.join('|')},${effective.enumNames?.join('|') ?? ''})';
  }
  if (effective.type == 'array') {
    final itemSig = effective.items != null
        ? _baseTypeSignature(effective.items!, resolveAlias, visiting)
        : 'dynamic';
    return 'LIST<$itemSig>';
  }
  if (effective.additionalPropertiesSchema != null &&
      effective.properties.isEmpty) {
    final valSig = _baseTypeSignature(
      effective.additionalPropertiesSchema!,
      resolveAlias,
      visiting,
    );
    return 'MAP<String,$valSig>';
  }
  if (effective.allOf.isNotEmpty) {
    return 'ALLOF(${effective.allOf.map((s) => _baseTypeSignature(s, resolveAlias, visiting)).join(',')})';
  }
  if (effective.oneOf.isNotEmpty) {
    return 'ONEOF(${effective.oneOf.map((s) => _baseTypeSignature(s, resolveAlias, visiting)).join(',')})';
  }
  if (effective.anyOf.isNotEmpty) {
    return 'ANYOF(${effective.anyOf.map((s) => _baseTypeSignature(s, resolveAlias, visiting)).join(',')})';
  }
  if (effective.properties.isNotEmpty) {
    final sortedKeys = effective.properties.keys.toList()..sort();
    final props = sortedKeys
        .map(
          (k) =>
              '$k:${_baseTypeSignature(effective.properties[k]!, resolveAlias, visiting)}',
        )
        .join(';');
    return 'INLINE_OBJ($props)';
  }
  return 'PRIM(${effective.type},${effective.format})';
}

String _exactSignature(
  SwaggerSchema schema,
  String Function(String) resolveAlias,
  Set<String> visiting,
) {
  if (schema.ref.isNotEmpty) {
    return 'REF(${resolveAlias(schema.ref.getUnformattedRef())},null=${schema.isNullable})';
  }
  if (schema.isEnum || schema.isListEnum) {
    return 'ENUM(${schema.type},${schema.enumValues.join('|')},${schema.enumNames?.join('|') ?? ''},null=${schema.isNullable})';
  }
  final buf = StringBuffer()
    ..write('T=${schema.type};F=${schema.format};N=${schema.isNullable};');
  if (schema.properties.isNotEmpty) {
    final keys = schema.properties.keys.toList()..sort();
    buf.write('P={');
    for (final k in keys) {
      final p = schema.properties[k]!;
      buf.write(
        '$k:${_exactSignature(p, resolveAlias, visiting)}:def=${p.defaultValue};',
      );
    }
    buf.write('};');
  }
  if (schema.required.isNotEmpty) {
    final req = [...schema.required]..sort();
    buf.write('R=${req.join(',')};');
  }
  if (schema.items != null) {
    buf.write('I=${_exactSignature(schema.items!, resolveAlias, visiting)};');
  }
  if (schema.additionalPropertiesSchema != null) {
    buf.write(
      'AP=${_exactSignature(schema.additionalPropertiesSchema!, resolveAlias, visiting)};',
    );
  }
  if (schema.allOf.isNotEmpty) {
    buf.write(
      'ALL=${schema.allOf.map((s) => _exactSignature(s, resolveAlias, visiting)).join('&')};',
    );
  }
  if (schema.oneOf.isNotEmpty) {
    buf.write(
      'ONE=${schema.oneOf.map((s) => _exactSignature(s, resolveAlias, visiting)).join('|')};',
    );
  }
  if (schema.anyOf.isNotEmpty) {
    buf.write(
      'ANY=${schema.anyOf.map((s) => _exactSignature(s, resolveAlias, visiting)).join('|')};',
    );
  }
  return buf.toString();
}

String _rewriteRefString(String ref, Map<String, String> aliases) {
  if (ref.isEmpty) {
    return ref;
  }
  final key = ref.getUnformattedRef();
  final target = aliases[key];
  if (target == null || target == key) {
    return ref;
  }
  if (ref.startsWith('#/components/schemas/')) {
    return '#/components/schemas/$target';
  }
  if (ref.startsWith('#/definitions/')) {
    return '#/definitions/$target';
  }
  return target;
}

SwaggerSchema _cloneSchema(
  SwaggerSchema schema, [
  Map<String, String> aliases = const {},
]) {
  return SwaggerSchema(
    type: schema.type.isNotEmpty
        ? schema.type
        : (schema.isNullable == true ? '' : ''),
    originalRef: _rewriteRefString(schema.originalRef, aliases),
    enumValuesObj: [...schema.enumValuesObj],
    properties: schema.properties.map(
      (k, v) => MapEntry(k, _cloneSchema(v, aliases)),
    ),
    items: schema.items != null ? _cloneSchema(schema.items!, aliases) : null,
    ref: _rewriteRefString(schema.ref, aliases),
    defaultValue: schema.defaultValue,
    format: schema.format,
    schema: schema.schema != null
        ? _cloneSchema(schema.schema!, aliases)
        : null,
    oneOf: schema.oneOf.map((s) => _cloneSchema(s, aliases)).toList(),
    anyOf: schema.anyOf.map((s) => _cloneSchema(s, aliases)).toList(),
    allOf: schema.allOf.map((s) => _cloneSchema(s, aliases)).toList(),
    required: [...schema.required],
    description: schema.description,
    enumNames: schema.enumNames != null ? [...schema.enumNames!] : null,
    isNullable: schema.isNullable,
    hasAdditionalProperties: schema.hasAdditionalProperties,
    additionalPropertiesSchema: schema.additionalPropertiesSchema != null
        ? _cloneSchema(schema.additionalPropertiesSchema!, aliases)
        : null,
    msEnum: schema.msEnum,
    title: schema.title,
    readOnly: schema.readOnly,
    writeOnly: schema.writeOnly,
    deprecated: schema.deprecated,
    contentMediaType: schema.contentMediaType,
    contentEncoding: schema.contentEncoding,
  );
}

SwaggerRequestParameter _cloneParameter(
  SwaggerRequestParameter param,
  Map<String, String> aliases,
) {
  return SwaggerRequestParameter(
    inParameter: param.inParameter,
    name: param.name,
    description: param.description,
    isRequired: param.isRequired,
    type: param.type,
    item: param.item,
    collectionFormat: param.collectionFormat,
    items: param.items != null
        ? SwaggerRequestItems(
            type: param.items!.type,
            enumValues: [...param.items!.enumValues],
            ref: _rewriteRefString(param.items!.ref, aliases),
          )
        : null,
    schema: param.schema != null ? _cloneSchema(param.schema!, aliases) : null,
    ref: param.ref,
    key: param.key,
    enumValuesObj: [...param.enumValuesObj],
    format: param.format,
  );
}

RequestContent _cloneRequestContent(
  RequestContent content,
  Map<String, String> aliases,
) {
  return RequestContent(
    isMultipart: content.isMultipart,
    isUrlencoded: content.isUrlencoded,
    isBinary: content.isBinary,
    mediaType: content.mediaType,
    schema: content.schema != null
        ? _cloneSchema(content.schema!, aliases)
        : null,
    encoding: content.encoding,
  );
}

RequestBody _cloneRequestBody(RequestBody body, Map<String, String> aliases) {
  return RequestBody(
    content: body.content != null
        ? _cloneRequestContent(body.content!, aliases)
        : null,
    ref: body.ref,
    isRequired: body.isRequired,
    additionalContents: body.additionalContents
        .map((c) => _cloneRequestContent(c, aliases))
        .toList(),
  );
}

SwaggerResponse _cloneResponse(
  SwaggerResponse resp,
  Map<String, String> aliases,
) {
  return SwaggerResponse(
    description: resp.description,
    type: resp.type,
    schema: resp.schema != null ? _cloneSchema(resp.schema!, aliases) : null,
    enumValue: [...resp.enumValue],
    content: resp.content != null
        ? Content(
            items: resp.content!.items != null
                ? _cloneSchema(resp.content!.items!, aliases)
                : null,
            ref: _rewriteRefString(resp.content!.ref, aliases),
            responseType: resp.content!.responseType,
            type: resp.content!.type,
            schema: resp.content!.schema != null
                ? _cloneSchema(resp.content!.schema!, aliases)
                : null,
          )
        : null,
    ref: resp.ref,
  );
}

SwaggerRoot _rewriteRoot({
  required SwaggerRoot root,
  required Map<String, SwaggerSchema> activeSchemas,
  required Map<String, String> aliases,
  required bool hasComponentSchemas,
}) {
  final rewrittenActive = activeSchemas.map(
    (k, v) => MapEntry(k, _cloneSchema(v, aliases)),
  );

  final newDefinitions = <String, SwaggerSchema>{};
  final newComponentSchemas = <String, SwaggerSchema>{};

  if (hasComponentSchemas) {
    newComponentSchemas.addAll(rewrittenActive);
  } else {
    newDefinitions.addAll(rewrittenActive);
  }

  final oldComponents = root.components;
  final newComponents = oldComponents == null
      ? null
      : SwaggerComponents(
          parameters: oldComponents.parameters.map(
            (k, v) => MapEntry(k, _cloneParameter(v, aliases)),
          ),
          schemas: newComponentSchemas,
          responses: oldComponents.responses.map(
            (k, v) => MapEntry(k, _cloneSchema(v, aliases)),
          ),
          requestBodies: oldComponents.requestBodies.map(
            (k, v) => MapEntry(k, _cloneSchema(v, aliases)),
          ),
          requestBodyDefinitions: oldComponents.requestBodyDefinitions.map(
            (k, v) => MapEntry(k, _cloneRequestBody(v, aliases)),
          ),
        );

  final newPaths = root.paths.map(
    (pathKey, path) => MapEntry(
      pathKey,
      SwaggerPath(
        parameters: path.parameters
            .map((p) => _cloneParameter(p, aliases))
            .toList(),
        requests: path.requests.map(
          (reqKey, req) => MapEntry(
            reqKey,
            SwaggerRequest(
              summary: req.summary,
              description: req.description,
              operationId: req.operationId,
              consumes: req.consumes,
              responses: req.responses.map(
                (rk, rv) => MapEntry(rk, _cloneResponse(rv, aliases)),
              ),
              parameters: req.parameters
                  .map((p) => _cloneParameter(p, aliases))
                  .toList(),
              requestBody: req.requestBody != null
                  ? _cloneRequestBody(req.requestBody!, aliases)
                  : null,
              deprecated: req.deprecated,
              security: req.security,
            ),
          ),
        ),
      ),
    ),
  );

  return SwaggerRoot(
    openapiVersion: root.openapiVersion,
    basePath: root.basePath,
    components: newComponents,
    info: root.info,
    host: root.host,
    paths: newPaths,
    tags: root.tags,
    schemes: root.schemes,
    consumes: root.consumes,
    parameters: root.parameters.map(
      (k, v) => MapEntry(k, _cloneParameter(v, aliases)),
    ),
    definitions: newDefinitions,
    securityDefinitions: root.securityDefinitions,
    servers: root.servers,
  );
}
