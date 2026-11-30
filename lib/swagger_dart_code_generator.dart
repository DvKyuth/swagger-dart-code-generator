import 'dart:convert';

import 'package:build/build.dart';
import 'package:dart_style/dart_style.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' show join, normalize;
import 'package:swagger_dart_code_generator/src/extensions/file_name_extensions.dart';
import 'package:swagger_dart_code_generator/src/extensions/yaml_extensions.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_code_generator.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:universal_io/io.dart';
import 'package:yaml/yaml.dart';

///Returns instance of SwaggerDartCodeGenerator
SwaggerDartCodeGenerator swaggerCodeBuilder(BuilderOptions options) => SwaggerDartCodeGenerator(options);

const _inputFileExtensions = ['.swagger', '.json', '.yaml', '.yml'];

const String _outputFileExtension = '.swagger.dart';
const String _outputEnumsFileExtension = '.enums.swagger.dart';
const String _outputModelsFileExtension = '.models.swagger.dart';
const String _outputResponsesFileExtension = '.responses.swagger.dart';
const String _indexFileName = 'client_index.dart';
const String _mappingFileName = 'client_mapping.dart';

Iterable<FileSystemEntity> _getInputFolderFilesList(GeneratorOptions options) {
  final dir = Directory(normalize(options.inputFolder));
  if (!dir.existsSync()) {
    return const [];
  }
  return dir.listSync().where(
        (FileSystemEntity file) =>
            _inputFileExtensions.any((ending) => file.path.endsWith(ending)),
      );
}

///Root library entry
class SwaggerDartCodeGenerator implements Builder {
  SwaggerDartCodeGenerator(BuilderOptions builderOptions) {
    options = GeneratorOptions.fromJson(builderOptions.config);
  }

  @override
  Map<String, List<String>> get buildExtensions =>
      _buildExtensionsCopy ??= _generateExtensions(options);

  Map<String, List<String>>? _buildExtensionsCopy;

  late GeneratorOptions options;

  String _additionalResultPath = '';
  final Set<String> _allFilesList = {};

  DartFormatter? _formatter;

  DartFormatter get formatter {
    _formatter ??= DartFormatter(
      pageWidth: options.pageWidth,
      languageVersion: DartFormatter.latestLanguageVersion,
    );

    return _formatter!;
  }

  String _getAdditionalResultPath(GeneratorOptions options) {
    final filesList = _getInputFolderFilesList(options);

    if (filesList.isNotEmpty) {
      return filesList.first.path;
    }

    if (options.inputUrls.isNotEmpty) {
      final firstUrl = options.inputUrls.first;
      final path = normalize(
        join(
          options.inputFolder,
          firstUrl.fileName ?? getFileNameBase(firstUrl.url),
        ),
      );
      File(path).createSync(recursive: true);
      return path;
    }

    return '';
  }

  Map<String, List<String>> _generateExtensions(GeneratorOptions options) {
    final result = <String, Set<String>>{};

    final filesList = _getInputFolderFilesList(options);

    _additionalResultPath =
        _getAdditionalResultPath(options).replaceAll('\\', '/');

    if (_additionalResultPath.isEmpty) {
      return {};
    }

    final additionalFile = File(_additionalResultPath);
    if (!additionalFile.existsSync()) {
      additionalFile.createSync(recursive: true);
    }

    var out = normalize(options.outputFolder);

    final filesPaths = filesList.map((e) => e.path.replaceAll('\\', '/'));
    final fileNames = filesList.map((e) => getFileNameBase(e.path));

    _allFilesList.clear();
    _allFilesList.addAll(filesPaths);
    _allFilesList.addAll(options.inputUrls.map((e) => e.fileName ?? e.url));

    result[_additionalResultPath] = {};

    for (var url in filesPaths) {
      final name = removeFileExtension(getFileNameBase(url));
      if (name == _additionalResultPath) {
        continue;
      }

      result[url] = {};
      result[url]!.add(join(out, '$name$_outputFileExtension'));
      result[url]!.add(join(out, '$name$_outputEnumsFileExtension'));
      result[url]!.add(join(out, '$name$_outputModelsFileExtension'));
      result[url]!.add(join(out, '$name$_outputResponsesFileExtension'));
    }

    for (var inputUrl in options.inputUrls) {
      if (fileNames.contains(getFileNameBase(inputUrl.fileName ?? inputUrl.url))) {
        continue;
      }

      final name =
          removeFileExtension(getFileNameBase(inputUrl.fileName ?? inputUrl.url));

      result[_additionalResultPath]!.add(join(out, '$name$_outputFileExtension'));
      result[_additionalResultPath]!
          .add(join(out, '$name$_outputEnumsFileExtension'));
      result[_additionalResultPath]!
          .add(join(out, '$name$_outputModelsFileExtension'));
      result[_additionalResultPath]!
          .add(join(out, '$name$_outputResponsesFileExtension'));
    }

    ///Register additional outputs in first input
    result[_additionalResultPath]!.add(join(out, _indexFileName));
    result[_additionalResultPath]!.add(join(out, _mappingFileName));

    return result.map((key, value) => MapEntry(key, value.toList()));
  }

  @override
  Future<void> build(BuildStep buildStep) async {
    if (buildStep.inputId.path == _additionalResultPath) {
      for (final url in options.inputUrls) {
        final fileNameWithExtension = getFileNameBase(url.fileName ?? url.url);

        final contents = await _download(url.url);

        final filePath = join(options.inputFolder, fileNameWithExtension);

        final jsonFile = File(filePath);

        if (jsonFile.existsSync()) {
          jsonFile.deleteSync();
        }

        await File(filePath).create(recursive: true);
        await File(filePath).writeAsString(contents);
      }

      await _generateAdditionalFiles(
        buildStep.inputId,
        buildStep,
        true,
        _allFilesList.toList(),
      );
    }
    final file = File(buildStep.inputId.path);
    var contents = await file.readAsString();

    Map<String, dynamic> contentMap;

    if (buildStep.inputId.path.endsWith('.yaml') ||
        buildStep.inputId.path.endsWith('.yml')) {
      final t = loadYaml(contents) as YamlMap;
      contentMap = t.toMap();
    } else {
      contentMap = jsonDecode(contents) as Map<String, dynamic>;
    }

    final SwaggerRoot parsed = SwaggerRoot.fromJson(contentMap);

    final fileNameWithExtension = getFileNameBase(buildStep.inputId.path);
    final fileNameWithoutExtension = removeFileExtension(fileNameWithExtension);

    await _generateAndWriteFile(
      contents: parsed,
      buildStep: buildStep,
      fileNameWithExtension: fileNameWithExtension,
      fileNameWithoutExtension: fileNameWithoutExtension,
    );
  }

  Future<void> _generateAndWriteFile({
    required SwaggerRoot contents,
    required String fileNameWithoutExtension,
    required String fileNameWithExtension,
    required BuildStep buildStep,
  }) async {
    final codeGenerator = SwaggerCodeGenerator();

    final fileWithoutExtension = removeFileExtension(fileNameWithExtension);

    final allEnums = codeGenerator.generateAllEnums(
      root: contents,
      fileName: fileWithoutExtension,
      options: options,
    );

    final models = codeGenerator.generateModels(
      contents,
      fileWithoutExtension,
      options,
      allEnums,
    );

    final enums = codeGenerator.generateEnums(
      contents,
      fileWithoutExtension,
      allEnums,
      options,
    );

    final imports = codeGenerator.generateImportsContent(
      fileNameWithoutExtension,
      models.contains('@JsonSerializable'),
      options.buildOnlyModels,
      enums.isNotEmpty,
      options.separateModels,
      options,
    );

    final requests = codeGenerator.generateRequests(
      contents,
      getClassNameFromFileName(fileNameWithExtension),
      removeFileExtension(fileNameWithExtension),
      options,
      allEnums,
    );

    final customDecoder = codeGenerator.generateCustomJsonConverter(removeFileExtension(fileNameWithExtension), options);

    final dateToJson = codeGenerator.generateDateToJson(options);

    final copyAssetId = AssetId(buildStep.inputId.package, join(options.outputFolder, '$fileNameWithoutExtension$_outputFileExtension'));

    if (!options.separateModels || !options.buildOnlyModels) {
      await buildStep.writeAsString(copyAssetId, _generateFileContent(imports, requests, options.separateModels ? '' : models, customDecoder, options.separateModels ? '' : dateToJson));
    }

    if (enums.isNotEmpty) {
      ///Write enums
      final formatterEnums = _tryFormatCode(enums);

      final enumsAssetId = AssetId(buildStep.inputId.package, join(options.outputFolder, '$fileNameWithoutExtension$_outputEnumsFileExtension'));

      await buildStep.writeAsString(enumsAssetId, formatterEnums);
    }

    if (options.separateModels) {
      ///Write models to separate file
      final formattedModels = _tryFormatCode(_generateSeparateModelsFileContent(
        models,
        fileNameWithoutExtension,
        dateToJson,
        enums.isNotEmpty,
      ));

      final modelsAssetId = AssetId(buildStep.inputId.package, join(options.outputFolder, '$fileNameWithoutExtension$_outputModelsFileExtension'));

      await buildStep.writeAsString(modelsAssetId, formattedModels);
    }
  }

  String _generateFileContent(String imports, String requests, String models, String customDecoder, String dateToJson) {
    final result = """
$imports

${options.buildOnlyModels ? '' : requests}

$models

${options.buildOnlyModels ? '' : customDecoder}

$dateToJson
""";

    return _tryFormatCode(result);
  }

  String _tryFormatCode(String code) {
    try {
      final formattedResult = formatter.format(code);
      return formattedResult;
    } catch (e) {
      log.warning(
        'Code formatting failed. Please raise an issue on '
        'https://github.com/epam-cross-platform-lab/swagger-dart-code-generator/issues/ '
        'Reason: $e',
      );
      return code;
    }
  }

  Future<void> _generateAdditionalFiles(AssetId inputId, BuildStep buildStep, bool hasModels, List<String> allFiles) async {
    final codeGenerator = SwaggerCodeGenerator();

    final indexAssetId = AssetId(inputId.package, join(options.outputFolder, _indexFileName));

    final imports = codeGenerator.generateIndexes(allFiles, options);

    if (!options.buildOnlyModels) {
      await buildStep.writeAsString(indexAssetId, _tryFormatCode(imports));
    }

    if (options.withConverter && !options.buildOnlyModels) {
      final mappingAssetId = AssetId(inputId.package, join(options.outputFolder, _mappingFileName));

      final mapping = codeGenerator.generateConverterMappings(hasModels, options);

      await buildStep.writeAsString(mappingAssetId, _tryFormatCode(mapping));
    }
  }

  String _generateSeparateModelsFileContent(
    String models,
    String fileNameWithoutExtension,
    String dateToJson,
    bool hasEnums,
  ) {
    final enumsImport = hasEnums ? "import '$fileNameWithoutExtension.enums.swagger.dart' as enums;" : '';

    final overridenModels = options.overridenModels.isEmpty ? '' : options.overridenModels.map((e) => 'import \'${e.importUrl}\';').join('\n');

    return '''
// ignore_for_file: type=lint

import 'package:json_annotation/json_annotation.dart';
import 'package:collection/collection.dart';
import 'dart:convert';

$enumsImport
$overridenModels

    part '$fileNameWithoutExtension.models.swagger.g.dart';

    $models

    $dateToJson
    ''';
  }
}

Future<String> _download(String url) async {
  final uri = Uri.parse(url);
  final response = await http.get(uri).timeout(const Duration(seconds: 30));

  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw HttpException(
      'Failed to download Swagger spec from $url (HTTP ${response.statusCode})',
      uri: uri,
    );
  }

  return response.body;
}
