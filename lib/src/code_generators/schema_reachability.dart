import 'package:swagger_dart_code_generator/src/code_generators/constants.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_requests_generator.dart';
import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request_parameter.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';

/// Holds the raw component/definition keys reachable from included endpoints.
class ReachableSchemaSet {
  const ReachableSchemaSet({
    required this.schemaKeys,
    required this.requestBodyKeys,
    required this.responseKeys,
    required this.parameterKeys,
  });

  final Set<String> schemaKeys;
  final Set<String> requestBodyKeys;
  final Set<String> responseKeys;
  final Set<String> parameterKeys;
}

/// Collects all schema, requestBody, response, and parameter keys transitively
/// reachable from endpoints passing [isPathIncluded].
ReachableSchemaSet collectReachableSchemas({
  required SwaggerRoot root,
  required GeneratorOptions options,
  required bool Function(String path) isPathIncluded,
  required String Function(String name) getValidatedClassName,
}) {
  final allSchemas = <String, SwaggerSchema>{
    ...root.definitions,
    ...?root.components?.schemas,
  };
  final allRequestBodies = <String, SwaggerSchema>{
    ...?root.components?.requestBodies,
  };
  final allRequestBodyDefs = <String, RequestBody>{
    ...?root.components?.requestBodyDefinitions,
  };
  final allResponses = <String, SwaggerSchema>{...?root.components?.responses};
  final allParameters = <String, SwaggerRequestParameter>{
    ...root.parameters,
    ...?root.components?.parameters,
  };

  final schemaKeys = <String>{};
  final requestBodyKeys = <String>{};
  final responseKeys = <String>{};
  final parameterKeys = <String>{};

  final visitedSchemas = Set<SwaggerSchema>.identity();
  final visitedRequestBodies = Set<RequestBody>.identity();
  final visitedParameters = Set<SwaggerRequestParameter>.identity();

  late void Function(String ref) visitRef;
  late void Function(SwaggerSchema? schema) visitSchema;
  late void Function(SwaggerRequestParameter? param) visitParameter;
  late void Function(RequestBody? body) visitRequestBody;

  visitRef = (String ref) {
    if (ref.isEmpty) {
      return;
    }
    final key = ref.getUnformattedRef();
    if (ref.contains('/requestBodies/') ||
        (!allSchemas.containsKey(key) &&
            (allRequestBodyDefs.containsKey(key) ||
                allRequestBodies.containsKey(key)))) {
      if (requestBodyKeys.add(key)) {
        visitRequestBody(allRequestBodyDefs[key]);
        visitSchema(allRequestBodies[key]);
      }
    } else if (ref.contains('/responses/') ||
        (!allSchemas.containsKey(key) && allResponses.containsKey(key))) {
      if (responseKeys.add(key)) {
        visitSchema(allResponses[key]);
      }
    } else if (ref.contains('/parameters/')) {
      if (parameterKeys.add(key)) {
        visitParameter(allParameters[key]);
      }
    } else {
      if (schemaKeys.add(key)) {
        visitSchema(allSchemas[key]);
      }
    }
  };

  visitSchema = (SwaggerSchema? schema) {
    if (schema == null || !visitedSchemas.add(schema)) {
      return;
    }
    if (schema.ref.isNotEmpty) {
      visitRef(schema.ref);
    }
    if (schema.originalRef.isNotEmpty) {
      visitRef(schema.originalRef);
    }
    visitSchema(schema.schema);
    visitSchema(schema.items);
    visitSchema(schema.additionalPropertiesSchema);
    for (final prop in schema.properties.values) {
      visitSchema(prop);
    }
    for (final sub in schema.allOf) {
      visitSchema(sub);
    }
    for (final sub in schema.oneOf) {
      visitSchema(sub);
    }
    for (final sub in schema.anyOf) {
      visitSchema(sub);
    }
  };

  visitParameter = (SwaggerRequestParameter? param) {
    if (param == null || !visitedParameters.add(param)) {
      return;
    }
    if (param.ref.isNotEmpty) {
      final key = param.ref.getUnformattedRef();
      parameterKeys.add(key);
      visitParameter(allParameters[key]);
    }
    visitSchema(param.schema);
    if (param.items?.ref.isNotEmpty == true) {
      visitRef(param.items!.ref);
    }
  };

  visitRequestBody = (RequestBody? body) {
    if (body == null || !visitedRequestBodies.add(body)) {
      return;
    }
    if (body.hasRef) {
      visitRef(body.ref);
    }
    visitSchema(body.content?.schema);
    for (final extra in body.additionalContents) {
      visitSchema(extra.schema);
    }
  };

  root.paths.forEach((path, swaggerPath) {
    if (!isPathIncluded(path)) {
      return;
    }
    for (final param in swaggerPath.parameters) {
      visitParameter(param);
    }
    swaggerPath.requests.forEach((requestType, swaggerRequest) {
      if (!supportedRequestTypesSet.contains(requestType.toLowerCase())) {
        return;
      }
      for (final param in swaggerRequest.parameters) {
        visitParameter(param);
      }
      visitRequestBody(swaggerRequest.requestBody);

      final succeedResponses = SwaggerRequestsGenerator.getSucceedResponses(
        responses: swaggerRequest.responses,
      );
      for (final resp in succeedResponses) {
        if (resp.ref.isNotEmpty) {
          visitRef(resp.ref);
        }
        visitSchema(resp.schema);
        visitSchema(resp.content?.schema);
        visitSchema(resp.content?.items);
        if (resp.content?.hasRef == true) {
          visitRef(resp.content!.ref);
        }
      }
    });
  });

  final validatedSchemaLookup = <String, String>{};
  for (final key in allSchemas.keys) {
    validatedSchemaLookup[getValidatedClassName(key)] = key;
  }
  final validatedResponseLookup = <String, String>{};
  for (final key in allResponses.keys) {
    validatedResponseLookup[getValidatedClassName(key)] = key;
  }

  void visitExplicitModelName(String rawName) {
    final cleaned = rawName.removeListOrStream().replaceAll('?', '').trim();
    if (cleaned.isEmpty) {
      return;
    }
    final schemaKey = allSchemas.containsKey(cleaned)
        ? cleaned
        : validatedSchemaLookup[getValidatedClassName(cleaned)];
    if (schemaKey != null && schemaKeys.add(schemaKey)) {
      visitSchema(allSchemas[schemaKey]);
    }
    final responseKey = allResponses.containsKey(cleaned)
        ? cleaned
        : validatedResponseLookup[getValidatedClassName(cleaned)];
    if (responseKey != null && responseKeys.add(responseKey)) {
      visitSchema(allResponses[responseKey]);
    }
  }

  for (final override in options.responseOverrideValueMap) {
    if (override.url.isNotEmpty && !isPathIncluded(override.url)) {
      continue;
    }
    visitExplicitModelName(override.overriddenValue);
  }

  for (final name in options.generateToJsonFor) {
    visitExplicitModelName(name);
  }

  return ReachableSchemaSet(
    schemaKeys: schemaKeys,
    requestBodyKeys: requestBodyKeys,
    responseKeys: responseKeys,
    parameterKeys: parameterKeys,
  );
}
