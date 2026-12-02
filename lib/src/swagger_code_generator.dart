import 'package:swagger_dart_code_generator/src/code_generators/enum_model.dart';
import 'package:swagger_dart_code_generator/src/code_generators/generic_wrapper_analyzer.dart';
import 'package:swagger_dart_code_generator/src/code_generators/schema_deduplicator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_additions_generator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_enums_generator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_models_generator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_requests_generator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v2/swagger_enums_generator_v2.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v2/swagger_models_generator_v2.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v3/swagger_enums_generator_v3.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v3/swagger_models_generator_v3.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';

class SwaggerCodeGenerator {
  int _getApiVersion(SwaggerRoot root) {
    final openApi = root.openapiVersion;
    return openApi != null ? 3 : 2;
  }

  SchemaNormalizationResult normalizeRoot(
    SwaggerRoot root,
    GeneratorOptions options,
  ) => normalizeSchemas(root, options);

  GenericWrapperAnalysis analyzeWrappers({
    required SwaggerRoot root,
    required GeneratorOptions options,
    required List<EnumModel> allEnums,
  }) {
    final modelsGen = _getSwaggerModelsGenerator(root, options);
    final reachable = modelsGen.shouldPruneUnusedSchemas
        ? modelsGen.getReachableSchemas(root)
        : null;
    return analyzeGenericWrappers(
      root: root,
      options: options,
      getValidatedClassName: modelsGen.getValidatedClassName,
      enumNames: allEnums.map((e) => e.name).toSet(),
      reachableSchemaKeys: reachable?.schemaKeys,
    );
  }

  String generateIndexes(
    List<String> fileNames,
    GeneratorOptions options, {
    List<String> extraExports = const [],
  }) => _getSwaggerAdditionsGenerator(
    options,
  ).generateIndexes(fileNames, extraExports: extraExports);

  String generateConverterMappings(bool hasModels, GeneratorOptions options) =>
      _getSwaggerAdditionsGenerator(
        options,
      ).generateConverterMappings(hasModels);

  String generateImportsContent(
    String swaggerFileName,
    bool hasModels,
    bool buildOnlyModels,
    bool hasEnums,
    bool separateModels,
    GeneratorOptions options, {
    bool? hasModelsFile,
    bool needsJsonEncode = false,
    bool needsTypedData = false,
    String? modelsFileName,
    String? enumsFileName,
  }) => _getSwaggerAdditionsGenerator(options).generateImportsContent(
    swaggerFileName,
    hasModels,
    buildOnlyModels,
    hasEnums,
    separateModels,
    hasModelsFile: hasModelsFile,
    needsJsonEncode: needsJsonEncode,
    needsTypedData: needsTypedData,
    modelsFileName: modelsFileName,
    enumsFileName: enumsFileName,
  );

  List<EnumModel> generateAllEnums({
    required SwaggerRoot root,
    required String fileName,
    required GeneratorOptions options,
  }) => _getSwaggerEnumsGenerator(
    root,
    options,
  ).generateAllEnums(fileName: fileName, root: root);

  String generateEnums(
    SwaggerRoot root,
    String fileName,
    List<EnumModel> allEnums,
    GeneratorOptions options, {
    Map<String, String> enumAliases = const {},
  }) => _getSwaggerEnumsGenerator(root, options).generate(
    root: root,
    fileName: fileName,
    allEnums: allEnums,
    enumAliases: enumAliases,
  );

  String generateModels(
    SwaggerRoot root,
    String fileName,
    GeneratorOptions options,
    List<EnumModel> allEnums, {
    GenericWrapperAnalysis? genericWrappers,
    Map<String, String> dedupTypedefs = const {},
  }) => _getSwaggerModelsGenerator(root, options).generate(
    root: root,
    fileName: fileName,
    allEnums: allEnums,
    genericWrappers: genericWrappers,
    dedupTypedefs: dedupTypedefs,
  );

  String generateRequests(
    SwaggerRoot root,
    String className,
    String fileName,
    GeneratorOptions options,
    List<EnumModel> allEnums, {
    GenericWrapperAnalysis? genericWrappers,
  }) => _getSwaggerRequestsGenerator(root, options).generate(
    swaggerRoot: root,
    className: className,
    fileName: fileName,
    allEnums: allEnums,
    genericWrappers: genericWrappers,
  );

  String generateCustomJsonConverter(
    String fileName,
    GeneratorOptions options,
  ) => _getSwaggerAdditionsGenerator(
    options,
  ).generateCustomJsonConverter(fileName);

  String generateDateToJson(GeneratorOptions options) =>
      _getSwaggerAdditionsGenerator(options).generateDateToJson();

  SwaggerAdditionsGenerator _getSwaggerAdditionsGenerator(
    GeneratorOptions options,
  ) => SwaggerAdditionsGenerator(options);

  SwaggerEnumsGenerator _getSwaggerEnumsGenerator(
    SwaggerRoot root,
    GeneratorOptions options,
  ) => _getApiVersion(root) == 3
      ? SwaggerEnumsGeneratorV3(options)
      : SwaggerEnumsGeneratorV2(options);

  SwaggerModelsGenerator _getSwaggerModelsGenerator(
    SwaggerRoot root,
    GeneratorOptions options,
  ) => _getApiVersion(root) == 3
      ? SwaggerModelsGeneratorV3(options)
      : SwaggerModelsGeneratorV2(options);

  SwaggerRequestsGenerator _getSwaggerRequestsGenerator(
    SwaggerRoot root,
    GeneratorOptions options,
  ) => SwaggerRequestsGenerator(options);
}
