import 'package:swagger_dart_code_generator/src/code_generators/enum_model.dart';
import 'package:swagger_dart_code_generator/src/code_generators/generic_wrapper_analyzer.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_models_generator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v2/swagger_models_generator_v2.dart';
import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';

class SwaggerModelsGeneratorV3 extends SwaggerModelsGenerator {
  SwaggerModelsGeneratorV3(super.options);

  @override
  String generate({
    required SwaggerRoot root,
    required String fileName,
    required List<EnumModel> allEnums,
    GenericWrapperAnalysis? genericWrappers,
    Map<String, String> dedupTypedefs = const {},
  }) {
    final reachable = shouldPruneUnusedSchemas
        ? getReachableSchemas(root)
        : null;
    final components = root.components;
    final rawComponentRequestBodies = <String, SwaggerSchema>{
      ...?components?.requestBodies,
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
    final responses = <String, SwaggerSchema>{...?components?.responses};
    if (reachable != null) {
      responses.removeWhere((key, _) => !reachable.responseKeys.contains(key));
    }

    final formattedRequestBodies = <String, SwaggerSchema>{};
    requestBodies.forEach((key, value) {
      formattedRequestBodies['$key\$RequestBody'] = value;
    });

    final formattedResponses = <String, SwaggerSchema>{};
    responses.forEach((key, value) {
      formattedResponses['$key\$Response'] = value;
    });

    final definitions = <String, SwaggerSchema>{...root.definitions};
    final componentSchemas = <String, SwaggerSchema>{...?components?.schemas};
    if (reachable != null) {
      definitions.removeWhere((key, _) => !reachable.schemaKeys.contains(key));
      componentSchemas.removeWhere(
        (key, _) => !reachable.schemaKeys.contains(key),
      );
    }

    final allClasses = {
      ...definitions,
      ...componentSchemas,
      ...formattedResponses,
      ...formattedRequestBodies,
    };

    final distinctClasses = <String, SwaggerSchema>{};
    allClasses.forEach(
      (key, value) => distinctClasses[getValidatedClassName(key)] = value,
    );

    return generateBase(
      root: root,
      fileName: fileName,
      classes: distinctClasses,
      generateEnumsMethods: true,
      allEnums: allEnums,
      genericWrappers: genericWrappers,
      dedupTypedefs: dedupTypedefs,
    );
  }

  @override
  List<String> getAllListEnumNames(SwaggerRoot root) {
    final results = <String>[];
    final reachable = shouldPruneUnusedSchemas
        ? getReachableSchemas(root)
        : null;

    final schemas = root.components?.schemas;

    if (schemas != null) {
      schemas.forEach((className, schema) {
        if (reachable != null && !reachable.schemaKeys.contains(className)) {
          return;
        }
        if (schema.isListEnum) {
          results.add(getValidatedClassName(className.capitalize));
        }
      });
    }

    return results.map((element) => 'enums.$element').toList();
  }
}
