import 'package:recase/recase.dart';
import 'package:swagger_dart_code_generator/src/code_generators/constants.dart';
import 'package:swagger_dart_code_generator/src/code_generators/schema_reachability.dart';
import 'package:swagger_dart_code_generator/src/exception_words.dart';
import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/models/swagger_enum.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request_parameter.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_path.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';

abstract class SwaggerGeneratorBase {
  GeneratorOptions get options;

  static final RegExp _nonWordOrUnderscoreRegex = RegExp(r'\W+|\_');
  static final RegExp _startsWithDigitRegex = RegExp(r'^[0-9]');

  final Map<String, String> _validatedClassNameCache = {};
  List<RegExp>? _cutFromModelNamesRegexes;
  List<RegExp>? _excludePathsRegexes;
  List<RegExp>? _includePathsRegexes;
  List<RegExp>? _nullableListRegexes;
  Set<String>? _nullableModelsSet;

  List<RegExp> get cutFromModelNamesRegexes =>
      _cutFromModelNamesRegexes ??= options.cutFromModelNames
          .where((p) => p.isNotEmpty)
          .map(RegExp.new)
          .toList();

  List<RegExp> get excludePathsRegexes =>
      _excludePathsRegexes ??= options.excludePaths.map(RegExp.new).toList();

  List<RegExp> get includePathsRegexes =>
      _includePathsRegexes ??= options.includePaths.map(RegExp.new).toList();

  List<RegExp> get nullableListRegexes => _nullableListRegexes ??= options
      .classesWithNullabeLists
      .map(RegExp.new)
      .toList();

  Set<String> get nullableModelsSet =>
      _nullableModelsSet ??= options.nullableModels.toSet();

  /// Returns whether [path] passes `exclude_paths` and `include_paths` filters.
  bool isPathIncluded(String path) {
    if (excludePathsRegexes.any((r) => r.hasMatch(path))) {
      return false;
    }
    if (includePathsRegexes.isNotEmpty &&
        !includePathsRegexes.any((r) => r.hasMatch(path))) {
      return false;
    }
    return true;
  }

  /// Whether unused schemas and enums should be pruned.
  bool get shouldPruneUnusedSchemas =>
      options.pruneUnusedModels ??
      (options.includePaths.isNotEmpty || options.excludePaths.isNotEmpty);

  /// Computes all schema, requestBody, response, and parameter keys reachable
  /// from included endpoints.
  ReachableSchemaSet getReachableSchemas(SwaggerRoot root) =>
      collectReachableSchemas(
        root: root,
        options: options,
        isPathIncluded: isPathIncluded,
        getValidatedClassName: getValidatedClassName,
      );

  /// Returns whether [className] matches any `classes_with_nullabe_lists` pattern.
  bool hasNullableList(String className) {
    if (nullableListRegexes.isEmpty) {
      return false;
    }
    return nullableListRegexes.any((r) => r.hasMatch(className));
  }

  /// Returns whether [className] is overridden for [fileName].
  bool isModelOverridden(String fileName, String className) {
    if (options.overridenModels.isEmpty) {
      return false;
    }
    final validated = getValidatedClassName(className);
    return options.overridenModels.any(
      (item) =>
          item.fileName == fileName && item.overridenModels.contains(validated),
    );
  }

  String getValidatedClassName(String className) {
    final cached = _validatedClassNameCache[className];
    if (cached != null) {
      return cached;
    }
    final computed = _computeValidatedClassName(className);
    _validatedClassNameCache[className] = computed;
    return computed;
  }

  String _computeValidatedClassName(String className) {
    if (kBasicTypesSet.contains(className)) {
      return className;
    }

    if (exceptionWordsSet.contains(className)) {
      className = '\$$className';
    }

    if (className.isEmpty) {
      return className;
    }

    final isEnum = className.startsWith('enums.');

    if (isEnum) {
      className = className.substring(6);
    }

    final words = className.split('\$');

    var result = words
        .map(
          (e) => e.pascalCase
              .split(_nonWordOrUnderscoreRegex)
              .map((String str) => str.capitalize)
              .join(),
        )
        .join('\$');

    for (final regex in cutFromModelNamesRegexes) {
      final stripped = result.replaceFirst(regex, '');
      if (stripped.isNotEmpty) {
        result = stripped;
      }
    }

    if (kKeyClassesSet.contains(result)) {
      return '$result\$';
    }

    if (_startsWithDigitRegex.hasMatch(result)) {
      result = '\$$result';
    }

    if (isEnum) {
      return 'enums.${result.replaceAll('\$\$', '\$')}';
    }

    return result.replaceAll('\$\$', '\$');
  }

  String generateEnumName(String className, String enumName) {
    return getValidatedClassName('${className.capitalize}_$enumName');
  }

  String generateRequestEnumName(
    String path,
    String requestType,
    String parameterName,
  ) {
    if (path == '/') {
      path = '\$';
    }

    path = path.split('{').map((e) => e.capitalize).join();
    path = path.split('}').map((e) => e.capitalize).join();

    final correctedPath = generateFieldName(path);

    final result =
        '${correctedPath.capitalize}${requestType.capitalize}${parameterName.capitalize}';

    return getValidatedClassName(result);
  }

  String generateFieldName(String jsonKey) {
    jsonKey = jsonKey.camelCase;

    if (jsonKey.startsWith('#')) {
      jsonKey = '\$forbiddenFieldName';
    }

    if (_startsWithDigitRegex.hasMatch(jsonKey) ||
        exceptionWordsSet.contains(jsonKey) ||
        kBasicTypesSet.contains(jsonKey)) {
      jsonKey = '\$$jsonKey';
    }

    return jsonKey;
  }

  /// Unwraps nullable unions and single-branch `allOf`/`oneOf`/`anyOf` wrappers
  /// on a parameter schema to expose its underlying type or `$ref`.
  SwaggerSchema? resolveEffectiveParameterSchema(SwaggerSchema? schema) {
    if (schema == null) {
      return null;
    }

    var current = schema;
    final visited = Set<SwaggerSchema>.identity();

    while (visited.add(current)) {
      final nullableBranch = current.unwrappedNullableUnion;
      if (nullableBranch != null) {
        current = nullableBranch;
        continue;
      }

      if (current.type.isEmpty &&
          !current.hasRef &&
          current.enumValues.isEmpty &&
          current.properties.isEmpty) {
        if (current.allOf.length == 1) {
          current = current.allOf.first;
          continue;
        }
        if (current.oneOf.length == 1) {
          current = current.oneOf.first;
          continue;
        }
        if (current.anyOf.length == 1) {
          current = current.anyOf.first;
          continue;
        }
      }

      break;
    }

    return current;
  }

  /// Extracts inline enum values from [parameter] or its [effectiveSchema].
  List<String> extractParameterEnumValues(
    SwaggerRequestParameter parameter,
    SwaggerSchema? effectiveSchema,
  ) {
    if (parameter.enumValues.isNotEmpty) {
      return parameter.enumValues;
    }
    if (effectiveSchema != null && effectiveSchema.enumValues.isNotEmpty) {
      return effectiveSchema.enumValues;
    }
    if (effectiveSchema?.items != null &&
        effectiveSchema!.items!.enumValues.isNotEmpty) {
      return effectiveSchema.items!.enumValues;
    }
    if (parameter.items != null && parameter.items!.enumValues.isNotEmpty) {
      return parameter.items!.enumValues;
    }
    return const [];
  }

  List<SwaggerEnum> getEnumsFromRequests(SwaggerRoot swaggerRoot) {
    final enums = <SwaggerEnum>[];
    final seenNames = <String>{};

    final definedParameters = <String, SwaggerRequestParameter>{
      ...swaggerRoot.parameters,
      ...?swaggerRoot.components?.parameters,
    };

    swaggerRoot.paths.forEach((String path, SwaggerPath swaggerPath) {
      if (!isPathIncluded(path)) {
        return;
      }

      swaggerPath.requests.forEach((
        String requestType,
        SwaggerRequest swaggerRequest,
      ) {
        final combinedParams = [
          ...swaggerPath.parameters,
          ...swaggerRequest.parameters,
        ];

        for (final rawParam in combinedParams) {
          final swaggerRequestParameter = rawParam.ref.isNotEmpty
              ? (definedParameters[rawParam.ref.getUnformattedRef()] ??
                    rawParam)
              : rawParam;

          final name = generateRequestEnumName(
            path,
            requestType,
            swaggerRequestParameter.name,
          );

          if (seenNames.contains(name)) {
            continue;
          }

          final effectiveSchema = resolveEffectiveParameterSchema(
            swaggerRequestParameter.schema,
          );
          final enumValues = extractParameterEnumValues(
            swaggerRequestParameter,
            effectiveSchema,
          );

          if (enumValues.isNotEmpty) {
            seenNames.add(name);
            enums.add(
              SwaggerEnum(
                name: name,
                isInteger:
                    kIntegerTypesSet.contains(effectiveSchema?.type) ||
                    kIntegerTypesSet.contains(effectiveSchema?.items?.type) ||
                    kIntegerTypesSet.contains(
                      swaggerRequestParameter.schema?.type,
                    ) ||
                    kIntegerTypesSet.contains(
                      swaggerRequestParameter.items?.type,
                    ) ||
                    kIntegerTypesSet.contains(swaggerRequestParameter.type),
                defaultValue:
                    effectiveSchema?.defaultValue ??
                    swaggerRequestParameter.schema?.defaultValue,
              ),
            );
          }
        }
      });
    });

    return enums;
  }

  SwaggerRequestParameter getOriginalOrOverriddenRequestParameter(
    SwaggerRequestParameter swaggerRequestParameter,
    List<SwaggerRequestParameter> definedParameters,
  ) {
    if (swaggerRequestParameter.ref.isEmpty || definedParameters.isEmpty) {
      return swaggerRequestParameter;
    }

    final parameterClassName = swaggerRequestParameter.ref.split('/').last;

    final neededParameter = definedParameters.firstWhere(
      (SwaggerRequestParameter element) => element.key == parameterClassName,
      orElse: () => swaggerRequestParameter,
    );

    return neededParameter;
  }

  String generateRequestName(String path, String requestType) {
    path = path.split('{').map((e) => e.capitalize).join();
    path = path.split('}').map((e) => e.capitalize).join();
    path = path.split(',').map((e) => e.capitalize).join();

    final correctedPath = getValidatedClassName(path);

    String prefix = requestType.capitalize;

    if (requestType.toUpperCase() == 'POST') {
      prefix = 'request';
    }

    if (requestType.toUpperCase() == 'PUT') {
      prefix = 'requestUpdate';
    }

    return '$prefix${correctedPath.capitalize}'.camelCase;
  }
}
