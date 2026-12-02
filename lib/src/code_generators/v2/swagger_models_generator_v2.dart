import 'package:swagger_dart_code_generator/src/code_generators/enum_model.dart';
import 'package:swagger_dart_code_generator/src/code_generators/generic_wrapper_analyzer.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_models_generator.dart';
import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';

class SwaggerModelsGeneratorV2 extends SwaggerModelsGenerator {
  SwaggerModelsGeneratorV2(super.options);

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
    final definitions = Map<String, SwaggerSchema>.from(root.definitions);
    if (reachable != null) {
      definitions.removeWhere((key, _) => !reachable.schemaKeys.contains(key));
    }
    return generateBase(
      root: root,
      fileName: fileName,
      classes: definitions,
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

    root.definitions.forEach((className, definition) {
      if (reachable != null && !reachable.schemaKeys.contains(className)) {
        return;
      }
      if (definition.isListEnum) {
        results.add(getValidatedClassName(className.capitalize));
      }
    });

    return results.map((element) => 'enums.$element').toList();
  }
}
