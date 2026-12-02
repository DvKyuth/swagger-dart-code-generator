import 'package:code_builder/code_builder.dart';
import 'package:collection/collection.dart';
import 'package:recase/recase.dart';
import 'package:swagger_dart_code_generator/src/code_generators/enum_model.dart';
import 'package:swagger_dart_code_generator/src/code_generators/generic_wrapper_analyzer.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_generator_base.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_models_generator.dart';
import 'package:swagger_dart_code_generator/src/exception_words.dart';
import 'package:swagger_dart_code_generator/src/extensions/parameter_extensions.dart';
import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request_parameter.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_response.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_path.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';

import 'constants.dart';

class SwaggerRequestsGenerator extends SwaggerGeneratorBase {
  final GeneratorOptions _options;

  @override
  GeneratorOptions get options => _options;

  SwaggerRequestsGenerator(this._options);

  static final RegExp _bodyAnnotationRegex = RegExp(r'symbol=Body');
  static final RegExp _partAnnotationRegex = RegExp(r'symbol=Part');
  static final RegExp _headerAnnotationRegex = RegExp(r'symbol=Header');
  static final RegExp _trailingListGenericRegex = RegExp(r'>\??$');
  static final RegExp _whitespaceNewlineRegex = RegExp(r'[\n\r\t]');
  static final RegExp _validIdentifierRegex = RegExp(
    r'^[a-zA-Z_$][a-zA-Z0-9_$]*$',
  );

  Map<String, SwaggerSchema> _allSchemasFor(SwaggerRoot root) =>
      _cachedAllSchemas.isNotEmpty ? _cachedAllSchemas : root.allSchemas;

  Map<String, SwaggerSchema> _cachedAllSchemas = const {};
  Map<String, SwaggerSchema> _cachedSchemaDefinitions = const {};
  Map<String, SwaggerRequestParameter> _cachedDefinedParameters = const {};
  Set<String> _cachedEnumSchemaRefs = const {};
  Set<String> _cachedNonClassModelTypes = const {};
  Set<String> _cachedScalarTypes = const {};
  GenericWrapperAnalysis _cachedGenericWrappers = GenericWrapperAnalysis.empty;

  void _initCaches(
    SwaggerRoot root, {
    List<EnumModel> allEnums = const [],
    GenericWrapperAnalysis? genericWrappers,
  }) {
    _cachedSchemaDefinitions = <String, SwaggerSchema>{
      ...root.definitions,
      ...?root.components?.schemas,
    };

    _cachedAllSchemas = <String, SwaggerSchema>{
      ..._cachedSchemaDefinitions,
      ...?root.components?.responses,
      ...?root.components?.requestBodies,
    };

    _cachedDefinedParameters = <String, SwaggerRequestParameter>{
      ...root.parameters,
      ...?root.components?.parameters,
    };

    final enumRefs = <String>{};
    final nonClassTypes = <String>{};

    _cachedSchemaDefinitions.forEach((key, schema) {
      if (schema.isEnum) {
        enumRefs.add(key);
        enumRefs.add(key.getRef());
        enumRefs.add(getValidatedClassName(key));
      }

      if (schema.isEnum ||
          schema.isListEnum ||
          schema.ref.isNotEmpty ||
          kBasicSwaggerTypesSet.contains(schema.type.toLowerCase()) ||
          schema.anyOf.isNotEmpty ||
          schema.type == kArray ||
          (schema.type == kObject &&
              schema.properties.isEmpty &&
              schema.allOf.isEmpty &&
              schema.hasAdditionalProperties)) {
        nonClassTypes.add(key);
        nonClassTypes.add(getValidatedClassName(key));
        if (options.modelPostfix.isNotEmpty) {
          nonClassTypes.add(
            '${getValidatedClassName(key)}${options.modelPostfix}',
          );
        }
      }
    });

    _cachedEnumSchemaRefs = enumRefs;
    _cachedNonClassModelTypes = nonClassTypes;
    _cachedScalarTypes = options.scalars.values.map((s) => s.type).toSet();
    _cachedGenericWrappers =
        genericWrappers ??
        analyzeGenericWrappers(
          root: root,
          options: options,
          getValidatedClassName: getValidatedClassName,
          enumNames: allEnums.map((e) => e.name).toSet(),
          reachableSchemaKeys: shouldPruneUnusedSchemas
              ? getReachableSchemas(root).schemaKeys
              : null,
        );
  }

  String generate({
    required SwaggerRoot swaggerRoot,
    required String className,
    required String fileName,
    required List<EnumModel> allEnums,
    GenericWrapperAnalysis? genericWrappers,
  }) {
    _initCaches(
      swaggerRoot,
      allEnums: allEnums,
      genericWrappers: genericWrappers,
    );
    final service = _generateService(
      swaggerRoot,
      allEnums,
      className,
      fileName,
    );

    return service.accept(DartEmitter()).toString();
  }

  Class _generateService(
    SwaggerRoot swaggerRoot,
    List<EnumModel> allEnums,
    String className,
    String fileName,
  ) {
    final allMethodsContent = _getAllMethodsContent(
      swaggerRoot: swaggerRoot,
      allEnums: allEnums,
    );

    final resolvedServerUrl = swaggerRoot.servers.isNotEmpty
        ? swaggerRoot.servers.first.resolvedUrl
        : null;

    final chopperClient = getChopperClientContent(
      className,
      swaggerRoot.host,
      swaggerRoot.basePath,
      serverUrl: resolvedServerUrl,
      schemes: swaggerRoot.schemes,
    );

    final classResult = Class(
      (c) => c
        ..methods.addAll([
          _generateCreateMethod(className, chopperClient),
          ...allMethodsContent,
        ])
        ..extend = Reference(kChopperService)
        ..docs.add(kServiceHeader)
        ..annotations.add(refer(kChopperApi).call([]))
        ..abstract = true
        ..name = className,
    );

    return classResult;
  }

  Method _generateCreateMethod(String className, String body) {
    return Method(
      (m) => m
        ..returns = Reference(className)
        ..name = 'create'
        ..static = true
        ..optionalParameters.add(
          Parameter(
            (p) => p
              ..named = true
              ..type = Reference('ChopperClient?')
              ..name = 'client',
          ),
        )
        ..optionalParameters.add(
          Parameter(
            (p) => p
              ..named = true
              ..type = Reference('http.Client?')
              ..name = 'httpClient',
          ),
        )
        ..optionalParameters.add(
          Parameter(
            (p) => p
              ..named = true
              ..type = Reference('Authenticator?')
              ..name = 'authenticator',
          ),
        )
        ..optionalParameters.add(
          Parameter(
            (p) => p
              ..named = true
              ..type = Reference('ErrorConverter?')
              ..name = 'errorConverter',
          ),
        )
        ..optionalParameters.add(
          Parameter(
            (p) => p
              ..named = true
              ..type = Reference('Converter?')
              ..name = 'converter',
          ),
        )
        ..optionalParameters.add(
          Parameter(
            (p) => p
              ..named = true
              ..type = Reference('Uri?')
              ..name = 'baseUrl',
          ),
        )
        ..optionalParameters.add(
          Parameter(
            (p) => p
              ..named = true
              ..type = Reference('List<Interceptor>?')
              ..name = 'interceptors',
          ),
        )
        ..body = Code(body),
    );
  }

  List<Method> _getAllMethodsContent({
    required SwaggerRoot swaggerRoot,
    required List<EnumModel> allEnums,
  }) {
    final methods = <Method>[];
    final usedMethodNames = <String>{};
    final allEnumNamesSet = allEnums.map((e) => e.name).toSet();

    final overridesByUrl = <String, Map<String, ResponseOverrideValueMap>>{};
    for (final override in options.responseOverrideValueMap) {
      final methodKey = override.method.toLowerCase();
      overridesByUrl.putIfAbsent(methodKey, () => {})[override.url] = override;
    }

    final effectiveBasePath = _resolveBasePath(swaggerRoot);

    swaggerRoot.paths.forEach((String path, SwaggerPath swaggerPath) {
      if (!isPathIncluded(path)) {
        return;
      }

      swaggerPath.requests.forEach((
        String requestType,
        SwaggerRequest swaggerRequest,
      ) {
        final lowerRequestType = requestType.toLowerCase();
        if (lowerRequestType == kRequestTypeOptions) {
          return;
        }

        var methodName = _getRequestMethodName(
          requestType: requestType,
          swaggerRequest: swaggerRequest,
          path: path,
        );
        while (!usedMethodNames.add(methodName)) {
          methodName = '$methodName\$';
        }

        final effectiveRequestBody = _resolveRequestBody(
          swaggerRequest.requestBody,
          swaggerRoot,
        );

        methods.addAll(
          _buildOperationMethods(
            methodName: methodName,
            usedMethodNames: usedMethodNames,
            path: path,
            annotationPath:
                effectiveBasePath.isNotEmpty && options.addBasePathToRequests
                ? _joinUrlPath(effectiveBasePath, path)
                : path,
            requestType: requestType,
            lowerRequestType: lowerRequestType,
            swaggerPath: swaggerPath,
            swaggerRequest: swaggerRequest,
            requestBody: effectiveRequestBody,
            content: effectiveRequestBody?.content,
            swaggerRoot: swaggerRoot,
            allEnums: allEnums,
            allEnumNamesSet: allEnumNamesSet,
            overridesByUrl: overridesByUrl,
          ),
        );
      });
    });

    return methods;
  }

  List<Method> _buildOperationMethods({
    required String methodName,
    required Set<String> usedMethodNames,
    required String path,
    required String annotationPath,
    required String requestType,
    required String lowerRequestType,
    required SwaggerPath swaggerPath,
    required SwaggerRequest swaggerRequest,
    required RequestBody? requestBody,
    required RequestContent? content,
    required SwaggerRoot swaggerRoot,
    required List<EnumModel> allEnums,
    required Set<String> allEnumNamesSet,
    required Map<String, Map<String, ResponseOverrideValueMap>> overridesByUrl,
    bool isCompanion = false,
  }) {
    final jsonEncodedParts = <String>{};
    final effectiveBody = requestBody == null
        ? null
        : RequestBody(
            content: content,
            ref: isCompanion ? '' : requestBody.ref,
            isRequired: requestBody.isRequired,
          );
    final effectiveRequest = SwaggerRequest(
      summary: swaggerRequest.summary,
      description: swaggerRequest.description,
      operationId: swaggerRequest.operationId,
      consumes: swaggerRequest.consumes,
      responses: swaggerRequest.responses,
      parameters: swaggerRequest.parameters,
      requestBody: effectiveBody,
      deprecated: swaggerRequest.deprecated,
      security: swaggerRequest.security,
    );

    final parameters = _getAllParameters(
      swaggerRequest: effectiveRequest,
      ignoreHeaders: options.ignoreHeaders,
      modelPostfix: options.modelPostfix,
      swaggerPath: swaggerPath,
      allEnums: allEnums,
      allEnumNamesSet: allEnumNamesSet,
      path: path,
      requestType: requestType,
      root: swaggerRoot,
      jsonEncodedParts: jsonEncodedParts,
    );

    final overwrittenResponses = <String, ResponseOverrideValueMap>{
      ...?overridesByUrl[''],
      ...?overridesByUrl[lowerRequestType],
    };

    final returnTypeName = _getReturnTypeName(
      responses: swaggerRequest.responses,
      path: path,
      methodName: methodName,
      method: requestType,
      modelPostfix: options.modelPostfix,
      swaggerRoot: swaggerRoot,
      overwrittenResponses: overwrittenResponses,
    );

    final returnGenericType = resolveWrapperOrNull(
      returnTypeName,
      _cachedGenericWrappers,
    );
    final effectiveReturnTypeName =
        returnGenericType?.toDartType() ?? returnTypeName;

    final String returns;

    if (options.customReturnType.isNotEmpty) {
      final innerResponseType = effectiveReturnTypeName.isEmpty
          ? 'dynamic'
          : effectiveReturnTypeName;

      returns = '${options.customReturnType}<$innerResponseType>';
    } else {
      returns = effectiveReturnTypeName.isEmpty
          ? kFutureResponse
          : effectiveReturnTypeName.asFutureResponse();
    }

    final isSwagger2Multipart = _isSwagger2Multipart(
      effectiveRequest,
      swaggerPath,
      swaggerRoot,
    );
    final isSwagger2Urlencoded =
        !isSwagger2Multipart &&
        _isSwagger2Urlencoded(effectiveRequest, swaggerPath, swaggerRoot);

    final isMultipart =
        content?.isMultipart == true ||
        isSwagger2Multipart ||
        parameters.any(
          (p) => p.annotations.any(
            (p0) => _partAnnotationRegex.hasMatch(p0.code.toString()),
          ),
        );

    final isUrlencoded =
        !isMultipart && (content?.isUrlencoded == true || isSwagger2Urlencoded);

    final isRawBinary =
        !isMultipart && !isUrlencoded && content?.isBinary == true;
    final rawContentType = isRawBinary && content!.mediaType.isNotEmpty
        ? content.mediaType
        : '';

    final hasBodyParameter =
        swaggerRequest.parameters.any((p) => p.inParameter == kBody) ||
        (effectiveBody != null && !isMultipart && !isUrlencoded);

    final hasOptionalBody =
        ['post', 'put', 'patch'].contains(lowerRequestType) &&
        !hasBodyParameter;

    final comments = _getCommentsForMethod(
      methodDescription: swaggerRequest.summary.isNotEmpty
          ? swaggerRequest.summary
          : swaggerRequest.description,
      parameters: [...swaggerPath.parameters, ...swaggerRequest.parameters],
      componentsParameters: _cachedDefinedParameters,
    );

    final method = Method(
      (m) => m
        ..optionalParameters.addAll(parameters)
        ..docs.addAll(comments.isEmpty ? const [] : [comments])
        ..name = methodName
        ..annotations.addAll(
          _getMethodAnnotation(
            requestType: requestType,
            path: annotationPath,
            hasOptionalBody: hasOptionalBody,
            isMultipart: isMultipart,
            isUrlencoded: isUrlencoded,
            rawContentType: rawContentType,
            isDeprecated: swaggerRequest.deprecated,
            includeNullQueryVars: options.includeNullQueryVars,
          ),
        )
        ..returns = Reference(returns),
    );

    final allModels = options.withConverter
        ? _getAllMethodModels(swaggerRoot, effectiveRequest, returnTypeName)
        : const <String>[];

    final privateMethod = _getPrivateMethod(
      method,
      jsonEncodedParts: jsonEncodedParts,
    );
    final publicMethod = _getPublicMethod(
      method,
      allModels,
      swaggerRequest.deprecated,
      jsonEncodedParts: jsonEncodedParts,
      returnGenericType: returnGenericType,
    );
    final result = <Method>[publicMethod, privateMethod];

    if (!isCompanion &&
        requestBody != null &&
        requestBody.additionalContents.isNotEmpty) {
      for (final extraContent in requestBody.additionalContents) {
        final suffix = extraContent.isMultipart == true
            ? 'Multipart'
            : extraContent.isBinary == true
            ? 'Binary'
            : 'Form';
        var companionName = '$methodName$suffix';
        while (!usedMethodNames.add(companionName)) {
          companionName = '$companionName\$';
        }
        result.addAll(
          _buildOperationMethods(
            methodName: companionName,
            usedMethodNames: usedMethodNames,
            path: path,
            annotationPath: annotationPath,
            requestType: requestType,
            lowerRequestType: lowerRequestType,
            swaggerPath: swaggerPath,
            swaggerRequest: swaggerRequest,
            requestBody: requestBody,
            content: extraContent,
            swaggerRoot: swaggerRoot,
            allEnums: allEnums,
            allEnumNamesSet: allEnumNamesSet,
            overridesByUrl: overridesByUrl,
            isCompanion: true,
          ),
        );
      }
    }

    return result;
  }

  List<String> _getAllMethodModels(
    SwaggerRoot root,
    SwaggerRequest request,
    String response,
  ) {
    final results = <String>[];
    final allSchemas = _allSchemasFor(root);

    ///Models from parameters
    for (var parameter in request.parameters) {
      final ref = parameter.anyRef;

      if (ref.isNotEmpty) {
        final schema = allSchemas[ref.getUnformattedRef()];

        if (schema?.type == kArray) {
          if (schema?.items?.ref.isNotEmpty == true) {
            final ref = schema!.items!.ref;

            final itemSchema = allSchemas[ref.getUnformattedRef()];

            if (itemSchema?.enumValues.isNotEmpty == true) {
              continue;
            }

            final itemType = getValidatedClassName(ref.getUnformattedRef());
            results.add(itemType);
          } else {
            final itemsType = schema?.items?.type;

            if (!kBasicTypesSet.contains(itemsType) &&
                schema?.items?.properties != null) {
              final itemClassName = '${response.replaceAll('?', '')}\$Item';

              results.add(itemClassName);
            }
          }
        }

        if (schema == null || schema.type != kObject) {
          continue;
        }

        results.add(ref.getRef());
      }
    }

    if (request.requestBody != null) {
      final refs = [
        request.requestBody?.ref,
        request.requestBody?.content?.schema?.ref,
      ];

      final ref =
          refs.firstWhereOrNull((element) => element?.isNotEmpty == true) ?? '';

      final refName = ref.getUnformattedRef();

      final schema = allSchemas[refName] ?? allSchemas['$refName\$RequestBody'];

      if (schema?.type == kArray) {
        if (schema?.items?.ref.isNotEmpty == true) {
          final ref = schema!.items!.ref;
          final itemType = getValidatedClassName(ref.getUnformattedRef());
          results.add(itemType);
        } else {
          final itemsType = schema?.items?.type ?? '';

          if (!kBasicTypesSet.contains(itemsType) &&
              itemsType != 'object' &&
              schema?.items?.properties != null &&
              !itemsType.startsWith('List<')) {
            final itemClassName = '$itemsType\$Item';

            results.add(itemClassName);
          }
        }
      }
    }

    //Models from responses
    final successResponses = getSucceedResponses(responses: request.responses);
    for (final successResponse in successResponses) {
      final responseRef = successResponse.anyRef;

      if (responseRef.isNotEmpty) {
        final schema = allSchemas[responseRef.getUnformattedRef()];

        if (schema?.type == kArray) {
          if (schema?.items?.ref.isNotEmpty == true) {
            final ref = schema!.items!.ref;
            final itemType = getValidatedClassName(ref.getUnformattedRef());
            results.add(itemType);
          } else {
            final itemsType = schema?.items?.type;

            if (!kBasicTypesSet.contains(itemsType) &&
                schema?.items?.properties != null) {
              final itemClassName = '$response\$Item';

              results.add(itemClassName);
            }
          }
        } else {
          if (!response.startsWith('$kMap<')) {
            final neededResponse = response.removeListOrStream();

            if (_isValidModelName(neededResponse)) {
              results.add(getValidatedClassName(neededResponse));
            }
          }
        }
      } else if (successResponse.schema?.properties.isNotEmpty == true) {
        results.add(response);
      } else if (successResponse.content?.schema?.properties.isNotEmpty ==
          true) {
        results.add(response);
      } else if (successResponse.content?.schema?.allOf.isNotEmpty == true &&
          successResponse.content?.schema?.title.isNotEmpty == true) {
        results.add(response);
      }
    }

    return results.where(_isValidModelName).toList();
  }

  bool _isValidModelName(String modelName) {
    final normalized = modelName.replaceAll('?', '').trim();
    final binaryBaseType = options.binaryFileType.replaceAll('?', '').trim();
    if (normalized.isEmpty ||
        kBasicTypesSet.contains(normalized) ||
        normalized == kDateTimeType ||
        normalized == kDynamic ||
        normalized == 'void' ||
        normalized == 'Uint8List' ||
        normalized == 'MultipartFile' ||
        normalized.endsWith('.MultipartFile') ||
        normalized == binaryBaseType ||
        normalized.startsWith('$kMap<') ||
        normalized.startsWith('List<') ||
        normalized.startsWith('Stream<') ||
        normalized.startsWith('enums.') ||
        normalized.contains('<') ||
        _cachedScalarTypes.contains(normalized) ||
        _cachedNonClassModelTypes.contains(normalized)) {
      return false;
    }
    return true;
  }

  Method _getPrivateMethod(
    Method method, {
    Set<String> jsonEncodedParts = const {},
  }) {
    final parameters = method.optionalParameters.map((p) {
      Parameter result = p;
      final typeSymbol = p.type?.symbol ?? '';

      if (p.annotations.any((a) => a.code.toString().contains('PartFileMap'))) {
        result = result.rebuild(
          (b) => b
            ..type = Reference('List<PartValueFile>')
            ..required = true,
        );
      } else if (jsonEncodedParts.contains(p.name)) {
        final isNullable = typeSymbol.endsWith('?');
        result = result.copyWith(
          type: Reference(isNullable ? 'String?' : 'String'),
        );
      }

      if (typeSymbol.startsWith('enums.')) {
        if (p.annotations.any(
          (p0) => _bodyAnnotationRegex.hasMatch(p0.code.toString()),
        )) {
          result = result.copyWith(type: Reference('dynamic'));
        } else {
          result = result.copyWith(type: Reference('String?'));
        }
      }

      if (p.annotations.firstOrNull != null &&
          _headerAnnotationRegex.hasMatch(
            p.annotations.first.code.toString(),
          )) {
        if (typeSymbol.startsWith('List<')) {
          result = result.copyWith(type: Reference('Iterable<String>?'));
        } else {
          result = result.copyWith(type: Reference('String?'));
        }
      }

      if (typeSymbol.startsWith('List')) {
        final listType = typeSymbol.removeListOrStream();

        if (listType.startsWith('enums.')) {
          if (p.annotations.any(
            (p0) => _bodyAnnotationRegex.hasMatch(p0.code.toString()),
          )) {
            result = result.copyWith(type: Reference('dynamic'));
          } else {
            result = result.copyWith(type: Reference('List<Object?>?'));
          }
        }
      }

      return result;
    });

    return Method(
      (m) => m
        ..optionalParameters.addAll(parameters)
        ..docs.addAll(method.docs)
        ..name = '_${method.name}'
        ..annotations.addAll(method.annotations)
        ..returns = method.returns,
    );
  }

  Method _getPublicMethod(
    Method method,
    List<String> allModels,
    bool isDeprecated, {
    Set<String> jsonEncodedParts = const {},
    GenericTypeRef? returnGenericType,
  }) {
    final parameters = method.optionalParameters.map(
      (p) => p.copyWith(annotations: []),
    );

    return Method(
      (m) => m
        ..optionalParameters.addAll(parameters)
        ..docs.addAll(method.docs)
        ..name = method.name
        ..returns = method.returns
        ..annotations.addAll([if (isDeprecated) refer('deprecated')])
        ..body = _generatePublicMethodCode(
          method.optionalParameters,
          method.name!,
          allModels,
          jsonEncodedParts: jsonEncodedParts,
          returnGenericType: returnGenericType,
        ),
    );
  }

  Code _generatePublicMethodCode(
    Iterable<Parameter> parameters,
    String publicMethodName,
    List<String> allModels, {
    Set<String> jsonEncodedParts = const {},
    GenericTypeRef? returnGenericType,
  }) {
    final parametersListString = parameters
        .map((p) {
          final typeSymbol = p.type?.symbol ?? '';

          if (p.annotations.any(
            (a) => a.code.toString().contains('PartFileMap'),
          )) {
            final isNullable = typeSymbol.endsWith('?');
            return isNullable
                ? '${p.name} : ${p.name} == null ? const <PartValueFile>[] : ${p.name}!.entries.map((e) => PartValueFile<dynamic>(e.key, e.value)).toList()'
                : '${p.name} : ${p.name}.entries.map((e) => PartValueFile<dynamic>(e.key, e.value)).toList()';
          }

          if (jsonEncodedParts.contains(p.name)) {
            final isNullable = typeSymbol.endsWith('?');
            return isNullable
                ? '${p.name} : ${p.name} == null ? null : jsonEncode(${p.name})'
                : '${p.name} : jsonEncode(${p.name})';
          }

          if (typeSymbol.startsWith('enums.')) {
            final isBodyParam = p.annotations.any(
              (a) => _bodyAnnotationRegex.hasMatch(a.code.toString()),
            );
            return isBodyParam
                ? '${p.name} : ${p.name}?.value'
                : '${p.name} : ${p.name}?.value?.toString()';
          }

          if (p.annotations.firstOrNull != null &&
              _headerAnnotationRegex.hasMatch(
                p.annotations.first.code.toString(),
              )) {
            if (typeSymbol.startsWith('List<')) {
              return '${p.name} : ${p.name}?.map((e) => e.toString())';
            }
            return '${p.name} : ${p.name}?.toString()';
          }

          if (typeSymbol.startsWith('List<enums.')) {
            final inner = typeSymbol
                .replaceFirst('List<enums.', '')
                .replaceAll(_trailingListGenericRegex, '');
            final name = inner.camelCase;

            return '${p.name} : ${p.name} == null ? null : ${name}ListToJson(${p.name})';
          }

          return '${p.name} : ${p.name}';
        })
        .join(', ');

    final allModelsBuffer = StringBuffer();
    final seenRegistrations = <String>{};

    if (returnGenericType != null) {
      final regLines = <String>[];
      returnGenericType.collectRegistrations(regLines, seenRegistrations);
      for (final line in regLines) {
        allModelsBuffer.writeln(line);
      }
    }

    for (final model in allModels.toSet()) {
      final validatedName = getValidatedClassName(model);
      if (resolveWrapperOrNull(validatedName, _cachedGenericWrappers) != null ||
          resolveWrapperOrNull(model, _cachedGenericWrappers) != null) {
        continue;
      }
      if (_isValidModelName(validatedName) &&
          seenRegistrations.add('model:$validatedName')) {
        allModelsBuffer.writeln(
          'generatedMapping.putIfAbsent($validatedName, () => $validatedName.fromJsonFactory);',
        );
      }
    }

    return Code(
      '${allModelsBuffer.toString()}\nreturn _$publicMethodName($parametersListString);',
    );
  }

  List<Expression> _getMethodAnnotation({
    required String requestType,
    required String path,
    required bool hasOptionalBody,
    required bool isMultipart,
    required bool isUrlencoded,
    String rawContentType = '',
    required bool isDeprecated,
    required bool includeNullQueryVars,
  }) {
    final result = [
      if (isDeprecated) refer('deprecated'),
      refer(requestType.toUpperCase()).call([], {
        kPath: literalString(path),
        if (hasOptionalBody && !isUrlencoded && !isMultipart)
          'optionalBody': refer(true.toString()),
        if (isUrlencoded)
          'headers': refer('{contentTypeKey: formEncodedHeaders}')
        else if (rawContentType.isNotEmpty && !isMultipart)
          'headers': refer('{contentTypeKey: \'$rawContentType\'}'),
        if (includeNullQueryVars) kIncludeNullQueryVars: refer(true.toString()),
      }),
      if (isUrlencoded)
        refer(kFactoryConverter.pascalCase).call([], {
          'request': refer('FormUrlEncodedConverter.requestFactory'),
        }),
      if (isMultipart) refer(kMultipart.pascalCase).call([], {}),
    ];

    return result;
  }

  String _getCommentsForMethod({
    required String methodDescription,
    required List<SwaggerRequestParameter> parameters,
    required Map<String, SwaggerRequestParameter> componentsParameters,
  }) {
    final parametersComments = parameters
        .map(
          (SwaggerRequestParameter parameter) =>
              _createSummaryParameters(parameter, componentsParameters),
        )
        .where((element) => element.isNotEmpty);

    final trimmed = methodDescription
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .trim();

    final lines = <String>[
      if (trimmed.isNotEmpty) '///${trimmed.split('\n').join('\n///')}',
      ...parametersComments,
    ];

    return lines.join('\n');
  }

  String _createSummaryParameters(
    SwaggerRequestParameter parameter,
    Map<String, SwaggerRequestParameter> componentsParameters,
  ) {
    final neededParameter =
        componentsParameters[parameter.ref.getUnformattedRef()] ?? parameter;

    if (neededParameter.inParameter == kHeader && options.ignoreHeaders) {
      return '';
    }

    final description =
        [neededParameter.description, neededParameter.schema?.description]
            .firstWhere(
              (element) => element?.isNotEmpty == true,
              orElse: () => '',
            )!
            .replaceAll(_whitespaceNewlineRegex, ' ')
            .trim();

    if (description.isEmpty) {
      return '///@param ${neededParameter.name}';
    }
    return '///@param ${neededParameter.name} $description';
  }

  Expression _getParameterAnnotation(
    SwaggerRequestParameter parameter, {
    bool isMultipart = false,
  }) {
    switch (parameter.inParameter) {
      case kFormData:
        return refer(
          isMultipart ? kPart.pascalCase : kField,
        ).call([literalString(parameter.name.replaceAll('\$', ''))]);
      case kBody:
        return refer(kBody.pascalCase).call([]);
      default:
        //https://github.com/lejard-h/chopper/issues/295
        return refer(
          parameter.inParameter.pascalCase,
        ).call([literalString(parameter.name.replaceAll('\$', ''))]);
    }
  }

  String _getEnumParameterTypeName({
    required String parameterName,
    required String path,
    required String requestType,
  }) {
    return generateRequestEnumName(path, requestType, parameterName).asEnum();
  }

  bool _isEnumRefParameter(
    SwaggerRequestParameter parameter,
    SwaggerRoot root,
  ) {
    final effectiveSchema = resolveEffectiveParameterSchema(parameter.schema);
    final refs = [
      effectiveSchema?.items?.ref.getUnformattedRef(),
      effectiveSchema?.ref.getUnformattedRef(),
      parameter.schema?.items?.ref.getUnformattedRef(),
      parameter.schema?.ref.getUnformattedRef(),
      parameter.items?.ref.getUnformattedRef(),
    ];
    final refKey = refs.firstWhereOrNull((ref) => ref?.isNotEmpty == true);
    if (refKey == null) {
      return false;
    }

    if (_cachedEnumSchemaRefs.contains(refKey) ||
        _cachedEnumSchemaRefs.contains(refKey.getRef())) {
      return true;
    }

    final schema = _allSchemasFor(root)[refKey];
    return schema?.isEnum == true;
  }

  String _getParameterTypeName({
    required SwaggerRequestParameter parameter,
    required String path,
    required String requestType,
    required String modelPostfix,
    required SwaggerRoot root,
    required List<EnumModel> allEnums,
    required Map<String, SwaggerRequestParameter> definedParameters,
    Set<String>? allEnumNamesSet,
  }) {
    final effectiveSchema = resolveEffectiveParameterSchema(parameter.schema);
    final format =
        parameter.format ??
        effectiveSchema?.format ??
        parameter.schema?.format ??
        '';
    final enumNamesSet = allEnumNamesSet ?? allEnums.map((e) => e.name).toSet();
    final allSchemas = _allSchemasFor(root);

    if (extractParameterEnumValues(parameter, effectiveSchema).isNotEmpty) {
      final isArray =
          parameter.type == kArray || effectiveSchema?.type == kArray;

      if (definedParameters.containsValue(parameter)) {
        final neededKey =
            definedParameters.entries
                .firstWhereOrNull((e) => e.value == parameter)
                ?.key ??
            '';
        final enumType = getValidatedClassName(neededKey).asEnum();
        return isArray ? enumType.asList() : enumType;
      }

      if (isArray) {
        final result = _getEnumParameterTypeName(
          parameterName: parameter.name,
          path: path,
          requestType: requestType,
        );

        return result.asList();
      }

      return _getEnumParameterTypeName(
        parameterName: parameter.name,
        path: path,
        requestType: requestType,
      );
    } else if (parameter.items?.type.isNotEmpty == true) {
      return _mapParameterName(
        parameter.items!.type,
        format,
        modelPostfix,
      ).asList();
    } else if (parameter.items?.hasRef == true) {
      if (_isEnumRefParameter(parameter, root)) {
        return parameter.items!.ref.getRef().asEnum().asList();
      }
      if (_isBasicTypeRef(parameter.items!.ref, root)) {
        final refSchema = allSchemas[parameter.items!.ref.getUnformattedRef()];
        if (refSchema != null) {
          return _mapParameterName(
            refSchema.type,
            refSchema.format,
            modelPostfix,
          ).asList();
        }
      }
      return (getValidatedClassName(parameter.items!.ref.getRef()) +
              modelPostfix)
          .asList();
    } else if (effectiveSchema?.items?.hasRef == true) {
      if (_isEnumRefParameter(parameter, root)) {
        return effectiveSchema!.items!.ref
            .getRef()
            .asEnum()
            .asList()
            .makeNullable();
      }

      var className = effectiveSchema!.items!.ref.getRef();

      if (enumNamesSet.contains(className)) {
        className = 'enums.$className';
      }

      return (className + modelPostfix).asList();
    } else if (effectiveSchema?.hasRef == true) {
      if (_isEnumRefParameter(parameter, root)) {
        return effectiveSchema!.ref.getRef().asEnum();
      }

      if (_isEnumRef(effectiveSchema!.ref.getUnformattedRef(), root)) {
        return effectiveSchema.ref.getRef().asEnum();
      }

      if (effectiveSchema.items != null || effectiveSchema.type == kArray) {
        return (effectiveSchema.ref.getRef() + modelPostfix).asList();
      }

      final ref = effectiveSchema.ref;

      final neededSchema = allSchemas[ref.getUnformattedRef()];

      if (neededSchema != null &&
          neededSchema.type != 'object' &&
          kBasicTypesMap.containsKey(neededSchema.type)) {
        return _mapParameterName(
          neededSchema.type,
          neededSchema.format,
          modelPostfix,
        );
      }

      return effectiveSchema.ref.getRef() + modelPostfix;
    } else if (effectiveSchema?.type == kArray &&
        effectiveSchema?.items?.type.isNotEmpty == true) {
      return _mapParameterName(
        effectiveSchema!.items!.type,
        effectiveSchema.items!.format,
        '',
      ).asList();
    } else if (effectiveSchema?.anyOf.firstOrNull?.type.isNotEmpty == true) {
      return _mapParameterName(effectiveSchema!.anyOf.first.type, format, '');
    }

    if (parameter.type.isNotEmpty) {
      return _mapParameterName(parameter.type, format, modelPostfix);
    }

    if (effectiveSchema?.type.isNotEmpty == true) {
      return _mapParameterName(effectiveSchema!.type, format, modelPostfix);
    }

    return kObject.pascalCase;
  }

  String _mapParameterName(String name, String format, String modelPostfix) {
    if (name == kString) {
      final scalar = options.scalars[format];
      if (scalar != null) {
        return scalar.type;
      }
      if (format == kDateTimeFormat || format == 'date') {
        return kDateTimeType;
      }
    }

    if (name == kArray) {
      return 'List?';
    }

    final result = kBasicTypesMap[name] ?? '';

    if (result.isEmpty) {
      return kDynamic;
    }

    return result;
  }

  List<Parameter> _getAllParameters({
    required SwaggerRequest swaggerRequest,
    required bool ignoreHeaders,
    required String path,
    required String requestType,
    required String modelPostfix,
    required SwaggerRoot root,
    required SwaggerPath swaggerPath,
    required List<EnumModel> allEnums,
    Set<String>? allEnumNamesSet,
    Set<String>? jsonEncodedParts,
  }) {
    final definedParameters = _cachedDefinedParameters.isNotEmpty
        ? _cachedDefinedParameters
        : <String, SwaggerRequestParameter>{
            ...root.parameters,
            ...?root.components?.parameters,
          };

    final securityParameters = swaggerRequest.security
        .map((e) => root.securityDefinitions[e])
        .nonNulls;

    final additionalHeaders = options.additionalHeaders.map(
      (e) => SwaggerRequestParameter(
        inParameter: 'header',
        name: e,
        type: 'String',
      ),
    );

    final parameters = [
      ...swaggerRequest.parameters,
      ...swaggerPath.parameters,
      ...securityParameters,
      ...additionalHeaders,
    ].map((par) => definedParameters[par.ref.split('/').last] ?? par).toList();

    final isSwagger2Multipart = _isSwagger2Multipart(
      swaggerRequest,
      swaggerPath,
      root,
    );

    final result = parameters
        .where(
          (swaggerParameter) =>
              ignoreHeaders ? swaggerParameter.inParameter != kHeader : true,
        )
        .where((swaggerParameter) => swaggerParameter.inParameter != kCookie)
        .where((swaggerParameter) => swaggerParameter.inParameter.isNotEmpty)
        .map((swaggerParameter) {
          if (swaggerParameter.inParameter == kFormData &&
              _isSwagger2FileParameter(swaggerParameter)) {
            final rawName = swaggerParameter.name.replaceAll('\$', '');
            final paramName = SwaggerModelsGenerator.getValidatedParameterName(
              rawName.replaceAll('[]', ''),
            ).asParameterName();
            final String typeRef;
            if (swaggerParameter.type == kArray) {
              final itemType = _binaryArrayItemType(options.multipartFileType);
              typeRef = swaggerParameter.isRequired
                  ? 'List<$itemType>'
                  : 'List<$itemType>?';
            } else {
              final baseType = options.multipartFileType
                  .replaceAll('?', '')
                  .trim();
              typeRef = swaggerParameter.isRequired ? baseType : '$baseType?';
            }
            return Parameter(
              (p) => p
                ..name = paramName
                ..named = true
                ..required = swaggerParameter.isRequired
                ..type = Reference(typeRef)
                ..annotations.add(
                  refer(kPartFile.pascalCase).call([literalString(rawName)]),
                ),
            );
          }

          return Parameter(
            (p) => p
              ..name = swaggerParameter.name.asParameterName()
              ..named = true
              ..required =
                  swaggerParameter.isRequired &&
                  _getHeaderDefaultValue(swaggerParameter) == null &&
                  (swaggerParameter.inParameter != kHeader ||
                      options.useRequiredAttributeForHeaders)
              ..type = Reference(
                _getParameterTypeName(
                  parameter: swaggerParameter,
                  path: path,
                  requestType: requestType,
                  definedParameters: definedParameters,
                  modelPostfix: modelPostfix,
                  allEnums: allEnums,
                  allEnumNamesSet: allEnumNamesSet,
                  root: root,
                ).makeNullable(),
              )
              ..annotations.add(
                _getParameterAnnotation(
                  swaggerParameter,
                  isMultipart: isSwagger2Multipart,
                ),
              )
              ..defaultTo = _getHeaderDefaultValue(swaggerParameter),
          );
        })
        .toList();

    final requestBody = _resolveRequestBody(swaggerRequest.requestBody, root);

    if (requestBody != null) {
      // MULTIPART REQUESTS
      if (requestBody.content?.isMultipart == true) {
        final encoding = requestBody.content?.encoding ?? const {};
        final resolved = _resolveSchemaProperties(
          requestBody.content?.schema,
          root,
        );
        final hasBinaryAdditionalProperties =
            resolved.additionalProperties != null &&
            _isBinarySchema(resolved.additionalProperties, root);

        if (resolved.properties.isEmpty && !hasBinaryAdditionalProperties) {
          result.add(
            Parameter(
              (p) => p
                ..name = 'file'
                ..named = true
                ..required = true
                ..type = Reference(options.multipartFileType)
                ..annotations.add(refer(kPartFile.pascalCase).call([])),
            ),
          );
          return result.distinctParameters();
        }

        resolved.properties.forEach((key, value) {
          final effectiveValue = value.unwrappedNullableUnion ?? value;
          final isRequired =
              resolved.required.contains(key) &&
              value.isNullable != true &&
              !value.shouldBeNullable &&
              !effectiveValue.shouldBeNullable;
          final partEncoding = encoding[key];
          final isBinaryPart =
              _isBinarySchema(value, root) ||
              (effectiveValue.type == 'array' &&
                  _isBinarySchema(effectiveValue.items, root)) ||
              (partEncoding?.isBinaryContentType == true);

          if (isBinaryPart) {
            final paramName = SwaggerModelsGenerator.getValidatedParameterName(
              key.replaceAll('[]', ''),
            ).asParameterName();

            final String typeRef;
            if (effectiveValue.type == 'array') {
              final itemType = _binaryArrayItemType(options.multipartFileType);
              typeRef = isRequired ? 'List<$itemType>' : 'List<$itemType>?';
            } else {
              final baseType = options.multipartFileType
                  .replaceAll('?', '')
                  .trim();
              typeRef = isRequired ? baseType : '$baseType?';
            }

            result.add(
              Parameter(
                (p) => p
                  ..name = paramName
                  ..named = true
                  ..required = isRequired
                  ..type = Reference(typeRef)
                  ..annotations.add(
                    refer(kPartFile.pascalCase).call([literalString(key)]),
                  ),
              ),
            );
          } else {
            final paramName = SwaggerModelsGenerator.getValidatedParameterName(
              key,
            ).asParameterName();
            final typeName = _mapSchemaPropertyType(
              effectiveValue,
              modelPostfix,
            );
            final typeRef = isRequired ? typeName : typeName.makeNullable();
            if (partEncoding?.isJsonContentType == true) {
              jsonEncodedParts?.add(paramName);
            }

            result.add(
              Parameter(
                (p) => p
                  ..name = paramName
                  ..named = true
                  ..required = isRequired
                  ..type = Reference(typeRef)
                  ..annotations.add(
                    refer(kPart.pascalCase).call([literalString(key)]),
                  ),
              ),
            );
          }
        });

        if (hasBinaryAdditionalProperties) {
          final baseType = options.multipartFileType.replaceAll('?', '').trim();
          final mapParamName = resolved.properties.containsKey('files')
              ? 'extraFiles'
              : 'files';
          final isMapRequired =
              resolved.properties.isEmpty && (requestBody.isRequired ?? true);
          final mapTypeRef = isMapRequired
              ? 'Map<String, $baseType>'
              : 'Map<String, $baseType>?';

          result.add(
            Parameter(
              (p) => p
                ..name = mapParamName
                ..named = true
                ..required = isMapRequired
                ..type = Reference(mapTypeRef)
                ..annotations.add(refer('PartFileMap').call([])),
            ),
          );
        }

        return result.distinctParameters();
      }

      // RAW BINARY REQUESTS
      if (requestBody.content?.isBinary == true &&
          requestBody.content?.isUrlencoded != true) {
        final baseBinaryType = options.binaryFileType
            .replaceAll('?', '')
            .trim();
        final isRequired = requestBody.isRequired ?? true;
        final typeRef = isRequired ? baseBinaryType : '$baseBinaryType?';

        result.add(
          Parameter(
            (p) => p
              ..name = kBody
              ..named = true
              ..required = isRequired
              ..type = Reference(typeRef)
              ..annotations.add(refer(kBody.pascalCase).call([])),
          ),
        );
        return result.distinctParameters();
      }

      // URLENCODED REQUESTS
      if (requestBody.content?.isUrlencoded == true) {
        final resolved = _resolveSchemaProperties(
          requestBody.content?.schema,
          root,
        );

        if (resolved.properties.isEmpty) {
          result.add(
            Parameter(
              (p) => p
                ..name = kBody
                ..named = true
                ..required = true
                ..type = Reference(options.urlencodedFileType)
                ..annotations.add(refer(kBody.pascalCase).call([])),
            ),
          );
          return result.distinctParameters();
        }

        resolved.properties.forEach((key, value) {
          final isRequired =
              resolved.required.contains(key) && value.isNullable != true;
          final typeName = _mapSchemaPropertyType(value, modelPostfix);
          final typeRef = isRequired ? typeName : typeName.makeNullable();

          result.add(
            Parameter(
              (p) => p
                ..name = SwaggerModelsGenerator.getValidatedParameterName(
                  key,
                ).asParameterName()
                ..named = true
                ..required = isRequired
                ..type = Reference(typeRef)
                ..annotations.add(refer(kField).call([literalString(key)])),
            ),
          );
        });

        // early return
        return result.distinctParameters();
      }

      // OTHER REQUESTS EXCEPT MULTIPART
      var typeName = '';

      if (requestBody.hasRef) {
        final ref = requestBody.ref;
        typeName = ref.getRef();

        if (root.components?.requestBodies.containsKey(
              ref.getUnformattedRef(),
            ) ==
            true) {
          typeName = getValidatedClassName(
            '${ref.getUnformattedRef()}\$RequestBody',
          );
        }

        final requestBodyRef =
            root.components?.requestBodies[ref.getRef()]?.ref ?? '';

        if (requestBodyRef.isNotEmpty) {
          typeName = requestBodyRef.getRef();
        }

        typeName = getValidatedClassName(typeName);
      }

      final schema = requestBody.content?.schema;

      if (!requestBody.hasRef && schema != null) {
        if (schema.oneOf.length == 1) {
          final oneOfRef = schema.oneOf.first.ref.getUnformattedRef();
          typeName = getValidatedClassName(oneOfRef);
        } else if (schema.format == kBinary || schema.oneOf.isNotEmpty) {
          typeName = kObject.pascalCase;
        } else if (schema.items?.type.isNotEmpty == true) {
          typeName = _mapParameterName(
            schema.items!.type,
            schema.items!.format,
            options.modelPostfix,
          ).asList();
        } else if (schema.allOf.length == 1 &&
            schema.allOf.first.ref.isNotEmpty) {
          typeName = getValidatedClassName(schema.allOf.first.ref.getRef());
        } else {
          typeName = _getRequestBodyTypeName(
            schema: schema,
            modelPostfix: options.modelPostfix,
            root: root,
            requestPath: path + requestType.pascalCase,
          );
        }
      }

      result.add(
        Parameter(
          (p) => p
            ..name = kBody
            ..named = true
            ..required = requestBody.isRequired ?? true
            ..type = Reference(
              (typeName.isNotEmpty ? typeName : kObject.pascalCase)
                  .makeNullable(),
            )
            ..annotations.add(refer(kBody.pascalCase).call([])),
        ),
      );
    }

    return result.distinctParameters();
  }

  bool _isBasicTypeRef(String ref, SwaggerRoot root) {
    final neededSchema = _allSchemasFor(root)[ref.getUnformattedRef()];

    if (neededSchema == null) {
      return false;
    }

    return kBasicTypesSet.contains(neededSchema.type);
  }

  bool _isEnumRef(String ref, SwaggerRoot root) {
    final rawRef = ref.getUnformattedRef();
    final refName = ref.getRef();

    if (_cachedEnumSchemaRefs.contains(rawRef) ||
        _cachedEnumSchemaRefs.contains(refName)) {
      return true;
    }

    final schemas = _cachedSchemaDefinitions.isNotEmpty
        ? _cachedSchemaDefinitions
        : <String, SwaggerSchema>{
            ...root.definitions,
            ...?root.components?.schemas,
          };

    final neededSchema =
        schemas[rawRef] ??
        schemas[refName] ??
        schemas.entries
            .firstWhereOrNull((e) => e.key.getRef() == refName)
            ?.value;

    return neededSchema?.isEnum == true;
  }

  String _getRequestBodyTypeName({
    required SwaggerSchema schema,
    required String modelPostfix,
    required SwaggerRoot root,
    required String requestPath,
  }) {
    if (schema.type.isNotEmpty) {
      if (schema.type == kArray) {
        final ref = schema.items?.ref.getRef() ?? '';

        if (_isEnumRef(ref, root)) {
          return ref.asEnum().asList();
        }

        if (_isBasicTypeRef(ref, root)) {
          return kObject.pascalCase;
        }

        if (ref.isNotEmpty) {
          return getValidatedClassName(ref.withPostfix(modelPostfix)).asList();
        }

        return '';
      } else if (schema.type == kObject) {
        if (schema.properties.isNotEmpty) {
          return getValidatedClassName('$requestPath\$$kRequestBody');
        }

        return kObject.pascalCase;
      }

      return kBasicTypesMap[schema.type] ?? schema.type;
    }

    if (schema.hasRef) {
      if (_isEnumRef(schema.ref, root)) {
        return schema.ref.getRef().asEnum();
      }

      if (_isBasicTypeRef(schema.ref, root)) {
        return kObject.pascalCase;
      }

      return getValidatedClassName(
        schema.ref.getRef().withPostfix(modelPostfix),
      );
    }

    return '';
  }

  Code? _getHeaderDefaultValue(SwaggerRequestParameter swaggerParameter) {
    final overwrittenValue = options.defaultHeaderValuesMap.firstWhereOrNull(
      (map) =>
          map.headerName.toLowerCase() == swaggerParameter.name.toLowerCase(),
    );

    if (overwrittenValue != null) {
      return Code('\'${overwrittenValue.defaultValue}\'');
    }

    return null;
  }

  String _getRequestMethodName({
    required SwaggerRequest swaggerRequest,
    required String path,
    required String requestType,
  }) {
    if (options.usePathForRequestNames || swaggerRequest.operationId.isEmpty) {
      return generateRequestName(path, requestType);
    }

    final opId = swaggerRequest.operationId;
    if (_validIdentifierRegex.hasMatch(opId) &&
        !exceptionWordsSet.contains(opId) &&
        !kBasicTypesSet.contains(opId)) {
      return opId;
    }

    return SwaggerModelsGenerator.getValidatedParameterName(
      opId,
    ).asParameterName();
  }

  static List<SwaggerResponse> getSucceedResponses({
    required Map<String, SwaggerResponse> responses,
  }) {
    return responses.entries
        .where((responseEntry) {
          final code = int.tryParse(responseEntry.key) ?? 0;

          return code ~/ 100 == 2 ||
              successDescriptions.contains(responseEntry.value.description);
        })
        .map((e) => e.value)
        .toList();
  }

  String _getResponseModelName({
    required String path,
    required String method,
    required String modelPostfix,
  }) {
    final pathText = path.split('/').map((e) => e.pascalCase).join();
    return getValidatedClassName(
      '$pathText${method.pascalCase}\$$kResponse$modelPostfix',
    );
  }

  String? _getReturnTypeFromType(
    SwaggerResponse swaggerResponse,
    String modelPostfix,
  ) {
    final responseType = swaggerResponse.schema?.type ?? '';
    if (responseType.isEmpty) {
      return null;
    }

    if (responseType == kArray) {
      final itemsOriginalRef = swaggerResponse.schema?.items?.originalRef;
      final itemsType = swaggerResponse.schema?.items?.type;
      final itemsRef = swaggerResponse.schema?.items?.ref.getRef();

      final arrayType = [
        itemsRef,
        itemsOriginalRef,
        itemsType,
        kObject,
      ].firstWhere((element) => element?.isNotEmpty == true)!;

      final mappedArrayType = kBasicTypesMap[arrayType];

      if (mappedArrayType == null) {
        return null;
      }

      return _mapParameterName(mappedArrayType, '', modelPostfix).asList();
    }

    return kBasicTypesMap[responseType] ?? responseType + modelPostfix;
  }

  String? _getReturnTypeFromSchema(
    SwaggerResponse swaggerResponse,
    String modelPostfix,
    SwaggerRoot root,
  ) {
    final listRef = swaggerResponse.schema?.items?.ref ?? '';

    if (listRef.isNotEmpty) {
      return (listRef.getRef() + modelPostfix).asList();
    }

    final ref = swaggerResponse.schema?.ref ?? swaggerResponse.ref;

    if (ref.isNotEmpty) {
      final allReusableObjects = _allSchemasFor(root);
      final neededResponse = allReusableObjects[ref.getUnformattedRef()];

      if (neededResponse == null) {
        return kObject.pascalCase;
      }

      if (neededResponse.ref.isNotEmpty) {
        return kObject.pascalCase;
      }

      if (kBasicTypesSet.contains(neededResponse.type)) {
        return _mapParameterName(
          neededResponse.type,
          neededResponse.format,
          modelPostfix,
        );
      }

      if (neededResponse.oneOf.isNotEmpty) {
        return kObject.pascalCase;
      }

      if (ref.contains('/responses/')) {
        return getValidatedClassName(
          '${ref.getRef()}\$$kResponse$modelPostfix',
        );
      }

      return getValidatedClassName(ref.getRef() + modelPostfix);
    }

    return null;
  }

  String? _getReturnTypeFromOriginalRef(
    SwaggerResponse swaggerResponse,
    String modelPostfix,
  ) {
    if (swaggerResponse.schema?.hasOriginalRef == true) {
      return swaggerResponse.schema!.originalRef + modelPostfix;
    }

    return null;
  }

  String? _getReturnTypeFromContent({
    required SwaggerResponse swaggerResponse,
    required String modelPostfix,
    required SwaggerRoot swaggerRoot,
    required String requestName,
    required String path,
    required String method,
  }) {
    final content = swaggerResponse.content;

    if (content == null) {
      return null;
    }

    if (content.hasRef) {
      final ref = content.ref;
      final type = ref.getRef().withPostfix(modelPostfix);
      return kBasicTypesMap[type] ?? type;
    }

    final contentSchema = content.schema;

    if (contentSchema != null &&
        contentSchema.allOf.isNotEmpty == true &&
        contentSchema.title.isNotEmpty) {
      return contentSchema.title;
    }

    final schemaRef = content.schema?.ref ?? '';
    if (schemaRef.isNotEmpty) {
      final allRefs = _allSchemasFor(swaggerRoot);
      final neededSchema = allRefs[schemaRef.getUnformattedRef()];

      if (neededSchema == null) {
        return kObject.pascalCase;
      }

      if (neededSchema.isEnum) {
        var enumType = getValidatedClassName(schemaRef.getRef()).asEnum();
        if (neededSchema.isNullable == true) {
          enumType = enumType.makeNullable();
        }
        return enumType;
      }

      if (kBasicTypesSet.contains(neededSchema.type)) {
        return _mapParameterName(
          neededSchema.type,
          neededSchema.format,
          modelPostfix,
        );
      }

      var typeName = getValidatedClassName(
        schemaRef.getRef(),
      ).withPostfix(modelPostfix);

      if (neededSchema.isNullable == true) {
        typeName = typeName.makeNullable();
      }

      return typeName;
    }

    final responseType = content.responseType;

    if (responseType.isNotEmpty) {
      if (responseType == kArray) {
        final originalRef = swaggerResponse.schema?.items?.originalRef ?? '';

        if (originalRef.isNotEmpty) {
          return kBasicTypesMap[originalRef]?.asList();
        }
      }
    }

    final itemsRef = content.items?.ref ?? '';
    if (itemsRef.isNotEmpty) {
      final rawItemsRef = itemsRef.getUnformattedRef();
      final mapped =
          kBasicTypesMap[rawItemsRef] ??
          getValidatedClassName(itemsRef.getRef()).withPostfix(modelPostfix);
      return mapped.asList();
    }

    final schemaItemsRef = content.schema?.items?.ref ?? '';
    if (schemaItemsRef.isNotEmpty) {
      final result = getValidatedClassName(
        schemaItemsRef.getRef(),
      ).withPostfix(modelPostfix).asList();

      return result;
    }

    if (content.schema?.type == kArray) {
      final itemsType = content.schema?.items?.type ?? '';
      final itemsFormat = content.schema?.items?.format ?? '';

      if (itemsType == kArray && content.schema?.items?.items?.ref != null) {
        final itemsItemsType =
            content.schema?.items?.items?.ref.getRef() ??
            content.schema?.items?.items?.type ??
            kObject;

        return itemsItemsType.asList().asList();
      } else if (content.schema?.items?.properties.isNotEmpty == true) {
        final pathText = path.split('/').map((e) => e.pascalCase).join();
        final methodText = method.pascalCase;
        return getValidatedClassName('$pathText$methodText\$$kResponse');
      } else if (itemsType.isNotEmpty) {
        final parameterType = _mapParameterName(itemsType, itemsFormat, '');
        return parameterType.asList();
      }
    }

    final contentSchemaType = content.schema?.type ?? '';
    if (contentSchemaType.isNotEmpty == true) {
      if (contentSchemaType == 'string') {
        final format = content.schema?.format ?? '';
        final scalar = options.scalars[format];
        if (scalar != null) {
          return scalar.type;
        }
        if (format == kDateTimeFormat || format == 'date') {
          return kDateTimeType;
        }
      }

      if (content.schema?.properties.isNotEmpty == true) {
        final pathText = path.split('/').map((e) => e.pascalCase).join();
        final requestText = method.pascalCase;

        return getValidatedClassName('$pathText$requestText\$Response');
      }

      return kBasicTypesMap[contentSchemaType];
    }

    if (responseType.isEmpty) {
      return '';
    }

    return kBasicTypesMap[responseType] ?? responseType + modelPostfix;
  }

  String _getReturnTypeName({
    required Map<String, SwaggerResponse> responses,
    required Map<String, ResponseOverrideValueMap> overwrittenResponses,
    required String path,
    required String methodName,
    required String modelPostfix,
    required SwaggerRoot swaggerRoot,
    required String method,
  }) {
    if (overwrittenResponses.containsKey(path)) {
      return overwrittenResponses[path]!.overriddenValue;
    }

    final neededResponses = getSucceedResponses(responses: responses);

    if (neededResponses.isEmpty) {
      return '';
    }

    if (neededResponses.length > 1 && !options.generateFirstSucceedResponse) {
      return '';
    }

    final neededResponse = neededResponses.first;

    if (neededResponse.schema?.type == kObject &&
        neededResponse.schema?.properties.isNotEmpty == true) {
      return _getResponseModelName(
        path: path,
        method: method,
        modelPostfix: modelPostfix,
      );
    }

    final type =
        _getReturnTypeFromType(neededResponse, modelPostfix) ??
        _getReturnTypeFromSchema(neededResponse, modelPostfix, swaggerRoot) ??
        _getReturnTypeFromOriginalRef(neededResponse, modelPostfix) ??
        _getReturnTypeFromContent(
          swaggerResponse: neededResponse,
          modelPostfix: modelPostfix,
          swaggerRoot: swaggerRoot,
          requestName: methodName,
          path: path,
          method: method,
        ) ??
        '';

    if (type.isNotEmpty) {
      return type;
    }

    return '';
  }

  String _resolveBaseUrl(
    String host,
    String basePath, {
    String? serverUrl,
    List<String> schemes = const [],
  }) {
    if (serverUrl != null && serverUrl.isNotEmpty) {
      return serverUrl;
    }
    if (host.isNotEmpty) {
      final scheme = schemes.contains('https')
          ? 'https'
          : (schemes.firstOrNull ?? 'https');
      return '$scheme://$host$basePath';
    }
    if (basePath.isNotEmpty) {
      return basePath;
    }
    return '';
  }

  String _resolveBasePath(SwaggerRoot root) {
    if (root.basePath.isNotEmpty) {
      return root.basePath;
    }
    if (root.servers.isNotEmpty) {
      final uri = Uri.tryParse(root.servers.first.resolvedUrl);
      final serverPath = uri?.path ?? '';
      if (serverPath.isNotEmpty && serverPath != '/') {
        return serverPath;
      }
    }
    return '';
  }

  String _joinUrlPath(String basePath, String path) {
    final cleanBase = basePath.endsWith('/')
        ? basePath.substring(0, basePath.length - 1)
        : basePath;
    final cleanPath = path.startsWith('/') ? path : '/$path';
    if (cleanBase.isEmpty) {
      return cleanPath;
    }
    return '$cleanBase$cleanPath';
  }

  String getChopperClientContent(
    String className,
    String host,
    String basePath, {
    String? serverUrl,
    List<String> schemes = const [],
  }) {
    final resolvedBaseUrl = _resolveBaseUrl(
      host,
      basePath,
      serverUrl: serverUrl,
      schemes: schemes,
    );
    final baseUrlString = options.withBaseUrl && resolvedBaseUrl.isNotEmpty
        ? "baseUrl: baseUrl ?? Uri.parse('$resolvedBaseUrl')"
        : 'baseUrl: baseUrl';

    final converterString = options.withConverter
        ? 'converter: converter ?? \$JsonSerializableConverter(),'
        : 'converter: converter ?? chopper.JsonConverter(),';

    final chopperClientBody =
        '''
    if(client!=null){
      return _\$$className(client);
    }

    final newClient = ChopperClient(
      services: [_\$$className()],
      $converterString
      interceptors: interceptors ?? [],
      client: httpClient,
      authenticator: authenticator,
      errorConverter: errorConverter,
      $baseUrlString);
    return _\$$className(newClient);
''';
    return chopperClientBody;
  }

  RequestBody? _resolveRequestBody(RequestBody? requestBody, SwaggerRoot root) {
    if (requestBody == null) {
      return null;
    }

    var current = requestBody;
    final visited = <String>{};
    while (current.hasRef) {
      final originalRef = current.ref;
      final refKey = originalRef.getUnformattedRef();
      if (!visited.add(refKey)) {
        break;
      }
      final target = root.components?.requestBodyDefinitions[refKey];
      if (target == null) {
        break;
      }
      final targetHasRef = target.ref.isNotEmpty;
      current = RequestBody(
        content: target.content,
        ref: targetHasRef ? target.ref : originalRef,
        isRequired: current.isRequired ?? target.isRequired,
        additionalContents: target.additionalContents,
      );
      if (!targetHasRef) {
        break;
      }
    }

    return current;
  }

  bool _isSwagger2FileParameter(SwaggerRequestParameter parameter) =>
      parameter.type == 'file' ||
      (parameter.type == kArray && parameter.items?.type == 'file');

  List<SwaggerRequestParameter> _dereferenceRequestParameters(
    SwaggerRequest request,
    SwaggerPath swaggerPath,
    SwaggerRoot root,
  ) {
    final definedParameters = _cachedDefinedParameters.isNotEmpty
        ? _cachedDefinedParameters
        : <String, SwaggerRequestParameter>{
            ...root.parameters,
            ...?root.components?.parameters,
          };
    return [
      ...request.parameters,
      ...swaggerPath.parameters,
    ].map((par) => definedParameters[par.ref.split('/').last] ?? par).toList();
  }

  bool _isSwagger2Multipart(
    SwaggerRequest request,
    SwaggerPath swaggerPath,
    SwaggerRoot root,
  ) {
    final params = _dereferenceRequestParameters(request, swaggerPath, root);
    final hasFileParam = params.any(
      (p) => p.inParameter == kFormData && _isSwagger2FileParameter(p),
    );
    if (hasFileParam) {
      return true;
    }
    final consumes = request.consumes.isNotEmpty
        ? request.consumes
        : root.consumes;
    final hasMultipartConsumes = consumes.any(
      (c) => c.split(';').first.trim().toLowerCase().startsWith('multipart/'),
    );
    return hasMultipartConsumes &&
        params.any((p) => p.inParameter == kFormData);
  }

  bool _isSwagger2Urlencoded(
    SwaggerRequest request,
    SwaggerPath swaggerPath,
    SwaggerRoot root,
  ) {
    final params = _dereferenceRequestParameters(request, swaggerPath, root);
    final consumes = request.consumes.isNotEmpty
        ? request.consumes
        : root.consumes;
    final hasUrlencodedConsumes = consumes.any(
      (c) =>
          c.split(';').first.trim().toLowerCase() ==
          'application/x-www-form-urlencoded',
    );
    return hasUrlencodedConsumes &&
        params.any((p) => p.inParameter == kFormData);
  }

  bool _isBinarySchemaMediaType(String mediaType) {
    final normalized = mediaType.split(';').first.trim().toLowerCase();
    if (normalized == 'application/octet-stream' ||
        normalized == 'application/pdf' ||
        normalized == 'application/zip' ||
        normalized == '*/*') {
      return true;
    }
    return normalized.startsWith('image/') ||
        normalized.startsWith('video/') ||
        normalized.startsWith('audio/');
  }

  bool _isBinarySchema(
    SwaggerSchema? schema, [
    SwaggerRoot? root,
    Set<String>? visitedRefs,
  ]) {
    if (schema == null) {
      return false;
    }

    var current = schema.unwrappedNullableUnion ?? schema;
    if (current.hasRef && root != null) {
      final visited = visitedRefs ?? <String>{};
      final allSchemas = _allSchemasFor(root);
      while (current.hasRef) {
        final refKey = current.ref.getUnformattedRef();
        if (!visited.add(refKey)) {
          return false;
        }
        final resolved = allSchemas[refKey];
        if (resolved == null) {
          break;
        }
        current = resolved.unwrappedNullableUnion ?? resolved;
      }
    }

    if (current.format == 'byte' ||
        current.contentEncoding == 'base64' ||
        current.contentEncoding == 'base64url') {
      return false;
    }
    if ((current.type == 'string' || current.type.isEmpty) &&
        current.format == 'binary') {
      return true;
    }
    if (current.type == 'file' || current.contentEncoding == 'binary') {
      return true;
    }
    if (current.contentMediaType.isNotEmpty &&
        _isBinarySchemaMediaType(current.contentMediaType)) {
      return true;
    }
    return false;
  }

  String _binaryArrayItemType(String configuredType) {
    final base = configuredType.replaceAll('?', '').trim();
    if (base == 'MultipartFile' || base.endsWith('.MultipartFile')) {
      return base;
    }
    // Chopper 8 PartValueFile only supports Iterable<http.MultipartFile> for multi-file arrays.
    return 'MultipartFile';
  }

  String _mapSchemaPropertyType(SwaggerSchema schema, String modelPostfix) {
    if (schema.type == 'array' && schema.items != null) {
      final items = schema.items!;
      final String itemType;
      if (items.hasRef) {
        if (_cachedEnumSchemaRefs.contains(items.ref.getUnformattedRef()) ||
            _cachedEnumSchemaRefs.contains(items.ref.getRef())) {
          itemType = getValidatedClassName(items.ref.getRef()).asEnum();
        } else {
          itemType = getValidatedClassName(
            items.ref.getUnformattedRef(),
          ).withPostfix(modelPostfix);
        }
      } else {
        itemType = _mapParameterName(items.type, items.format, modelPostfix);
      }
      return itemType.asList();
    }
    if (schema.hasRef) {
      if (_cachedEnumSchemaRefs.contains(schema.ref.getUnformattedRef()) ||
          _cachedEnumSchemaRefs.contains(schema.ref.getRef())) {
        return getValidatedClassName(schema.ref.getRef()).asEnum();
      }
      return getValidatedClassName(
        schema.ref.getUnformattedRef(),
      ).withPostfix(modelPostfix);
    }
    return _mapParameterName(schema.type, schema.format, modelPostfix);
  }

  ({
    Map<String, SwaggerSchema> properties,
    Set<String> required,
    SwaggerSchema? additionalProperties,
  })
  _resolveSchemaProperties(
    SwaggerSchema? schema,
    SwaggerRoot root, [
    Set<String>? visitedRefs,
  ]) {
    if (schema == null) {
      return (properties: {}, required: {}, additionalProperties: null);
    }

    final visited = visitedRefs ?? <String>{};
    final allSchemas = _allSchemasFor(root);
    var current = schema;

    while (current.ref.isNotEmpty) {
      final refKey = current.ref.getUnformattedRef();
      if (!visited.add(refKey)) {
        return (properties: {}, required: {}, additionalProperties: null);
      }
      final resolved = allSchemas[refKey];
      if (resolved == null) {
        break;
      }
      current = resolved;
    }

    final properties = <String, SwaggerSchema>{...current.properties};
    final required = <String>{...current.required};
    var additionalProperties = current.additionalPropertiesSchema;

    for (final subSchema in current.allOf) {
      final subResolved = _resolveSchemaProperties(subSchema, root, visited);
      properties.addAll(subResolved.properties);
      required.addAll(subResolved.required);
      additionalProperties ??= subResolved.additionalProperties;
    }

    return (
      properties: properties,
      required: required,
      additionalProperties: additionalProperties,
    );
  }
}

extension on SwaggerRequestParameter {
  String get anyRef => schema?.ref ?? items?.ref ?? schema?.items?.ref ?? ref;
}

extension SwaggerRootExtension on SwaggerRoot {
  Map<String, SwaggerSchema> get allSchemas => {
    ...definitions,
    ...components?.schemas ?? {},
    ...components?.responses ?? {},
    ...components?.requestBodies ?? {},
  };
}

extension on SwaggerResponse {
  String get anyRef {
    final allRefs = [
      content?.ref,
      content?.schema?.ref,
      content?.schema?.items?.ref,
      schema?.ref,
      schema?.items?.ref,
      ref,
    ];

    return allRefs.firstWhereOrNull((element) => element?.isNotEmpty == true) ??
        '';
  }
}
