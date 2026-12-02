import 'package:swagger_dart_code_generator/src/code_generators/enum_model.dart';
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

  String generateIndexes(List<String> fileNames, GeneratorOptions options) =>
      _getSwaggerAdditionsGenerator(options).generateIndexes(fileNames);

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
  }) => _getSwaggerAdditionsGenerator(options).generateImportsContent(
    swaggerFileName,
    hasModels,
    buildOnlyModels,
    hasEnums,
    separateModels,
    hasModelsFile: hasModelsFile,
    needsJsonEncode: needsJsonEncode,
    needsTypedData: needsTypedData,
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
    GeneratorOptions options,
  ) => _getSwaggerEnumsGenerator(
    root,
    options,
  ).generate(root: root, fileName: fileName, allEnums: allEnums);

  String generateModels(
    SwaggerRoot root,
    String fileName,
    GeneratorOptions options,
    List<EnumModel> allEnums,
  ) => _getSwaggerModelsGenerator(
    root,
    options,
  ).generate(root: root, fileName: fileName, allEnums: allEnums);

  String generateRequests(
    SwaggerRoot root,
    String className,
    String fileName,
    GeneratorOptions options,
    List<EnumModel> allEnums,
  ) => _getSwaggerRequestsGenerator(root, options).generate(
    swaggerRoot: root,
    className: className,
    fileName: fileName,
    allEnums: allEnums,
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
