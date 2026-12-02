import 'package:recase/recase.dart';
import 'package:swagger_dart_code_generator/src/code_generators/constants.dart';
import 'package:swagger_dart_code_generator/src/code_generators/enum_model.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_generator_base.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_requests_generator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v2/swagger_models_generator_v2.dart';
import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request_parameter.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_path.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';

abstract class SwaggerEnumsGenerator extends SwaggerGeneratorBase {
  final GeneratorOptions _options;

  @override
  GeneratorOptions get options => _options;

  static const String defaultEnumValueName = 'swaggerGeneratedUnknown';

  SwaggerEnumsGenerator(this._options);

  String generate({
    required SwaggerRoot root,
    required String fileName,
    required List<EnumModel> allEnums,
    Map<String, String> enumAliases = const {},
  });

  List<EnumModel> generateAllEnums({
    required SwaggerRoot root,
    required String fileName,
  }) {
    final reachable = shouldPruneUnusedSchemas
        ? getReachableSchemas(root)
        : null;

    final rawComponentRequestBodies = <String, SwaggerSchema>{
      ...?root.components?.requestBodies,
    };
    if (reachable != null) {
      rawComponentRequestBodies.removeWhere(
        (key, _) => !reachable.requestBodyKeys.contains(key),
      );
    }

    final requestBodies = <String, SwaggerSchema>{
      ...rawComponentRequestBodies,
      ...SwaggerModelsGeneratorV2(options).getRequestBodiesFromRequests(root),
    };

    final formattedRequestBodies = <String, SwaggerSchema>{};
    requestBodies.forEach((key, value) {
      formattedRequestBodies['$key\$RequestBody'] = value;
    });

    final responses = <String, SwaggerSchema>{...?root.components?.responses};
    if (reachable != null) {
      responses.removeWhere((key, _) => !reachable.responseKeys.contains(key));
    }
    final formattedResponses = <String, SwaggerSchema>{};
    responses.forEach((key, value) {
      formattedResponses['$key\$Response'] = value;
    });

    final allDefinitions = <String, SwaggerSchema>{
      ...?root.components?.schemas,
      ...root.definitions,
    };
    final definitions = <String, SwaggerSchema>{...allDefinitions};
    if (reachable != null) {
      definitions.removeWhere((key, _) => !reachable.schemaKeys.contains(key));
    }

    final enumsFromRequests = generateEnumsContentFromRequests(
      root,
      fileName,
      reachableParameterKeys: reachable?.parameterKeys,
    );
    final enumsFromResponses = generateEnumsFromSchemaMap(
      formattedResponses,
      allDefinitions,
    );
    final enumsFromRequestBodies = generateEnumsFromSchemaMap(
      formattedRequestBodies,
      allDefinitions,
    );

    final enumsFromClasses = definitions.entries
        .map((entry) {
          return generateEnumsFromClasses(
            getValidatedClassName(entry.key.pascalCase),
            entry.value,
            allDefinitions,
          );
        })
        .expand((w) => w)
        .toList();

    final result = [
      ...enumsFromClasses,
      ...enumsFromRequests,
      ...enumsFromResponses,
      ...enumsFromRequestBodies,
    ];

    return result.unique((e) => e.name);
  }

  String generateFromMap(
    SwaggerRoot root,
    String fileName,
    Map<String, SwaggerSchema> definitions,
    Map<String, SwaggerSchema> responses,
    Map<String, SwaggerSchema> requestBodies,
    List<EnumModel> allEnums, {
    Map<String, String> enumAliases = const {},
  }) {
    final typedefLines = <String>[];
    if (options.emitDedupTypedefs && enumAliases.isNotEmpty) {
      for (final entry in enumAliases.entries) {
        final aliasName = getValidatedClassName(entry.key);
        final canonicalName = getValidatedClassName(entry.value);
        if (aliasName != canonicalName) {
          typedefLines.add('typedef $aliasName = $canonicalName;');
        }
      }
    }

    if (allEnums.isEmpty && typedefLines.isEmpty) {
      return '';
    }

    return '''
import 'package:json_annotation/json_annotation.dart';
${allEnums.map((e) => e.toString()).join('\n')}
${typedefLines.join('\n')}
''';
  }

  List<EnumModel> generateEnumsFromSchemaMap(
    Map<String, SwaggerSchema> map, [
    Map<String, SwaggerSchema> schemas = const {},
  ]) {
    if (map.isEmpty) {
      return [];
    }

    return map.entries
        .map<List<EnumModel>>((entry) {
          return generateEnumsFromClasses(
            getValidatedClassName(entry.key.pascalCase),
            entry.value,
            schemas,
          );
        })
        .expand((w) => w)
        .toList();
  }

  List<EnumModel> generateEnumsContentFromRequests(
    SwaggerRoot swaggerRoot,
    String fileName, {
    Set<String>? reachableParameterKeys,
  }) {
    final result = <EnumModel>[];

    final definedParameters = <String, SwaggerRequestParameter>{
      ...swaggerRoot.parameters,
      ...?swaggerRoot.components?.parameters,
    };

    final schemasMap = <String, SwaggerSchema>{
      ...?swaggerRoot.components?.schemas,
      ...swaggerRoot.definitions,
    };

    definedParameters.forEach((key, swaggerRequestParameter) {
      if (reachableParameterKeys != null &&
          !reachableParameterKeys.contains(key)) {
        return;
      }
      final effectiveSchema = resolveEffectiveParameterSchema(
        swaggerRequestParameter.schema,
      );
      final enumValues = extractParameterEnumValues(
        swaggerRequestParameter,
        effectiveSchema,
      );

      final enumNames = (effectiveSchema?.enumNames?.isNotEmpty == true)
          ? effectiveSchema!.enumNames!
          : (effectiveSchema?.items?.enumNames?.isNotEmpty == true)
          ? effectiveSchema!.items!.enumNames!
          : (swaggerRequestParameter.schema?.enumNames ?? <String>[]);

      final isInteger =
          kIntegerTypesSet.contains(effectiveSchema?.type) ||
          kIntegerTypesSet.contains(effectiveSchema?.items?.type) ||
          kIntegerTypesSet.contains(swaggerRequestParameter.schema?.type) ||
          kIntegerTypesSet.contains(swaggerRequestParameter.items?.type) ||
          kIntegerTypesSet.contains(swaggerRequestParameter.type) ||
          (swaggerRequestParameter.enumValuesObj.isNotEmpty &&
              swaggerRequestParameter.enumValuesObj.first is int);

      if (enumValues.isNotEmpty && !schemasMap.containsKey(key)) {
        final enumContent = EnumModel(
          name: getValidatedClassName(key),
          values: enumValues,
          enumNames: enumNames,
          isInteger: isInteger,
        );

        result.add(enumContent);
      }
    });

    swaggerRoot.paths.forEach((String path, SwaggerPath swaggerPath) {
      if (!isPathIncluded(path)) {
        return;
      }

      swaggerPath.requests.forEach((
        String requestType,
        SwaggerRequest swaggerRequest,
      ) {
        final successResponses = SwaggerRequestsGenerator.getSucceedResponses(
          responses: swaggerRequest.responses,
        );

        for (final successResponse in successResponses) {
          final successResponseSchema =
              successResponse.schema ?? successResponse.content?.schema;

          if (successResponseSchema != null) {
            final responseEnums = generateEnumsFromSchemaMap({
              '${path.pascalCase}${requestType.pascalCase}\$$kResponse':
                  successResponseSchema,
            }, schemasMap);
            result.addAll(responseEnums);
          }
        }

        final parameters = [
          ...swaggerPath.parameters,
          ...swaggerRequest.parameters,
        ];

        if (parameters.isEmpty) {
          return;
        }

        for (final rawParameter in parameters) {
          final refKey = rawParameter.ref.isNotEmpty
              ? rawParameter.ref.getUnformattedRef()
              : '';
          if (refKey.isNotEmpty &&
              definedParameters.containsKey(refKey) &&
              !schemasMap.containsKey(refKey)) {
            continue;
          }

          final swaggerRequestParameter = refKey.isNotEmpty
              ? (definedParameters[refKey] ?? rawParameter)
              : rawParameter;

          final name = generateRequestEnumName(
            path,
            requestType,
            swaggerRequestParameter.name,
          );

          final effectiveSchema = resolveEffectiveParameterSchema(
            swaggerRequestParameter.schema,
          );
          final enumValues = extractParameterEnumValues(
            swaggerRequestParameter,
            effectiveSchema,
          );

          final enumNames = (effectiveSchema?.enumNames?.isNotEmpty == true)
              ? effectiveSchema!.enumNames!
              : (effectiveSchema?.items?.enumNames?.isNotEmpty == true)
              ? effectiveSchema!.items!.enumNames!
              : (swaggerRequestParameter.schema?.enumNames ?? <String>[]);

          final isInteger =
              kIntegerTypesSet.contains(effectiveSchema?.type) ||
              kIntegerTypesSet.contains(effectiveSchema?.items?.type) ||
              kIntegerTypesSet.contains(swaggerRequestParameter.schema?.type) ||
              kIntegerTypesSet.contains(swaggerRequestParameter.items?.type) ||
              kIntegerTypesSet.contains(swaggerRequestParameter.type) ||
              (swaggerRequestParameter.enumValuesObj.isNotEmpty &&
                  swaggerRequestParameter.enumValuesObj.first is int);

          if (enumValues.isNotEmpty) {
            final enumContent = EnumModel(
              name: name,
              values: enumValues,
              enumNames: enumNames,
              isInteger: isInteger,
            );

            result.add(enumContent);
          }
        }
      });
    });

    return result;
  }

  List<EnumModel> generateEnumsContentFromModelProperties(
    Map<String, SwaggerSchema> map,
    String className,
  ) {
    if (map.isEmpty) {
      return [];
    }

    final generatedEnumsContent = <EnumModel>[];

    for (final entry in map.entries) {
      final key = entry.key;
      final propSchema = entry.value.unwrappedNullableUnion ?? entry.value;

      final properties = <String, SwaggerSchema>{
        ...propSchema.properties,
        ...?propSchema.items?.properties,
      };

      if (properties.isNotEmpty) {
        final isListProperty = propSchema.items?.properties.isNotEmpty == true;

        generatedEnumsContent.addAll(
          generateEnumsContentFromModelProperties(
            properties,
            '$className\$${key.pascalCase}${isListProperty ? '\$Item' : ''}',
          ),
        );
      }

      if (propSchema.isEnum ||
          propSchema.isListEnum ||
          propSchema.type.isNotEmpty) {
        final enumModel = generateEnumContentIfPossible(
          propSchema,
          generateEnumName(className, key),
        );

        if (enumModel != null) {
          generatedEnumsContent.add(enumModel);
        }
      }
    }

    return generatedEnumsContent;
  }

  bool isIntegerEnum(SwaggerSchema map) {
    if (kIntegerTypesSet.contains(map.type)) {
      return true;
    }

    final enumValues = map.enumValuesObj;

    return enumValues.isNotEmpty && enumValues.first is int;
  }

  EnumModel? generateEnumContentIfPossible(
    SwaggerSchema schema,
    String enumName,
  ) {
    final unwrapped = schema.unwrappedNullableUnion ?? schema;
    enumName = getValidatedClassName(enumName);

    if (unwrapped.isEnum) {
      final enumValues = unwrapped.enumValues;
      final enumNames = unwrapped.enumNames ?? [];
      final isInteger = isIntegerEnum(unwrapped);

      return EnumModel(
        name: enumName,
        values: enumValues,
        enumNames: enumNames,
        isInteger: isInteger,
      );
    } else if (unwrapped.items != null) {
      return generateEnumContentIfPossible(unwrapped.items!, enumName);
    } else {
      return null;
    }
  }

  Map<String, SwaggerSchema> _collectAllOfEnumProperties(
    SwaggerSchema schema,
    Map<String, SwaggerSchema> schemas,
    Set<String> visited,
  ) {
    final result = <String, SwaggerSchema>{};

    for (final entry in schema.allOf) {
      if (entry.hasRef) {
        final refKey = entry.ref.getUnformattedRef();
        if (visited.add(refKey)) {
          final target =
              schemas[refKey] ?? schemas[getValidatedClassName(refKey)];
          if (target != null) {
            result.addAll(
              _collectAllOfEnumProperties(target, schemas, visited),
            );
          }
        }
      }
      result.addAll(entry.properties);
    }

    result.addAll(schema.properties);
    return result;
  }

  List<EnumModel> generateEnumsFromClasses(
    String className,
    SwaggerSchema schema,
    Map<String, SwaggerSchema> schemas,
  ) {
    final unwrapped = schema.unwrappedNullableUnion ?? schema;

    if (unwrapped.isEnum) {
      final enumModel = generateEnumContentIfPossible(unwrapped, className);

      return enumModel == null ? [] : [enumModel];
    }

    if (unwrapped.items != null) {
      if (unwrapped.items!.isEnum) {
        final enumModel = generateEnumContentIfPossible(
          unwrapped.items!,
          className,
        );
        return enumModel == null ? [] : [enumModel];
      }

      if (unwrapped.items?.properties.isNotEmpty == true) {
        return generateEnumsContentFromModelProperties(
          unwrapped.items!.properties,
          '$className\$Item',
        );
      }

      final enumModel = generateEnumContentIfPossible(
        unwrapped.items!,
        className,
      );

      return enumModel == null ? [] : [enumModel];
    }

    final Map<String, SwaggerSchema> properties;

    if (unwrapped.allOf.isNotEmpty) {
      properties = _collectAllOfEnumProperties(unwrapped, schemas, <String>{});
    } else {
      properties = unwrapped.properties;
    }

    if (properties.isEmpty) {
      return [];
    }

    return generateEnumsContentFromModelProperties(properties, className);
  }
}

extension Unique<E, Id> on List<E> {
  List<E> unique([Id Function(E element)? id, bool inplace = true]) {
    final ids = <Id>{};
    var list = inplace ? this : List<E>.from(this);
    list.retainWhere((x) => ids.add(id != null ? id(x) : x as Id));
    return list;
  }
}
