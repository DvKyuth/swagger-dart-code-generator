import 'package:collection/collection.dart';
import 'package:recase/recase.dart';
import 'package:swagger_dart_code_generator/src/code_generators/constants.dart';
import 'package:swagger_dart_code_generator/src/code_generators/enum_model.dart';
import 'package:swagger_dart_code_generator/src/code_generators/generic_wrapper_analyzer.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_generator_base.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_requests_generator.dart';
import 'package:swagger_dart_code_generator/src/exception_words.dart';
import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';

abstract class SwaggerModelsGenerator extends SwaggerGeneratorBase {
  final GeneratorOptions _options;

  @override
  GeneratorOptions get options => _options;

  SwaggerModelsGenerator(this._options);

  GenericWrapperAnalysis? _cachedGenericWrappers;

  static final RegExp _generatedFieldRegex = RegExp(
    r'(?:^|\s)final\s+([^;\n]+?)\s+([^\s;]+);',
    multiLine: true,
  );
  static final RegExp _nonWordOrUnderscoreRegex = RegExp(r'\W+|\_');
  static final RegExp _startsWithDigitRegex = RegExp(r'^[0-9]');

  String generate({
    required SwaggerRoot root,
    required String fileName,
    required List<EnumModel> allEnums,
    GenericWrapperAnalysis? genericWrappers,
    Map<String, String> dedupTypedefs = const {},
  });

  List<String> getAllListEnumNames(SwaggerRoot root);

  String generateModelClassContent(
    SwaggerRoot root,
    String className,
    SwaggerSchema schema,
    Map<String, SwaggerSchema> schemas,
    List<DefaultValueMap> defaultValues,
    List<String> classesWithNullableLists,
    List<String> allEnumNames,
    List<String> allEnumListNames,
    Map<String, SwaggerSchema> allClasses,
    String fileName, {
    Map<String, String>? basicTypesMap,
    Set<String>? allEnumNamesSet,
  }) {
    final validatedClassName = getValidatedClassName(className);
    if (isModelOverridden(fileName, validatedClassName)) {
      return '';
    }

    if (schema.isEnum || schema.isListEnum) {
      return '';
    }

    final resolvedBasicTypes =
        basicTypesMap ?? generateBasicTypesMapFromSchemas(root);
    final enumNamesSet = allEnumNamesSet ?? allEnumNames.toSet();

    if (schema.ref.isNotEmpty) {
      final targetName = schema.ref.getUnformattedRef();
      final targetValidated = getValidatedClassName(targetName);
      final targetType =
          resolvedBasicTypes[targetName] ??
          (enumNamesSet.contains(targetValidated)
              ? 'enums.$targetValidated'
              : '$targetValidated${options.modelPostfix}');
      if (targetType == validatedClassName) {
        return '';
      }
      return 'typedef $validatedClassName = $targetType;';
    }

    if (kBasicSwaggerTypesSet.contains(schema.type.toLowerCase())) {
      return '';
    }

    if (schema.type == kObject &&
        schema.properties.isEmpty &&
        schema.allOf.isEmpty &&
        schema.hasAdditionalProperties) {
      final mapType = _resolveAdditionalPropertiesMapType(
        schema.additionalPropertiesSchema,
        enumNamesSet,
        resolvedBasicTypes,
        allClasses,
      );
      return 'typedef $validatedClassName = $mapType;';
    }

    if (schema.anyOf.isNotEmpty) {
      if (schema.type == kObject) {
        return 'typedef $validatedClassName = $kMapStringDynamic;';
      } else {
        return 'typedef $validatedClassName = Object;';
      }
    }

    if (schema.type == 'array') {
      final items = schema.items;

      if (items != null) {
        if (items.hasRef) {
          final ref = items.ref;
          final rawRef = ref.getUnformattedRef();
          final itemSchema =
              allClasses[rawRef] ?? allClasses[getValidatedClassName(rawRef)];

          if (itemSchema != null && kBasicTypesSet.contains(itemSchema.type)) {
            return 'typedef $validatedClassName = List<${kBasicTypesMap[itemSchema.type]}>;';
          }

          final itemType = getValidatedClassName(rawRef);
          return 'typedef $validatedClassName = List<$itemType>;';
        }

        final itemsType = items.type;

        if (kBasicTypesSet.contains(itemsType)) {
          return 'typedef $validatedClassName = List<${kBasicTypesMap[itemsType]}>;';
        }

        if (itemsType != kObject && items.properties.isEmpty) {
          return 'typedef $validatedClassName = List<Object>;';
        }

        final itemClassName = '$validatedClassName\$Item';

        if (isModelOverridden(fileName, itemClassName)) {
          return '';
        }

        final resultClass = generateModelClassString(
          root,
          itemClassName,
          items,
          schemas,
          defaultValues,
          classesWithNullableLists,
          allEnumNames,
          allEnumListNames,
          allClasses,
          basicTypesMap: resolvedBasicTypes,
          allEnumNamesSet: enumNamesSet,
        );

        return 'typedef $validatedClassName = List<$itemClassName>; $resultClass';
      }

      return 'typedef $validatedClassName = List<Object>;';
    }

    return generateModelClassString(
      root,
      className,
      schema,
      schemas,
      defaultValues,
      classesWithNullableLists,
      allEnumNames,
      allEnumListNames,
      allClasses,
      basicTypesMap: resolvedBasicTypes,
      allEnumNamesSet: enumNamesSet,
    );
  }

  Map<String, SwaggerSchema> getClassesFromInnerClasses(
    Map<String, SwaggerSchema> classes,
  ) {
    final result = <String, SwaggerSchema>{};

    classes.forEach((classKey, schema) {
      final properties = <String, SwaggerSchema>{
        ...schema.properties,
        ...?schema.items?.properties,
      };

      for (final element in schema.allOf) {
        properties.addAll(element.properties);

        if (element.ref.isNotEmpty) {
          final rawRef = element.ref.getUnformattedRef();
          final neededClass =
              classes[rawRef] ?? classes[getValidatedClassName(rawRef)];
          properties.addAll(neededClass?.properties ?? {});
        }
      }

      final shouldUseItemsProperties =
          schema.items?.properties.isNotEmpty == true;
      final validatedClassKey = getValidatedClassName(classKey);

      properties.forEach((propertyKey, rawPropSchema) {
        final propSchema =
            rawPropSchema.unwrappedNullableUnion ?? rawPropSchema;
        final itemPart = shouldUseItemsProperties ? '\$Item\$' : '\$';

        final innerClassName = getValidatedClassName(
          '$validatedClassKey$itemPart${getValidatedClassName(propertyKey)}',
        );

        if (propSchema.properties.isNotEmpty) {
          result[innerClassName] = propSchema;
        }

        final items = propSchema.items;

        if (items != null && items.properties.isNotEmpty) {
          result['$innerClassName\$Item'] = items;
        }
      });

      if (schema.items != null) {
        result.addAll(
          getClassesFromInnerClasses({
            '$validatedClassKey\$item': schema.items!,
          }),
        );
      }
    });

    if (result.isNotEmpty) {
      result.addAll(getClassesFromInnerClasses(result));
    }

    return result;
  }

  Map<String, SwaggerSchema> getClassesFromResponses(SwaggerRoot root) {
    final results = <String, SwaggerSchema>{};
    Map<String, SwaggerSchema>? cachedRootSchemas;

    root.paths.forEach((key, path) {
      if (!isPathIncluded(key)) {
        return;
      }

      path.requests.forEach((operation, request) {
        if (!supportedRequestTypesSet.contains(operation.toLowerCase())) {
          return;
        }

        final succeedResponses = SwaggerRequestsGenerator.getSucceedResponses(
          responses: request.responses,
        );
        if (succeedResponses.isEmpty) {
          return;
        }

        final neededResponse = succeedResponses.first;
        final neededSchema =
            neededResponse.schema ?? neededResponse.content?.schema;

        if (neededSchema != null &&
            neededSchema.type == kObject &&
            neededSchema.properties.isNotEmpty) {
          final pathText = key.split('/').map((e) => e.pascalCase).join();
          final requestText = operation.pascalCase;

          results['$pathText$requestText\$Response'] = neededSchema;
        } else if (neededSchema != null &&
            neededSchema.title.isNotEmpty &&
            neededSchema.allOf.isNotEmpty) {
          cachedRootSchemas ??= root.allSchemas;
          final properties = <String, SwaggerSchema>{};

          for (final allOf in neededSchema.allOf) {
            properties.addAll(allOf.properties);

            if (allOf.ref.isNotEmpty) {
              final rawRef = allOf.ref.getUnformattedRef();
              final schema =
                  cachedRootSchemas![rawRef] ??
                  cachedRootSchemas![getValidatedClassName(rawRef)];
              properties.addAll(schema?.properties ?? {});
            }
          }

          results[neededSchema.title] = SwaggerSchema(properties: properties);
        } else if (neededSchema?.type == kArray) {
          final itemsSchema = neededSchema?.items;

          if (itemsSchema?.properties.isNotEmpty == true) {
            final pathText = key.split('/').map((e) => e.pascalCase).join();
            final requestText = operation.pascalCase;
            results['$pathText$requestText\$Response'] = neededSchema!;
          }
        }
      });
    });

    return results;
  }

  String generateBase({
    required SwaggerRoot root,
    required String fileName,
    required Map<String, SwaggerSchema> classes,
    required List<EnumModel> allEnums,
    required bool generateEnumsMethods,
    GenericWrapperAnalysis? genericWrappers,
    Map<String, String> dedupTypedefs = const {},
  }) {
    final converters = generateJsonConverters();
    final allEnumsString = generateEnumsMethods
        ? allEnums
              .map((e) => e.generateFromJsonToJson(options.enumsCaseSensitive))
              .join()
        : '';

    final allEnumListNames = getAllListEnumNames(root);
    final allEnumNamesList = allEnums.map((e) => e.name).toList();
    final allEnumNamesSet = allEnumNamesList.toSet();
    final basicTypesMap = generateBasicTypesMapFromSchemas(root);

    final effectiveWrappers =
        genericWrappers ??
        analyzeGenericWrappers(
          root: root,
          options: options,
          getValidatedClassName: getValidatedClassName,
          enumNames: allEnumNamesSet,
          reachableSchemaKeys: shouldPruneUnusedSchemas
              ? getReachableSchemas(root).schemaKeys
              : null,
        );
    _cachedGenericWrappers = effectiveWrappers;

    if (!effectiveWrappers.isEmpty) {
      classes.removeWhere(
        (key, _) =>
            effectiveWrappers.schemaToGenericType.containsKey(key) ||
            effectiveWrappers.validatedNameToGenericType.containsKey(key),
      );
    }

    final classesFromResponses = getClassesFromResponses(root);
    classes.addAll(classesFromResponses);

    final classesFromInnerClasses = getClassesFromInnerClasses(classes);
    classes.addAll(classesFromInnerClasses);

    if (classes.isEmpty && effectiveWrappers.templates.isEmpty) {
      return allEnumsString;
    }

    final resultsBuffer = StringBuffer();
    var isFirst = true;

    for (final entry in classes.entries) {
      final className = entry.key;
      if (className == 'enum') {
        continue;
      }

      final generated = generateModelClassContent(
        root,
        className.pascalCase,
        entry.value,
        classes,
        options.defaultValuesMap,
        options.classesWithNullabeLists,
        allEnumNamesList,
        allEnumListNames,
        classes,
        fileName,
        basicTypesMap: basicTypesMap,
        allEnumNamesSet: allEnumNamesSet,
      );

      if (!isFirst) {
        resultsBuffer.write('\n');
      }
      isFirst = false;
      resultsBuffer.write(generated);
    }

    for (final template in effectiveWrappers.templates.values) {
      final generatedWrapper = _generateGenericWrapperClass(
        root: root,
        template: template,
        schemas: classes,
        allEnumNames: allEnumNamesList,
        allEnumListNames: allEnumListNames,
        allClasses: classes,
        basicTypesMap: basicTypesMap,
        allEnumNamesSet: allEnumNamesSet,
      );
      if (!isFirst) {
        resultsBuffer.write('\n');
      }
      isFirst = false;
      resultsBuffer.write(generatedWrapper);
    }

    if (options.emitDedupTypedefs && dedupTypedefs.isNotEmpty) {
      for (final entry in dedupTypedefs.entries) {
        final aliasName = getValidatedClassName(entry.key);
        final canonicalName = getValidatedClassName(entry.value);
        if (aliasName != canonicalName &&
            !effectiveWrappers.validatedNameToGenericType.containsKey(
              aliasName,
            )) {
          resultsBuffer.writeln('typedef $aliasName = $canonicalName;');
        }
      }
    }

    var results = resultsBuffer.toString();

    if (allEnumListNames.isNotEmpty) {
      final pattern = RegExp(
        ' (${allEnumListNames.map(RegExp.escape).join('|')}) ',
      );
      results = results.replaceAllMapped(
        pattern,
        (match) => ' List<${match.group(1)}> ',
      );
    }

    return '$converters$results$allEnumsString';
  }

  String _generateGenericWrapperClass({
    required SwaggerRoot root,
    required GenericWrapperTemplate template,
    required Map<String, SwaggerSchema> schemas,
    required List<String> allEnumNames,
    required List<String> allEnumListNames,
    required Map<String, SwaggerSchema> allClasses,
    required Map<String, String> basicTypesMap,
    required Set<String> allEnumNamesSet,
  }) {
    final className = getValidatedClassName(template.config.name);
    final outerProps = template.outerSchema.properties;
    final outerRequired = template.outerSchema.required;
    final genericJsonName = template.config.genericField;
    final genericFieldName = getValidatedParameterName(genericJsonName);
    final isGenericNullable = template.isGenericFieldNullable;
    final genericDartType = template.config.isList
        ? (isGenericNullable ? 'List<T>?' : 'List<T>')
        : (isGenericNullable ? 'T?' : 'T');

    final ctorBuffer = StringBuffer('{\n');
    for (final entry in outerProps.entries) {
      final fieldName = getValidatedParameterName(entry.key);
      final isNullableProp =
          entry.value.isNullable == true ||
          entry.value.shouldBeNullable ||
          !outerRequired.contains(entry.key);
      if (!isNullableProp) {
        ctorBuffer.writeln('\t\trequired this.$fieldName,');
      } else {
        ctorBuffer.writeln('\t\tthis.$fieldName,');
      }
    }
    if (!isGenericNullable) {
      ctorBuffer.writeln('\t\trequired this.$genericFieldName,');
    } else {
      ctorBuffer.writeln('\t\tthis.$genericFieldName,');
    }
    ctorBuffer.write('\t}');

    final outerGeneratedProps = outerProps.isEmpty
        ? ''
        : generatePropertiesContent(
            root,
            outerProps,
            schemas,
            className,
            options.defaultValuesMap,
            options.classesWithNullabeLists,
            allEnumNames,
            allEnumListNames,
            outerRequired,
            allClasses,
            basicTypesMap: basicTypesMap,
            allEnumNamesSet: allEnumNamesSet,
          );

    final genericProp =
        '''
\t@JsonKey(name: '$genericJsonName')
\tfinal $genericDartType $genericFieldName;
''';
    final allGeneratedProps = '$outerGeneratedProps$genericProp';

    final hasToJson =
        options.generateToJsonFor.isEmpty ||
        options.generateToJsonFor.contains(className);

    final toJsonBlock = hasToJson
        ? '''
\tMap<String, dynamic> toJson([Object? Function(T value)? toJsonT]) =>
\t\t\t_\$${className}ToJson(this, toJsonT ?? (v) => v);
'''
        : '';

    final createToJson = hasToJson ? '' : ', createToJson: false';

    final toStringBlock = options.overrideToString && hasToJson
        ? '''
\t@override
\tString toString() => jsonEncode(toJson((v) => v));
'''
        : '';

    final equalsBlock = options.overrideEqualsAndHashcode
        ? _generateGenericEqualsAndHash(className, allGeneratedProps)
        : '';

    final copyWithBlock = _generateGenericCopyWith(className, allGeneratedProps);

    return '''
@JsonSerializable(explicitToJson: true, genericArgumentFactories: true $createToJson)
class $className<T> {
\tconst $className($ctorBuffer);

\tfactory $className.fromJson(
\t\tMap<String, dynamic> json,
\t\tT Function(Object? json) fromJsonT,
\t) => _\$${className}FromJson(json, fromJsonT);

$toJsonBlock
$allGeneratedProps
$toStringBlock
$copyWithBlock
$equalsBlock
}
''';
  }

  String _generateGenericCopyWith(
    String className,
    String generatedProps,
  ) {
    final matches = _generatedFieldRegex.allMatches(generatedProps).toList();
    if (matches.isEmpty) {
      return '';
    }
    final fields = matches
        .map((m) => (type: m.group(1)!, name: m.group(2)!))
        .toList();

    final params = fields
        .map((f) {
          final nullableType = f.type.endsWith('?') ? f.type : '${f.type}?';
          return '\t\t$nullableType ${f.name},';
        })
        .join('\n');

    final args = fields
        .map((f) => '\t\t\t${f.name}: ${f.name} ?? this.${f.name},')
        .join('\n');

    return '''
\t$className<T> copyWith({
$params
\t}) {
\t\treturn $className<T>(
$args
\t\t);
\t}
''';
  }

  String _generateGenericEqualsAndHash(
    String className,
    String generatedProps,
  ) {
    final matches = _generatedFieldRegex.allMatches(generatedProps).toList();
    if (matches.isEmpty) {
      return '';
    }
    final fields = matches
        .map((m) => (type: m.group(1)!, name: m.group(2)!))
        .toList();

    final eqParts = fields
        .map((f) {
          if (f.type.startsWith('List<') ||
              f.type.startsWith('Map<') ||
              f.type.startsWith('Set<')) {
            return 'const DeepCollectionEquality().equals(other.${f.name}, ${f.name})';
          }
          return '(identical(other.${f.name}, ${f.name}) || other.${f.name} == ${f.name})';
        })
        .join(' && ');

    final hashParts = fields.map((f) {
      if (f.type.startsWith('List<') ||
          f.type.startsWith('Map<') ||
          f.type.startsWith('Set<')) {
        return 'const DeepCollectionEquality().hash(${f.name})';
      }
      return f.name;
    }).toList();

    final hashExpr = hashParts.length == 1
        ? '${hashParts.first}.hashCode'
        : 'Object.hashAll([${hashParts.join(', ')}])';

    return '''
\t@override
\tbool operator ==(Object other) {
\t\treturn identical(this, other) ||
\t\t\t(other.runtimeType == runtimeType &&
\t\t\t\tother is $className<T> &&
\t\t\t\t$eqParts);
\t}

\t@override
\tint get hashCode => $hashExpr;
''';
  }

  static String getValidatedParameterName(String parameterName) {
    if (parameterName.isEmpty) {
      return parameterName;
    }

    final isEnum = parameterName.startsWith('enums.');

    if (isEnum) {
      parameterName = parameterName.substring(6);
    }

    final words = parameterName.split('\$');

    final result = words
        .map(
          (e) => e
              .split(_nonWordOrUnderscoreRegex)
              .mapIndexed(
                (int index, String str) => index == 0 ? str : str.capitalize,
              )
              .join(),
        )
        .join('\$');

    if (isEnum) {
      return 'enums.$result';
    }

    final camel = result.camelCase;
    if (_startsWithDigitRegex.hasMatch(camel) ||
        exceptionWordsSet.contains(camel) ||
        kBasicTypesSet.contains(camel)) {
      return '\$$camel';
    }

    if (result.isEmpty) {
      return kUndefinedParameter;
    }

    return camel;
  }

  String _resolveFieldName(String rawKey, Set<String> usedNames) {
    var name = getValidatedParameterName(rawKey).asParameterName();
    if (name.startsWith('#')) {
      name = '\$forbiddenFieldName';
    }
    if (_startsWithDigitRegex.hasMatch(name) ||
        exceptionWordsSet.contains(name) ||
        kBasicTypesSet.contains(name)) {
      if (!name.startsWith('\$')) {
        name = '\$$name';
      }
    }
    if (name.isEmpty) {
      name = '\$';
    }
    while (usedNames.contains(name)) {
      name = '\$$name';
    }
    usedNames.add(name);
    return name;
  }

  String getParameterTypeName(
    String className,
    String parameterName,
    SwaggerSchema? parameter,
    String modelPostfix,
    String? refNameParameter,
  ) {
    if (refNameParameter != null) {
      return refNameParameter.pascalCase;
    }

    if (parameter == null) return 'Object';

    if (parameter.properties.isNotEmpty) {
      return getValidatedClassName(
        '${getValidatedClassName(className)}\$${getValidatedClassName(parameterName)}$modelPostfix',
      );
    }

    if (parameter.items?.properties.isNotEmpty == true) {
      final parameterNameCombination =
          '${getValidatedClassName(className)}\$${getValidatedClassName(parameterName)}\$Item$modelPostfix';
      return 'List<${getValidatedClassName(parameterNameCombination)}>';
    }

    if (parameter.hasRef) {
      return parameter.ref.split('/').last.pascalCase;
    }

    switch (parameter.type) {
      case 'integer':
      case 'int':
      case 'int32':
      case 'int64':
        return 'int';
      case 'boolean':
        return 'bool';
      case 'string':
        final scalar = options.scalars[parameter.format];
        if (scalar != null) {
          return scalar.type;
        } else if (parameter.format == 'date-time' ||
            parameter.format == 'date') {
          return 'DateTime';
        } else if (parameter.isEnum) {
          return 'enums.${getValidatedClassName(generateEnumName(getValidatedClassName(className), parameterName))}';
        }
        return 'String';
      case 'Date':
        return 'DateTime';
      case 'number':
        return 'double';
      case 'object':
        return 'Object';
      case 'array':
        final items = parameter.items;
        final typeName = getParameterTypeName(
          className,
          parameterName,
          items,
          modelPostfix,
          null,
        );
        return 'List<$typeName>';
      default:
        return 'Object';
    }
  }

  String generateDefaultValueFromMap(DefaultValueMap map) {
    switch (map.typeName) {
      case 'int':
      case 'double':
      case 'num':
      case 'bool':
        return map.defaultValue;
      default:
        if (map.typeName.startsWith('List') ||
            map.typeName.startsWith('Map') ||
            map.typeName.startsWith('Set')) {
          return map.defaultValue;
        }
        return "'${_validatePropertyKey(map.defaultValue)}'";
    }
  }

  String generateIncludeIfNullString() {
    if (options.includeIfNull == null) {
      return '';
    }

    return ', includeIfNull: ${options.includeIfNull}';
  }

  String generatePropertyJsonConverterAnnotation(SwaggerSchema schema) {
    final override = schema.type == 'string'
        ? options.scalars[schema.format]
        : null;
    if (override == null) {
      return '';
    }

    return '@_\$${schema.format.pascalCase}JsonConverter()';
  }

  String generateJsonConverters() {
    if (options.scalars.isEmpty) {
      return '';
    }

    final result = StringBuffer();

    for (final MapEntry(:key, :value) in options.scalars.entries) {
      final className = '_\$${key.pascalCase}JsonConverter';

      result.write('''
class $className implements json.JsonConverter<${value.type}, String> {
  const $className();

  @override
  fromJson(json) => ${value.deserialize}(json);

  @override
  toJson(json) => ${value.serialize.isEmpty ? 'json.toString()' : '${value.serialize}(json)'};
}
''');
    }

    return result.toString();
  }

  String generatePropertyContentByDefault({
    required SwaggerSchema prop,
    required String propertyName,
    required String propertyKey,
    required List<String> allEnumNames,
    required List<String> allEnumListNames,
    required List<String> requiredProperties,
    required bool isDeprecated,
    String className = '',
    bool forceNullable = false,
  }) {
    var typeName = '';

    if (prop.hasOriginalRef) {
      typeName = getValidatedClassName(prop.originalRef);
    }

    if (typeName.isEmpty) {
      typeName = kDynamic;
    }

    final escapedKey = _validatePropertyKey(propertyKey);
    final isPropNullable =
        forceNullable ||
        isNullable(
          className.isEmpty ? typeName : className,
          requiredProperties,
          propertyKey,
          prop,
        );

    final unknownEnumValue = generateEnumValue(
      allEnumNames: allEnumNames,
      allEnumListNames: allEnumListNames,
      propertyName: propertyName,
      typeName: typeName,
      defaultValue: prop.defaultValue,
      isList: false,
      isNullable: isPropNullable,
    );

    final dateToJsonValue = generateToJsonForDate(prop);

    final includeIfNullString = generateIncludeIfNullString();

    if (typeName != kDynamic && isPropNullable) {
      typeName = typeName.makeNullable();
    }

    final jsonKeyContent =
        "@JsonKey(name: '$escapedKey'$includeIfNullString$dateToJsonValue${unknownEnumValue.jsonKey})\n";
    final deprecatedContent = isDeprecated ? '@deprecated\n' : '';

    return '\t$jsonKeyContent$deprecatedContent\tfinal $typeName $propertyName;${unknownEnumValue.fromJson}';
  }

  JsonEnumValue generateEnumValue({
    required List<String> allEnumNames,
    required List<String> allEnumListNames,
    required String propertyName,
    required String typeName,
    required dynamic defaultValue,
    required bool isList,
    required bool isNullable,
    String className = '',
  }) {
    final validatedTypeName = getValidatedClassName(typeName);

    var jsonKey = '';
    var fromJson = '';
    if (validatedTypeName.startsWith('enums.')) {
      isList = isList || allEnumListNames.contains(validatedTypeName);

      final enumNameCamelCase = typeName.replaceAll('enums.', '').camelCase;
      final propertyNameCamelCase = propertyName.pascalCase;
      final fromJsonPrefix = defaultValue == null
          ? enumNameCamelCase
          : '$enumNameCamelCase$propertyNameCamelCase';
      final String fromJsonSuffix;
      final String toJsonSuffix;

      var defaultValueSuffix = '';
      final nullableListForClass = isList && hasNullableList(className);

      if (nullableListForClass) {
        defaultValueSuffix = 'defaultValue: null,';
      }

      if (isList) {
        fromJsonSuffix = nullableListForClass
            ? 'NullableListFromJson'
            : 'ListFromJson';
        toJsonSuffix = 'ListToJson';
      } else {
        fromJsonSuffix = isNullable ? 'NullableFromJson' : 'FromJson';
        toJsonSuffix = 'ToJson';
      }
      final fromJsonFunction = '$fromJsonPrefix$fromJsonSuffix';
      jsonKey =
          ', toJson: $enumNameCamelCase${isNullable && !isList ? 'Nullable$toJsonSuffix' : toJsonSuffix}, fromJson: $fromJsonFunction, $defaultValueSuffix';

      if (defaultValue != null) {
        var returnType = '';
        final String valueType;
        final String defaultValueString;
        if (isList && defaultValue is List) {
          valueType = 'List';
          returnType = 'List<$validatedTypeName>';
          final defaultValues = defaultValue
              .map((e) {
                final validatedField = EnumModel.getValidatedEnumFieldName(
                  e?.toString() ?? '',
                  e?.toString() ?? '',
                  false,
                  const [],
                );
                return '$validatedTypeName.${validatedField.substring(0, validatedField.indexOf('('))}';
              })
              .join(', ');
          defaultValueString = '[$defaultValues]';
        } else {
          valueType = 'Object';
          returnType = validatedTypeName;
          final defaultValueCamelCase = EnumModel.getValidatedEnumFieldName(
            defaultValue?.toString() ?? '',
            defaultValue?.toString() ?? '',
            false,
            const [],
          );

          defaultValueString =
              '$validatedTypeName.${defaultValueCamelCase.substring(0, defaultValueCamelCase.indexOf('('))}';
        }

        if (nullableListForClass || isNullable) {
          returnType = '$returnType?';
        }

        fromJson =
            '''

static $returnType $fromJsonFunction($valueType? value) => $enumNameCamelCase$fromJsonSuffix(value, $defaultValueString);
            ''';
      }
    }

    return JsonEnumValue(jsonKey: jsonKey, fromJson: fromJson);
  }

  String generateToJsonForDate(SwaggerSchema map) {
    final type = map.type.toLowerCase();
    final format = map.format.toLowerCase();

    final isDate = type == kString && format == 'date';

    if (isDate) {
      return ', toJson: _dateToJson';
    }

    return '';
  }

  bool isNullable(
    String className,
    Iterable<String> requiredProperties,
    String propertyKey,
    SwaggerSchema prop,
  ) {
    return prop.shouldBeNullable ||
        nullableModelsSet.contains(className) ||
        !requiredProperties.contains(propertyKey);
  }

  String nullable(
    String typeName,
    String className,
    Iterable<String> requiredProperties,
    String propertyKey,
    SwaggerSchema prop,
  ) {
    if (typeName.isEmpty) {
      return kObject.pascalCase.makeNullable();
    }

    if (isNullable(className, requiredProperties, propertyKey, prop)) {
      return typeName.makeNullable();
    }
    return typeName;
  }

  String generatePropertyContentBySchema(
    SwaggerSchema prop,
    String propertyName,
    String propertyKey,
    String className,
    List<String> allEnumNames,
    List<String> allEnumListNames,
    Map<String, String> basicTypesMap,
    List<String> requiredProperties, {
    Set<String>? allEnumNamesSet,
    bool forceNullable = false,
  }) {
    final propertySchema = prop.schema!;
    final parameterName = propertySchema.ref.split('/').last;

    String typeName;
    final wrapperRef = resolveWrapperOrNull(parameterName, _cachedGenericWrappers) ??
        resolveWrapperOrNull(getValidatedClassName(parameterName), _cachedGenericWrappers);
    if (wrapperRef != null) {
      typeName = wrapperRef.toDartType();
    } else if (basicTypesMap.containsKey(parameterName)) {
      typeName = basicTypesMap[parameterName]!;
    } else {
      typeName = getValidatedClassName(
        getParameterTypeName(
          className,
          propertyName,
          prop,
          options.modelPostfix,
          parameterName,
        ),
      );
    }

    final includeIfNullString = generateIncludeIfNullString();
    final enumNamesSet = allEnumNamesSet ?? allEnumNames.toSet();

    if (wrapperRef != null) {
      // Wrapper type already resolved with generic arguments and modelPostfix.
    } else if (enumNamesSet.contains(typeName) ||
        enumNamesSet.contains('enums.$typeName')) {
      typeName = typeName.startsWith('enums.') ? typeName : 'enums.$typeName';
    } else if (!basicTypesMap.containsKey(parameterName)) {
      typeName += options.modelPostfix;
    }

    final isPropNullable =
        forceNullable ||
        isNullable(className, requiredProperties, propertyKey, prop);

    final unknownEnumValue = generateEnumValue(
      allEnumNames: allEnumNames,
      allEnumListNames: allEnumListNames,
      propertyName: propertyName,
      typeName: typeName,
      defaultValue: prop.defaultValue,
      isList: false,
      isNullable: isPropNullable,
      className: className,
    );

    final dateToJsonValue = generateToJsonForDate(prop);

    final jsonKeyContent =
        "@JsonKey(name: '${_validatePropertyKey(propertyKey)}'$includeIfNullString${unknownEnumValue.jsonKey}$dateToJsonValue)\n";
    final deprecatedContent = propertySchema.deprecated
        ? kDeprecatedAnnotation
        : '';

    if (isPropNullable) {
      typeName = typeName.makeNullable();
    }

    return '\t$jsonKeyContent$deprecatedContent\tfinal $typeName $propertyName;${unknownEnumValue.fromJson}';
  }

  String _validatePropertyKey(String key) {
    return key
        .replaceAll('\\', '\\\\')
        .replaceAll('\$', '\\\$')
        .replaceAll('\'', '\\\'')
        .replaceAll('\n', '\\n')
        .replaceAll('\r', '\\r');
  }

  String generatePropertyContentByAllOf({
    required SwaggerSchema prop,
    required String propertyKey,
    required String className,
    required List<String> allEnumNames,
    required List<String> allEnumListNames,
    required String propertyName,
    required List<String> requiredProperties,
    required Map<String, String> basicTypesMap,
    Set<String>? allEnumNamesSet,
    bool forceNullable = false,
  }) {
    final allOf = prop.allOf;
    final enumNamesSet = allEnumNamesSet ?? allEnumNames.toSet();
    final nonNullBranches = allOf
        .where((e) => !(e.type == 'null' && !e.hasRef && e.properties.isEmpty))
        .toList();

    final refElements = nonNullBranches.where((e) => e.hasRef).toList();
    final objectElements = nonNullBranches
        .where((e) => e.properties.isNotEmpty)
        .toList();

    String typeName;

    if (refElements.length + objectElements.length > 1) {
      typeName = kDynamic;
    } else if (refElements.length == 1) {
      final rawRef = refElements.first.ref.getUnformattedRef();
      final validatedRef = getValidatedClassName(rawRef);

      if (basicTypesMap.containsKey(rawRef)) {
        typeName = basicTypesMap[rawRef]!;
      } else if (enumNamesSet.contains(validatedRef) ||
          enumNamesSet.contains('enums.$validatedRef')) {
        typeName = 'enums.$validatedRef';
      } else {
        typeName = '$validatedRef${options.modelPostfix}';
      }
    } else {
      final typedBranch = nonNullBranches.firstWhereOrNull(
        (e) => e.type.isNotEmpty,
      );
      if (typedBranch != null) {
        typeName = getParameterTypeName(
          className,
          propertyKey,
          typedBranch,
          options.modelPostfix,
          null,
        );
        if (enumNamesSet.contains(typeName)) {
          typeName = 'enums.$typeName';
        }
      } else {
        typeName = kDynamic;
      }
    }

    final includeIfNullString = generateIncludeIfNullString();

    final isPropNullable =
        forceNullable ||
        isNullable(className, requiredProperties, propertyKey, prop);

    final unknownEnumValue = generateEnumValue(
      allEnumNames: allEnumNames,
      allEnumListNames: allEnumListNames,
      propertyName: propertyName,
      typeName: typeName,
      defaultValue: prop.defaultValue,
      isList: false,
      className: className,
      isNullable: isPropNullable,
    );

    final jsonKeyContent =
        "@JsonKey(name: '${_validatePropertyKey(propertyKey)}'$includeIfNullString${unknownEnumValue.jsonKey})\n";

    final deprecatedContent = prop.deprecated ? kDeprecatedAnnotation : '';

    if (isPropNullable) {
      typeName = typeName.makeNullable();
    }

    return '\t$jsonKeyContent$deprecatedContent\tfinal $typeName $propertyName;${unknownEnumValue.fromJson}';
  }

  String generatePropertyContentByRef(
    SwaggerSchema prop,
    String propertyName,
    String propertyKey,
    String className,
    List<String> allEnumNames,
    List<String> allEnumListNames,
    Map<String, String> basicTypesMap,
    List<String> requiredProperties,
    Map<String, SwaggerSchema> allClasses, {
    Set<String>? allEnumNamesSet,
    bool forceNullable = false,
  }) {
    final parameterName = prop.ref.split('/').last;
    final validatedParamName = getValidatedClassName(parameterName);
    final enumNamesSet = allEnumNamesSet ?? allEnumNames.toSet();

    String typeName;
    final refWrapper = resolveWrapperOrNull(parameterName, _cachedGenericWrappers) ??
        resolveWrapperOrNull(validatedParamName, _cachedGenericWrappers);
    final refSchema =
        allClasses[validatedParamName] ?? allClasses[parameterName];
    if (refWrapper != null) {
      typeName = refWrapper.toDartType();
    } else if (refSchema != null &&
        kBasicSwaggerTypesSet.contains(refSchema.type) &&
        !refSchema.isEnum) {
      if (refSchema.format == kDateTimeFormat || refSchema.format == 'date') {
        typeName = 'DateTime';
      } else {
        typeName =
            kBasicTypesMap[refSchema.type] ??
            _mapBasicTypeToDartType(refSchema.type, refSchema.format, options);
      }
    } else if (basicTypesMap.containsKey(parameterName)) {
      typeName = basicTypesMap[parameterName]!;
    } else {
      typeName = getValidatedClassName(
        getParameterTypeName(
          className,
          propertyName,
          prop,
          options.modelPostfix,
          parameterName,
        ),
      );

      typeName = getValidatedClassName(typeName);
    }

    if (refWrapper != null) {
      // Wrapper type already resolved with generic arguments and modelPostfix.
    } else if (enumNamesSet.contains(typeName)) {
      typeName = 'enums.$typeName';
    } else if (!basicTypesMap.containsKey(parameterName) &&
        !allEnumListNames.contains(typeName) &&
        !(refSchema != null &&
            kBasicSwaggerTypesSet.contains(refSchema.type) &&
            !refSchema.isEnum)) {
      typeName += options.modelPostfix;
    }

    final isPropertyNullable =
        forceNullable ||
        prop.shouldBeNullable ||
        nullableModelsSet.contains(className) ||
        refSchema?.shouldBeNullable == true ||
        !requiredProperties.contains(propertyKey);

    final unknownEnumValue = generateEnumValue(
      allEnumNames: allEnumNames,
      allEnumListNames: allEnumListNames,
      propertyName: propertyName,
      typeName: typeName,
      defaultValue: prop.defaultValue,
      className: className,
      isList: false,
      isNullable: isPropertyNullable,
    );

    if (allEnumListNames.contains(typeName)) {
      typeName = 'List<$typeName>';
    }

    final includeIfNullString = generateIncludeIfNullString();

    final jsonKeyContent =
        "@JsonKey(name: '${_validatePropertyKey(propertyKey)}'$includeIfNullString${unknownEnumValue.jsonKey})\n";

    final deprecatedContent = refSchema?.deprecated == true
        ? kDeprecatedAnnotation
        : '';

    if (isPropertyNullable) {
      typeName = typeName.makeNullable();
    }

    if (hasNullableList(className) &&
        typeName.startsWith('List<') &&
        !typeName.endsWith('?')) {
      typeName += '?';
    }

    return '\t$jsonKeyContent$deprecatedContent\tfinal $typeName $propertyName;${unknownEnumValue.fromJson}';
  }

  String generateEnumPropertyContent({
    required String key,
    required String className,
    required String propertyKey,
    required List<String> allEnumNames,
    required List<String> allEnumListNames,
    required SwaggerSchema prop,
    required List<String> requiredProperties,
    required bool isDeprecated,
    Set<String>? allEnumNamesSet,
    bool forceNullable = false,
  }) {
    final enumName = getValidatedClassName(
      generateEnumName(getValidatedClassName(className), propertyKey),
    );

    allEnumNames.add(enumName);
    allEnumNamesSet?.add(enumName);

    final isPropNullable =
        forceNullable ||
        isNullable(className, requiredProperties, propertyKey, prop);

    final unknownEnumValue = generateEnumValue(
      allEnumNames: allEnumNames,
      allEnumListNames: allEnumListNames,
      propertyName: key,
      typeName: 'enums.$enumName',
      defaultValue: prop.defaultValue,
      isList: false,
      isNullable: isPropNullable,
      className: className,
    );

    final includeIfNullString = generateIncludeIfNullString();

    var enumPropertyType = 'enums.$enumName';

    if (isPropNullable) {
      enumPropertyType = enumPropertyType.makeNullable();
    }

    return '''
  @JsonKey(name: '${_validatePropertyKey(propertyKey)}'$includeIfNullString${unknownEnumValue.jsonKey})
  ${isDeprecated ? kDeprecatedAnnotation : ''}
  final $enumPropertyType $key;

  ${unknownEnumValue.fromJson}''';
  }

  String _generateListPropertyTypeName({
    required List<String> allEnumNames,
    required List<String> allEnumListNames,
    required SwaggerSchema prop,
    required Map<String, String> basicTypesMap,
    required String propertyName,
    required String className,
    required Map<String, SwaggerSchema> allClasses,
    Set<String>? allEnumNamesSet,
  }) {
    if (className.endsWith('\$Item')) {
      return kObject.pascalCase;
    }

    final enumNamesSet = allEnumNamesSet ?? allEnumNames.toSet();
    final items = prop.items;

    var typeName = '';
    if (items != null) {
      typeName = getValidatedClassName(items.originalRef);

      if (typeName.isNotEmpty &&
          !kBasicTypesSet.contains(typeName.toLowerCase())) {
        typeName += options.modelPostfix;
      }

      if (typeName.isEmpty) {
        if (items.hasRef) {
          final rawItemRef = items.ref.split('/').last;
          final itemWrapper = resolveWrapperOrNull(rawItemRef, _cachedGenericWrappers) ??
              resolveWrapperOrNull(getValidatedClassName(rawItemRef), _cachedGenericWrappers);
          if (itemWrapper != null) {
            return itemWrapper.toDartType();
          }
          typeName = rawItemRef;

          if (!allEnumListNames.contains(typeName) &&
              !enumNamesSet.contains(typeName) &&
              !basicTypesMap.containsKey(typeName)) {
            typeName += options.modelPostfix;
          }
        }

        if (basicTypesMap.containsKey(typeName)) {
          typeName = basicTypesMap[typeName]!;
        } else if (typeName.isNotEmpty && typeName != kDynamic) {
          typeName = typeName.pascalCase;
        }
      } else if (!enumNamesSet.contains(typeName) &&
          !kBasicTypesSet.contains(typeName.toLowerCase())) {
        typeName = kBasicTypesMap[typeName] ?? typeName + options.modelPostfix;
      }

      if (typeName.isNotEmpty) {
        typeName = getValidatedClassName(typeName);
      }

      if (typeName.isEmpty) {
        if (items.type == 'array' || items.items != null) {
          return _generateListPropertyTypeName(
            allEnumListNames: allEnumListNames,
            allEnumNames: allEnumNames,
            allEnumNamesSet: enumNamesSet,
            basicTypesMap: basicTypesMap,
            className: className,
            allClasses: allClasses,
            prop: items,
            propertyName: propertyName,
          ).makeNullable().asList();
        }
      }

      if (enumNamesSet.contains(typeName)) {
        typeName = 'enums.$typeName';
      }
    }

    if (typeName.isEmpty) {
      if (items != null && items.properties.isNotEmpty) {
        typeName = getValidatedClassName(
          '${getValidatedClassName(className)}\$${getValidatedClassName(propertyName)}\$Item${options.modelPostfix}',
        );
      } else {
        typeName = getParameterTypeName(
          className,
          propertyName,
          items,
          options.modelPostfix,
          null,
        );
      }
    }

    return typeName;
  }

  String generateListPropertyContent({
    required String propertyName,
    required String propertyKey,
    required String className,
    required SwaggerSchema prop,
    required List<String> classesWithNullableLists,
    required List<String> allEnumNames,
    required List<String> allEnumListNames,
    required Map<String, String> basicTypesMap,
    required List<String> requiredProperties,
    required Map<String, SwaggerSchema> allClasses,
    required bool isDeprecated,
    Set<String>? allEnumNamesSet,
    bool forceNullable = false,
  }) {
    final jsonConverterAnnotation = prop.items == null
        ? ''
        : generatePropertyJsonConverterAnnotation(prop.items!);
    final typeName = _generateListPropertyTypeName(
      allEnumListNames: allEnumListNames,
      allEnumNames: allEnumNames,
      allEnumNamesSet: allEnumNamesSet,
      basicTypesMap: basicTypesMap,
      className: className,
      allClasses: allClasses,
      prop: prop,
      propertyName: propertyName,
    );

    final unknownEnumValue = generateEnumValue(
      allEnumNames: allEnumNames,
      allEnumListNames: allEnumListNames,
      className: className,
      propertyName: propertyName,
      typeName: typeName,
      defaultValue: prop.defaultValue,
      isList: true,
      isNullable: false,
    );

    final includeIfNullString = generateIncludeIfNullString();
    final validatedPropertyKey = _validatePropertyKey(propertyKey);

    String jsonKeyContent;
    if (unknownEnumValue.jsonKey.isEmpty) {
      if (hasNullableList(className)) {
        jsonKeyContent =
            "@JsonKey(name: '$validatedPropertyKey'$includeIfNullString)\n";
      } else {
        jsonKeyContent =
            "@JsonKey(name: '$validatedPropertyKey'$includeIfNullString, defaultValue: <$typeName>[])\n";
      }
    } else {
      jsonKeyContent =
          "@JsonKey(name: '$validatedPropertyKey'$includeIfNullString${unknownEnumValue.jsonKey})\n";
    }

    final deprecatedContent = isDeprecated ? kDeprecatedAnnotation : '';

    var listPropertyName = 'List<$typeName>';

    if (forceNullable ||
        prop.shouldBeNullable ||
        nullableModelsSet.contains(className) ||
        !requiredProperties.contains(propertyKey)) {
      listPropertyName = listPropertyName.makeNullable();
    }

    return '$jsonConverterAnnotation$jsonKeyContent$deprecatedContent final $listPropertyName $propertyName;${unknownEnumValue.fromJson}';
  }

  String _resolveAdditionalPropertiesMapType(
    SwaggerSchema? valueSchema,
    Set<String> allEnumNamesSet,
    Map<String, String> basicTypesMap,
    Map<String, SwaggerSchema> allClasses,
  ) {
    if (valueSchema == null) {
      return kMapStringDynamic;
    }

    final unwrapped = valueSchema.unwrappedNullableUnion ?? valueSchema;
    final isValNullable =
        valueSchema.shouldBeNullable || unwrapped.shouldBeNullable;

    String? valueType;
    if (unwrapped.hasRef) {
      final rawRef = unwrapped.ref.getUnformattedRef();
      final validatedRef = getValidatedClassName(rawRef);
      if (basicTypesMap.containsKey(rawRef)) {
        valueType = basicTypesMap[rawRef];
      } else if (allEnumNamesSet.contains(validatedRef)) {
        valueType = 'enums.$validatedRef';
      } else {
        final refSchema = allClasses[validatedRef] ?? allClasses[rawRef];
        if (refSchema != null &&
            kBasicSwaggerTypesSet.contains(refSchema.type) &&
            !refSchema.isEnum) {
          valueType = _mapBasicTypeToDartType(
            refSchema.type,
            refSchema.format,
            options,
          );
        } else {
          valueType = '$validatedRef${options.modelPostfix}';
        }
      }
    } else if (unwrapped.type == kArray && unwrapped.items != null) {
      final itemType = _resolveAdditionalPropertiesItemType(
        unwrapped.items!,
        allEnumNamesSet,
        basicTypesMap,
        allClasses,
      );
      if (itemType != null) {
        valueType = 'List<$itemType>';
      }
    } else if (unwrapped.type.isNotEmpty &&
        kBasicSwaggerTypesSet.contains(unwrapped.type.toLowerCase()) &&
        unwrapped.type.toLowerCase() != kObject &&
        !unwrapped.isEnum) {
      valueType = _mapBasicTypeToDartType(
        unwrapped.type,
        unwrapped.format,
        options,
      );
    }

    if (valueType == null || valueType.isEmpty) {
      return kMapStringDynamic;
    }

    if (isValNullable) {
      valueType = valueType.makeNullable();
    }
    return 'Map<String, $valueType>';
  }

  String? _resolveAdditionalPropertiesItemType(
    SwaggerSchema itemSchema,
    Set<String> allEnumNamesSet,
    Map<String, String> basicTypesMap,
    Map<String, SwaggerSchema> allClasses,
  ) {
    if (itemSchema.hasRef) {
      final rawRef = itemSchema.ref.getUnformattedRef();
      final validatedRef = getValidatedClassName(rawRef);
      if (basicTypesMap.containsKey(rawRef)) {
        return basicTypesMap[rawRef];
      }
      if (allEnumNamesSet.contains(validatedRef)) {
        return 'enums.$validatedRef';
      }
      return '$validatedRef${options.modelPostfix}';
    }
    if (itemSchema.type.isNotEmpty &&
        kBasicSwaggerTypesSet.contains(itemSchema.type.toLowerCase()) &&
        itemSchema.type.toLowerCase() != kObject) {
      final mapped = _mapBasicTypeToDartType(
        itemSchema.type,
        itemSchema.format,
        options,
      );
      return mapped.isEmpty ? null : mapped;
    }
    return null;
  }

  String generateGeneralPropertyContent({
    required String propertyName,
    required String propertyKey,
    required String className,
    required List<DefaultValueMap> defaultValues,
    required SwaggerSchema prop,
    required List<String> allEnumNames,
    required List<String> allEnumListNames,
    required List<String> requiredProperties,
    required bool isDeprecated,
    Set<String>? allEnumNamesSet,
    Map<String, String> basicTypesMap = const {},
    Map<String, SwaggerSchema> allClasses = const {},
    bool forceNullable = false,
  }) {
    final includeIfNullString = generateIncludeIfNullString();
    final jsonConverterAnnotation = generatePropertyJsonConverterAnnotation(
      prop,
    );
    final enumNamesSet = allEnumNamesSet ?? allEnumNames.toSet();

    var jsonKeyContent =
        "@JsonKey(name: '${_validatePropertyKey(propertyKey)}'$includeIfNullString";

    final isDeprecatedContent = isDeprecated ? kDeprecatedAnnotation : '';

    var typeName = '';

    if (prop.hasAdditionalProperties && prop.type == 'object') {
      typeName = _resolveAdditionalPropertiesMapType(
        prop.additionalPropertiesSchema,
        enumNamesSet,
        basicTypesMap,
        allClasses,
      );
    } else if (prop.hasRef) {
      final rawRef = prop.ref.split('/').last;
      final wrapperRef = resolveWrapperOrNull(rawRef, _cachedGenericWrappers) ??
          resolveWrapperOrNull(getValidatedClassName(rawRef), _cachedGenericWrappers);
      typeName = wrapperRef != null
          ? wrapperRef.toDartType()
          : rawRef.pascalCase + options.modelPostfix;
    } else {
      typeName = getParameterTypeName(
        className,
        propertyKey,
        prop,
        options.modelPostfix,
        null,
      );
    }

    if (enumNamesSet.contains(typeName)) {
      typeName = 'enums.$typeName';
    }

    final isPropNullable =
        forceNullable ||
        isNullable(className, requiredProperties, propertyKey, prop);

    final unknownEnumValue = generateEnumValue(
      allEnumNames: allEnumNames,
      allEnumListNames: allEnumListNames,
      propertyName: propertyName,
      typeName: typeName,
      defaultValue: prop.defaultValue,
      isList: false,
      isNullable: isPropNullable,
      className: className,
    );

    final dateToJsonValue = generateToJsonForDate(prop);

    jsonKeyContent += unknownEnumValue.jsonKey;
    jsonKeyContent += dateToJsonValue;

    if ((prop.type == 'bool' || prop.type == 'boolean') &&
        prop.defaultValue != null) {
      jsonKeyContent += ', defaultValue: ${prop.defaultValue})\n';
    } else if (defaultValues.any(
      (DefaultValueMap element) => element.typeName == typeName,
    )) {
      final defaultValue = defaultValues.firstWhere(
        (DefaultValueMap element) => element.typeName == typeName,
      );
      jsonKeyContent +=
          ', defaultValue: ${generateDefaultValueFromMap(defaultValue)})\n';
    } else {
      jsonKeyContent += ')\n';
    }

    if (isPropNullable) {
      typeName = typeName.makeNullable();
    }

    return '\t$jsonConverterAnnotation$jsonKeyContent$isDeprecatedContent  final $typeName $propertyName;${unknownEnumValue.fromJson}';
  }

  String generatePropertyContentByType(
    SwaggerSchema prop,
    String propertyName,
    String propertyKey,
    String className,
    List<DefaultValueMap> defaultValues,
    List<String> classesWithNullableLists,
    List<String> allEnumsNames,
    List<String> allEnumListNames,
    Map<String, String> basicTypesMap,
    List<String> requiredProperties,
    Map<String, SwaggerSchema> allClasses,
    bool isDeprecated, {
    Set<String>? allEnumNamesSet,
    bool forceNullable = false,
  }) {
    if (prop.isEnum && prop.type != 'array') {
      return generateEnumPropertyContent(
        key: propertyName,
        className: className,
        propertyKey: propertyKey,
        allEnumNames: allEnumsNames,
        allEnumListNames: allEnumListNames,
        prop: prop,
        requiredProperties: requiredProperties,
        isDeprecated: isDeprecated,
        allEnumNamesSet: allEnumNamesSet,
        forceNullable: forceNullable,
      );
    }

    switch (prop.type) {
      case 'array':
        return generateListPropertyContent(
          propertyName: propertyName,
          propertyKey: propertyKey,
          className: className,
          prop: prop,
          classesWithNullableLists: classesWithNullableLists,
          allEnumNames: allEnumsNames,
          allEnumListNames: allEnumListNames,
          basicTypesMap: basicTypesMap,
          requiredProperties: requiredProperties,
          allClasses: allClasses,
          isDeprecated: isDeprecated,
          allEnumNamesSet: allEnumNamesSet,
          forceNullable: forceNullable,
        );
      case 'enum':
        return generateEnumPropertyContent(
          key: propertyName,
          className: className,
          propertyKey: propertyKey,
          allEnumNames: allEnumsNames,
          allEnumListNames: allEnumListNames,
          prop: prop,
          requiredProperties: requiredProperties,
          isDeprecated: isDeprecated,
          allEnumNamesSet: allEnumNamesSet,
          forceNullable: forceNullable,
        );
      default:
        return generateGeneralPropertyContent(
          propertyName: propertyName,
          propertyKey: propertyKey,
          className: className,
          defaultValues: defaultValues,
          prop: prop,
          allEnumNames: allEnumsNames,
          allEnumListNames: allEnumListNames,
          requiredProperties: requiredProperties,
          isDeprecated: isDeprecated,
          allEnumNamesSet: allEnumNamesSet,
          basicTypesMap: basicTypesMap,
          allClasses: allClasses,
          forceNullable: forceNullable,
        );
    }
  }

  String getParameterName(String name, List<String> names) {
    if (names.contains(name)) {
      final newName = '\$$name';
      return getParameterName(newName, names);
    }

    return name;
  }

  String generatePropertiesContent(
    SwaggerRoot root,
    Map<String, SwaggerSchema> propertiesMap,
    Map<String, SwaggerSchema> schemas,
    String className,
    List<DefaultValueMap> defaultValues,
    List<String> classesWithNullableLists,
    List<String> allEnumNames,
    List<String> allEnumListNames,
    List<String> requiredProperties,
    Map<String, SwaggerSchema> allClasses, {
    Map<String, String>? basicTypesMap,
    Set<String>? allEnumNamesSet,
  }) {
    if (propertiesMap.isEmpty) {
      return '';
    }

    final results = <String>[];
    final propertyNames = <String>{};
    final resolvedBasicTypes =
        basicTypesMap ?? generateBasicTypesMapFromSchemas(root);
    final enumNamesSet = allEnumNamesSet ?? allEnumNames.toSet();

    for (final entry in propertiesMap.entries) {
      final propertyKey = entry.key;
      final rawProp = entry.value;
      final unwrapped = rawProp.unwrappedNullableUnion;
      final prop = unwrapped ?? rawProp;
      final forceNullable = unwrapped != null || rawProp.shouldBeNullable;

      final propertyName = _resolveFieldName(propertyKey, propertyNames);

      if (prop.type.isNotEmpty || prop.isEnum) {
        results.add(
          generatePropertyContentByType(
            prop,
            propertyName,
            propertyKey,
            className,
            defaultValues,
            classesWithNullableLists,
            allEnumNames,
            allEnumListNames,
            resolvedBasicTypes,
            requiredProperties,
            allClasses,
            rawProp.deprecated || prop.deprecated,
            allEnumNamesSet: enumNamesSet,
            forceNullable: forceNullable,
          ),
        );
      } else if (prop.allOf.isNotEmpty) {
        results.add(
          generatePropertyContentByAllOf(
            prop: prop,
            allEnumListNames: allEnumListNames,
            className: className,
            allEnumNames: allEnumNames,
            allEnumNamesSet: enumNamesSet,
            propertyKey: propertyKey,
            propertyName: propertyName,
            basicTypesMap: resolvedBasicTypes,
            requiredProperties: requiredProperties,
            forceNullable: forceNullable,
          ),
        );
      } else if (prop.hasRef) {
        results.add(
          generatePropertyContentByRef(
            prop,
            propertyName,
            propertyKey,
            className,
            allEnumNames,
            allEnumListNames,
            resolvedBasicTypes,
            requiredProperties,
            allClasses,
            allEnumNamesSet: enumNamesSet,
            forceNullable: forceNullable,
          ),
        );
      } else if (prop.schema != null) {
        results.add(
          generatePropertyContentBySchema(
            prop,
            propertyName,
            propertyKey,
            className,
            allEnumNames,
            allEnumListNames,
            resolvedBasicTypes,
            requiredProperties,
            allEnumNamesSet: enumNamesSet,
            forceNullable: forceNullable,
          ),
        );
      } else {
        results.add(
          generatePropertyContentByDefault(
            prop: prop,
            propertyName: propertyName,
            propertyKey: propertyKey,
            allEnumNames: allEnumNames,
            allEnumListNames: allEnumListNames,
            requiredProperties: requiredProperties,
            isDeprecated: rawProp.deprecated || prop.deprecated,
            className: className,
            forceNullable: forceNullable,
          ),
        );
      }
    }

    return results.join('\n');
  }

  Map<String, String> generateBasicTypesMapFromSchemas(SwaggerRoot root) {
    final result = <String, String>{};

    final components = root.components;
    final definitions = root.definitions;
    final schemas = components?.schemas ?? {};
    final responses = components?.responses ?? {};

    final allClasses = {...definitions, ...responses, ...schemas};

    allClasses.forEach((key, value) {
      if (kBasicTypesSet.contains(value.type.toLowerCase()) && !value.isEnum) {
        result[key] = _mapBasicTypeToDartType(
          value.type,
          value.format,
          options,
        );
      }

      if (value.type == kArray && value.items != null) {
        final ref = value.items!.ref;

        if (result[ref.getUnformattedRef()] != null) {
          result[key] = result[ref.getUnformattedRef()]!.asList();
        } else if (ref.isNotEmpty) {
          var typeName = ref.getUnformattedRef();
          final schema = allClasses[typeName];

          if (schema != null && kBasicTypesSet.contains(schema.type)) {
            typeName = _mapBasicTypeToDartType(
              schema.type,
              schema.format,
              options,
            );
          } else {
            typeName = getValidatedClassName(typeName);
          }

          result[key] = typeName.asList();
        }
      }
    });

    return result;
  }

  static String _mapBasicTypeToDartType(
    String basicType,
    String format,
    GeneratorOptions options,
  ) {
    switch (basicType.toLowerCase()) {
      case 'string':
        final scalar = options.scalars[format];
        if (scalar != null) {
          return scalar.type;
        } else if (format == 'date-time' ||
            format == 'datetime' ||
            format == 'date') {
          return kDateTimeType;
        } else {
          return 'String';
        }
      case 'int':
      case 'integer':
        return 'int';
      case 'double':
      case 'number':
      case 'float':
        return 'double';
      case 'bool':
      case 'boolean':
        return 'bool';
      default:
        return '';
    }
  }

  String generateConstructorPropertiesContent({
    required String className,
    required Map<String, SwaggerSchema> entityMap,
    required List<DefaultValueMap> defaultValues,
    required List<String> requiredProperties,
    required List<String> allEnumNames,
    required List<String> allEnumListNames,
  }) {
    if (entityMap.isEmpty) {
      return '';
    }

    final results = StringBuffer();
    final propertyNames = <String>{};

    entityMap.forEach((key, value) {
      final fieldName = _resolveFieldName(key, propertyNames);

      final isNullableProperty =
          nullableModelsSet.contains(className) ||
          value.shouldBeNullable ||
          !requiredProperties.contains(key);

      final isRequiredProperty =
          !value.shouldBeNullable && requiredProperties.contains(key);

      if (isRequiredProperty || !isNullableProperty) {
        results.write('\t\t$kRequired this.$fieldName,\n');
      } else {
        results.write('\t\tthis.$fieldName,\n');
      }
    });

    return '{\n$results\n\t}';
  }

  String generateModelClassString(
    SwaggerRoot root,
    String className,
    SwaggerSchema schema,
    Map<String, SwaggerSchema> schemas,
    List<DefaultValueMap> defaultValues,
    List<String> classesWithNullableLists,
    List<String> allEnumNames,
    List<String> allEnumListNames,
    Map<String, SwaggerSchema> allClasses, {
    Map<String, String>? basicTypesMap,
    Set<String>? allEnumNamesSet,
  }) {
    final properties = getModelProperties(schema, schemas, allClasses);

    final requiredProperties = _getRequired(schema, schemas);

    final generatedConstructorProperties = generateConstructorPropertiesContent(
      className: className,
      entityMap: properties,
      defaultValues: defaultValues,
      allEnumNames: allEnumNames,
      allEnumListNames: allEnumListNames,
      requiredProperties: requiredProperties,
    );

    final generatedProperties = generatePropertiesContent(
      root,
      properties,
      schemas,
      className,
      defaultValues,
      classesWithNullableLists,
      allEnumNames,
      allEnumListNames,
      requiredProperties,
      allClasses,
      basicTypesMap: basicTypesMap,
      allEnumNamesSet: allEnumNamesSet,
    );

    final validatedClassName =
        '${getValidatedClassName(className)}${options.modelPostfix}';

    final copyWithMethod = generateCopyWithContent(
      generatedProperties,
      validatedClassName,
    );

    final getHashContent = generateGetHashContent(
      generatedProperties,
      validatedClassName,
      options,
    );

    final equalsOverride = generateEqualsOverride(
      generatedProperties,
      validatedClassName,
      options,
    );

    final hasToJson =
        options.generateToJsonFor.isEmpty ||
        options.generateToJsonFor.contains(validatedClassName);

    final toStringOverride = options.overrideToString && hasToJson
        ? '''
@override
String toString() => jsonEncode(this);
'''
        : '';

    final fromJson = generatedFromJson(schema, validatedClassName);

    final toJson = generateToJson(schema, validatedClassName);

    final createToJson = generateCreateToJson(schema, validatedClassName);

    final generatedClass =
        '''
@JsonSerializable(explicitToJson: true $createToJson)
class $validatedClassName{
\tconst $validatedClassName($generatedConstructorProperties);\n
\t$fromJson\n
\t$toJson\n
$generatedProperties
\tstatic const fromJsonFactory = _\$${validatedClassName}FromJson;

$equalsOverride

$toStringOverride

$getHashContent
}
$copyWithMethod
''';

    return generatedClass;
  }

  String generatedFromJson(SwaggerSchema schema, String validatedClassName) {
    return 'factory $validatedClassName.fromJson(Map<String, dynamic> json) => _\$${validatedClassName}FromJson(json);';
  }

  String generateToJson(SwaggerSchema schema, String validatedClassName) {
    if (options.generateToJsonFor.isEmpty ||
        options.generateToJsonFor.contains(validatedClassName)) {
      return '''
\tstatic const toJsonFactory = _\$${validatedClassName}ToJson;
\tMap<String, dynamic> toJson() => _\$${validatedClassName}ToJson(this);
''';
    }

    return '';
  }

  String generateCreateToJson(SwaggerSchema schema, String validatedClassName) {
    if (options.generateToJsonFor.isEmpty ||
        options.generateToJsonFor.contains(validatedClassName)) {
      return '';
    }

    return ', createToJson: false';
  }

  List<String> _getRequired(
    SwaggerSchema schema,
    Map<String, SwaggerSchema> schemas, [
    int recursionCount = 10,
    Set<String>? visitedRefs,
  ]) {
    final required = <String>{};
    if (recursionCount == 0) {
      return required.toList();
    }
    final visited = visitedRefs ?? <String>{};
    for (final interface in _getInterfaces(schema)) {
      if (interface.hasRef) {
        final rawRef = interface.ref.getUnformattedRef();
        if (visited.add(rawRef)) {
          final parentSchema =
              schemas[rawRef] ?? schemas[getValidatedClassName(rawRef)];
          if (parentSchema != null) {
            required.addAll(
              _getRequired(parentSchema, schemas, recursionCount - 1, visited),
            );
          }
        }
      }
      required.addAll(interface.required);
    }
    required.addAll(schema.required);
    return required.toList();
  }

  List<SwaggerSchema> _getInterfaces(SwaggerSchema schema) {
    if (schema.allOf.isNotEmpty) {
      return schema.allOf;
    } else if (schema.anyOf.isNotEmpty) {
      return schema.anyOf;
    } else if (schema.oneOf.isNotEmpty) {
      return schema.oneOf;
    }
    return [];
  }

  List<({String type, String name})> _extractGeneratedFields(
    String generatedProperties,
  ) {
    return _generatedFieldRegex
        .allMatches(generatedProperties)
        .map((m) => (type: m.group(1)!.trim(), name: m.group(2)!))
        .toList();
  }

  String generateEqualsOverride(
    String generatedProperties,
    String validatedClassName,
    GeneratorOptions options,
  ) {
    if (!options.overrideEqualsAndHashcode) {
      return '';
    }

    final fields = _extractGeneratedFields(generatedProperties);

    if (fields.isEmpty) {
      return '';
    }

    final checks = fields
        .map(
          (f) =>
              '''
(identical(other.${f.name}, ${f.name}) ||
                const DeepCollectionEquality().equals(other.${f.name}, ${f.name}))
    ''',
        )
        .join(' && ');

    return '''
@override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is $validatedClassName &&
            $checks);
  }
    ''';
  }

  String generateCopyWithContent(
    String generatedProperties,
    String validatedClassName,
  ) {
    final fields = _extractGeneratedFields(generatedProperties);

    if (fields.isEmpty) {
      return '';
    }

    final copyWithParams = fields
        .map((f) {
          var type = f.type;
          if (!type.endsWith('?') && type != kDynamic) {
            type += '?';
          }
          return '$type ${f.name}';
        })
        .join(', ');

    final copyWithWrappedParams = fields
        .map((f) => 'Wrapped<${f.type}>? ${f.name}')
        .join(', ');

    final copyWithBody = fields
        .map((f) => '${f.name}: ${f.name} ?? this.${f.name}')
        .join(',\n');

    final copyWithWrappedBody = fields
        .map(
          (f) =>
              '${f.name}: (${f.name} != null ? ${f.name}.value : this.${f.name})',
        )
        .join(',\n');

    final copyWith =
        '$validatedClassName copyWith({$copyWithParams}) { return $validatedClassName($copyWithBody); }';

    final copyWithWrapped =
        '$validatedClassName copyWithWrapped({$copyWithWrappedParams}) { return $validatedClassName($copyWithWrappedBody); }';

    return 'extension \$${validatedClassName}Extension on $validatedClassName { $copyWith $copyWithWrapped}';
  }

  String generateGetHashContent(
    String generatedProperties,
    String validatedClassName,
    GeneratorOptions options,
  ) {
    if (!options.overrideEqualsAndHashcode) {
      return '';
    }

    final fields = _extractGeneratedFields(generatedProperties);
    final propertiesHash = fields.map(
      (f) => 'const DeepCollectionEquality().hash(${f.name})',
    );

    final allHashComponents = [
      ...propertiesHash,
      'runtimeType.hashCode',
    ].join(' ^\n');

    return '''
@override
int get hashCode =>
$allHashComponents;
''';
  }

  Map<String, SwaggerSchema> _collectAllOfProperties(
    SwaggerSchema schema,
    Map<String, SwaggerSchema> schemas,
    Map<String, SwaggerSchema> allClasses,
    Set<String> visitedRefs,
  ) {
    final result = <String, SwaggerSchema>{};

    for (final entry in schema.allOf) {
      if (entry.hasRef) {
        final rawRef = entry.ref.getUnformattedRef();
        if (visitedRefs.add(rawRef)) {
          final validatedRef = getValidatedClassName(rawRef);
          final target =
              allClasses[rawRef] ??
              allClasses[validatedRef] ??
              schemas[rawRef] ??
              schemas[validatedRef];
          if (target != null) {
            if (target.allOf.isNotEmpty) {
              result.addAll(
                _collectAllOfProperties(
                  target,
                  schemas,
                  allClasses,
                  visitedRefs,
                ),
              );
            } else {
              result.addAll(target.properties);
            }
          }
        }
      }
      if (entry.properties.isNotEmpty) {
        result.addAll(entry.properties);
      }
    }

    result.addAll(schema.properties);
    return result;
  }

  Map<String, SwaggerSchema> getModelProperties(
    SwaggerSchema schema,
    Map<String, SwaggerSchema> schemas,
    Map<String, SwaggerSchema> allClasses,
  ) {
    if (schema.allOf.isEmpty) {
      return schema.properties;
    }

    return _collectAllOfProperties(schema, schemas, allClasses, <String>{});
  }

  Map<String, SwaggerSchema> getRequestBodiesFromRequests(SwaggerRoot root) {
    final paths = root.paths;
    if (paths.isEmpty) {
      return {};
    }

    final result = <String, SwaggerSchema>{};

    paths.forEach((pathKey, path) {
      if (!isPathIncluded(pathKey)) {
        return;
      }

      path.requests.forEach((requestKey, request) {
        if (!supportedRequestTypesSet.contains(requestKey.toLowerCase())) {
          return;
        }

        final content = request.requestBody?.content;
        if (content != null &&
            content.isMultipart != true &&
            content.isUrlencoded != true) {
          final schema = content.schema;
          if (schema != null) {
            if (schema.type == kObject && schema.properties.isNotEmpty) {
              final className = '${pathKey.pascalCase}${requestKey.pascalCase}';

              result[getValidatedClassName(className)] = schema;
            }
          }
        }
      });
    });

    return result;
  }
}

class JsonEnumValue {
  JsonEnumValue({required this.jsonKey, required this.fromJson});

  final String jsonKey;
  final String fromJson;
}
