import 'dart:convert';

import 'package:build/build.dart';
import 'package:dart_style/dart_style.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:swagger_dart_code_generator/src/extensions/file_name_extensions.dart';
import 'package:swagger_dart_code_generator/src/extensions/yaml_extensions.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_code_generator.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:universal_io/io.dart';
import 'package:yaml/yaml.dart';

/// Returns instance of [SwaggerDartCodeGenerator].
SwaggerDartCodeGenerator swaggerCodeBuilder(BuilderOptions options) =>
    SwaggerDartCodeGenerator(options);

const _inputFileExtensions = ['.swagger', '.json', '.yaml', '.yml'];

const String _outputFileExtension = '.swagger.dart';
const String _outputEnumsFileExtension = '.enums.swagger.dart';
const String _outputModelsFileExtension = '.models.swagger.dart';
const String _indexFileName = 'client_index.dart';
const String _mappingFileName = 'client_mapping.dart';

List<File> _getInputFolderFilesList(GeneratorOptions options) {
  if (options.inputFolder.isEmpty) {
    return const [];
  }
  final dir = Directory(p.normalize(options.inputFolder));
  if (!dir.existsSync()) {
    return const [];
  }
  final files =
      dir.listSync().whereType<File>().where((file) {
        final lowerPath = file.path.toLowerCase();
        return _inputFileExtensions.any(lowerPath.endsWith);
      }).toList()..sort(
        (a, b) => a.path
            .replaceAll('\\', '/')
            .compareTo(b.path.replaceAll('\\', '/')),
      );
  return files;
}

/// Root library entry.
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
  final List<InputUrl> _pendingInputUrls = [];

  DartFormatter? _formatter;

  DartFormatter get formatter {
    _formatter ??= DartFormatter(
      pageWidth: options.pageWidth,
      languageVersion: DartFormatter.latestLanguageVersion,
    );

    return _formatter!;
  }

  String _posixOutputFolder() {
    final normalized = p.normalize(options.outputFolder).replaceAll('\\', '/');
    return normalized == '.' ? '' : normalized;
  }

  String _posixInputFolder() {
    if (options.inputFolder.isEmpty) {
      return '';
    }
    return p.normalize(options.inputFolder).replaceAll('\\', '/');
  }

  String _getAdditionalResultPath(GeneratorOptions options) {
    final filesList = _getInputFolderFilesList(options);

    if (filesList.isNotEmpty) {
      return filesList.first.path.replaceAll('\\', '/');
    }

    if (options.inputUrls.isNotEmpty) {
      final firstUrl = options.inputUrls.first;
      final path = p
          .normalize(
            p.join(
              options.inputFolder,
              firstUrl.fileName ?? getFileNameBase(firstUrl.url),
            ),
          )
          .replaceAll('\\', '/');
      File(path).createSync(recursive: true);
      return path;
    }

    return '';
  }

  Map<String, List<String>> _generateExtensions(GeneratorOptions options) {
    final result = <String, Set<String>>{};

    final filesList = _getInputFolderFilesList(options);

    _additionalResultPath = _getAdditionalResultPath(options);

    if (_additionalResultPath.isEmpty) {
      return {};
    }

    final additionalFile = File(_additionalResultPath);
    if (!additionalFile.existsSync()) {
      additionalFile.createSync(recursive: true);
    }

    final out = _posixOutputFolder();

    final filesPaths = filesList.map((e) => e.path.replaceAll('\\', '/'));
    final fileNames = filesList.map((e) => getFileNameBase(e.path)).toSet();

    _allFilesList.clear();
    _pendingInputUrls.clear();
    final seenBaseNames = <String>{};

    for (final filePath in filesPaths) {
      final baseName = getFileNameBase(filePath);
      if (seenBaseNames.add(baseName)) {
        _allFilesList.add(filePath);
      }
    }

    for (final inputUrl in options.inputUrls) {
      final baseName = getFileNameBase(inputUrl.fileName ?? inputUrl.url);
      if (seenBaseNames.add(baseName)) {
        _allFilesList.add(inputUrl.fileName ?? inputUrl.url);
      }
    }

    result[_additionalResultPath] = {};

    for (final url in filesPaths) {
      final name = removeFileExtension(getFileNameBase(url));

      result.putIfAbsent(url, () => {});
      result[url]!.add(p.posix.join(out, '$name$_outputFileExtension'));
      result[url]!.add(p.posix.join(out, '$name$_outputEnumsFileExtension'));
      result[url]!.add(p.posix.join(out, '$name$_outputModelsFileExtension'));
    }

    for (final inputUrl in options.inputUrls) {
      final fileBase = getFileNameBase(inputUrl.fileName ?? inputUrl.url);
      if (fileNames.contains(fileBase)) {
        continue;
      }

      _pendingInputUrls.add(inputUrl);
      final name = removeFileExtension(fileBase);

      result[_additionalResultPath]!.add(
        p.posix.join(out, '$name$_outputFileExtension'),
      );
      result[_additionalResultPath]!.add(
        p.posix.join(out, '$name$_outputEnumsFileExtension'),
      );
      result[_additionalResultPath]!.add(
        p.posix.join(out, '$name$_outputModelsFileExtension'),
      );
    }

    /// Register additional outputs in first input.
    result[_additionalResultPath]!.add(p.posix.join(out, _indexFileName));
    result[_additionalResultPath]!.add(p.posix.join(out, _mappingFileName));

    return result.map((key, value) => MapEntry(key, value.toList()));
  }

  @override
  Future<void> build(BuildStep buildStep) async {
    final downloadedContentsByPath = <String, String>{};

    if (buildStep.inputId.path == _additionalResultPath) {
      if (options.inputUrls.isNotEmpty) {
        final client = http.Client();
        try {
          for (final url in options.inputUrls) {
            final fileNameWithExtension = getFileNameBase(
              url.fileName ?? url.url,
            );
            final contents = await _download(url.url, client: client);
            final filePath = p
                .normalize(p.join(_posixInputFolder(), fileNameWithExtension))
                .replaceAll('\\', '/');

            final targetFile = File(filePath);
            if (!targetFile.existsSync()) {
              await targetFile.create(recursive: true);
            }
            await targetFile.writeAsString(contents);
            downloadedContentsByPath[filePath] = contents;
          }
        } finally {
          client.close();
        }
      }

      await _generateAdditionalFiles(
        buildStep.inputId,
        buildStep,
        true,
        _allFilesList.toList(),
      );

      for (final pendingUrl in _pendingInputUrls) {
        final fileNameWithExtension = getFileNameBase(
          pendingUrl.fileName ?? pendingUrl.url,
        );
        final filePath = p
            .normalize(p.join(_posixInputFolder(), fileNameWithExtension))
            .replaceAll('\\', '/');
        if (filePath == _additionalResultPath) {
          continue;
        }
        final pendingContents =
            downloadedContentsByPath[filePath] ??
            await File(filePath).readAsString();
        final parsedPending = _parseSwaggerContent(pendingContents, filePath);
        await _generateAndWriteFile(
          contents: parsedPending,
          buildStep: buildStep,
          fileNameWithExtension: fileNameWithExtension,
          fileNameWithoutExtension: removeFileExtension(fileNameWithExtension),
        );
      }
    }

    final contents =
        downloadedContentsByPath[buildStep.inputId.path] ??
        await File(buildStep.inputId.path).readAsString();

    final parsed = _parseSwaggerContent(contents, buildStep.inputId.path);

    final fileNameWithExtension = getFileNameBase(buildStep.inputId.path);
    final fileNameWithoutExtension = removeFileExtension(fileNameWithExtension);

    await _generateAndWriteFile(
      contents: parsed,
      buildStep: buildStep,
      fileNameWithExtension: fileNameWithExtension,
      fileNameWithoutExtension: fileNameWithoutExtension,
    );
  }

  SwaggerRoot _parseSwaggerContent(String contents, String filePath) {
    final lowerPath = filePath.toLowerCase();
    final trimmed = contents.trimLeft();
    final isYaml =
        lowerPath.endsWith('.yaml') ||
        lowerPath.endsWith('.yml') ||
        (!trimmed.startsWith('{') && !trimmed.startsWith('['));

    final Map<String, dynamic> contentMap;
    if (isYaml) {
      final loaded = loadYaml(contents);
      if (loaded is! YamlMap) {
        throw FormatException(
          'Expected a YAML map at root of Swagger/OpenAPI spec "$filePath".',
        );
      }
      contentMap = loaded.toMap();
    } else {
      final decoded = jsonDecode(contents);
      if (decoded is! Map<String, dynamic>) {
        throw FormatException(
          'Expected a JSON object at root of Swagger/OpenAPI spec "$filePath".',
        );
      }
      contentMap = decoded;
    }

    return SwaggerRoot.fromJson(contentMap);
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

    final hasSerializableModels = models.contains('@JsonSerializable');
    final hasModelsContent = models.trim().isNotEmpty;

    final requests = options.buildOnlyModels
        ? ''
        : codeGenerator.generateRequests(
            contents,
            getClassNameFromFileName(fileNameWithExtension),
            removeFileExtension(fileNameWithExtension),
            options,
            allEnums,
          );

    final imports = codeGenerator.generateImportsContent(
      fileNameWithoutExtension,
      hasSerializableModels,
      options.buildOnlyModels,
      enums.isNotEmpty,
      options.separateModels,
      options,
      hasModelsFile: hasModelsContent,
      needsJsonEncode: requests.contains('jsonEncode('),
      needsTypedData: requests.contains('Uint8List'),
    );

    final customDecoder = options.buildOnlyModels
        ? ''
        : codeGenerator.generateCustomJsonConverter(
            removeFileExtension(fileNameWithExtension),
            options,
          );

    final dateToJson = codeGenerator.generateDateToJson(options);

    final out = _posixOutputFolder();
    final copyAssetId = AssetId(
      buildStep.inputId.package,
      p.posix.join(out, '$fileNameWithoutExtension$_outputFileExtension'),
    );

    if (!options.separateModels || !options.buildOnlyModels) {
      await buildStep.writeAsString(
        copyAssetId,
        _generateFileContent(
          imports,
          requests,
          options.separateModels ? '' : models,
          customDecoder,
          options.separateModels ? '' : dateToJson,
        ),
      );
    }

    if (enums.isNotEmpty) {
      final formatterEnums = _tryFormatCode(enums);

      final enumsAssetId = AssetId(
        buildStep.inputId.package,
        p.posix.join(
          out,
          '$fileNameWithoutExtension$_outputEnumsFileExtension',
        ),
      );

      await buildStep.writeAsString(enumsAssetId, formatterEnums);
    }

    if (options.separateModels) {
      final formattedModels = _tryFormatCode(
        _generateSeparateModelsFileContent(
          models,
          fileNameWithoutExtension,
          dateToJson,
          enums.isNotEmpty,
          hasSerializableModels: hasSerializableModels,
        ),
      );

      final modelsAssetId = AssetId(
        buildStep.inputId.package,
        p.posix.join(
          out,
          '$fileNameWithoutExtension$_outputModelsFileExtension',
        ),
      );

      await buildStep.writeAsString(modelsAssetId, formattedModels);
    }
  }

  String _generateFileContent(
    String imports,
    String requests,
    String models,
    String customDecoder,
    String dateToJson,
  ) {
    final result =
        '''
$imports

${options.buildOnlyModels ? '' : requests}

$models

${options.buildOnlyModels ? '' : customDecoder}

$dateToJson
''';

    return _tryFormatCode(result);
  }

  String _tryFormatCode(String code) {
    try {
      return formatter.format(code);
    } catch (e) {
      log.warning(
        'Code formatting failed. Please raise an issue on '
        'https://github.com/epam-cross-platform-lab/swagger-dart-code-generator/issues/ '
        'Reason: $e',
      );
      return code;
    }
  }

  Future<void> _generateAdditionalFiles(
    AssetId inputId,
    BuildStep buildStep,
    bool hasModels,
    List<String> allFiles,
  ) async {
    final codeGenerator = SwaggerCodeGenerator();
    final out = _posixOutputFolder();

    final indexAssetId = AssetId(
      inputId.package,
      p.posix.join(out, _indexFileName),
    );

    final imports = codeGenerator.generateIndexes(allFiles, options);

    if (!options.buildOnlyModels) {
      await buildStep.writeAsString(indexAssetId, _tryFormatCode(imports));
    }

    if (options.withConverter && !options.buildOnlyModels) {
      final mappingAssetId = AssetId(
        inputId.package,
        p.posix.join(out, _mappingFileName),
      );

      final mapping = codeGenerator.generateConverterMappings(
        hasModels,
        options,
      );

      await buildStep.writeAsString(mappingAssetId, _tryFormatCode(mapping));
    }
  }

  String _generateSeparateModelsFileContent(
    String models,
    String fileNameWithoutExtension,
    String dateToJson,
    bool hasEnums, {
    bool? hasSerializableModels,
  }) {
    final isSerializable =
        hasSerializableModels ?? models.contains('@JsonSerializable');
    final enumsImport = hasEnums
        ? "import '$fileNameWithoutExtension.enums.swagger.dart' as enums;\n"
        : '';

    final overridenModels = options.overridenModels
        .where((e) => e.fileName == fileNameWithoutExtension)
        .map((e) => "import '${e.importUrl}';")
        .toSet()
        .join('\n');

    final customImports = options.importPaths
        .map((e) => "import '$e';")
        .toSet()
        .join('\n');

    final jsonAliasImport = options.scalars.isNotEmpty
        ? "import 'package:json_annotation/json_annotation.dart' as json;\n"
        : '';

    final convertImport = options.overrideToString
        ? "import 'dart:convert';\n"
        : '';

    final partLine = isSerializable
        ? "part '$fileNameWithoutExtension.models.swagger.g.dart';\n"
        : '';

    return '''
// ignore_for_file: type=lint

import 'package:json_annotation/json_annotation.dart';
${jsonAliasImport}import 'package:collection/collection.dart';
$convertImport$enumsImport$overridenModels
$customImports

$partLine
$models

$dateToJson
''';
  }
}

Future<String> _download(String url, {http.Client? client}) async {
  final uri = Uri.parse(url);
  final ownedClient = client == null;
  final effectiveClient = client ?? http.Client();
  try {
    final response = await effectiveClient
        .get(uri)
        .timeout(const Duration(seconds: 30));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException(
        'Failed to download Swagger spec from $url (HTTP ${response.statusCode})',
        uri: uri,
      );
    }

    return response.body;
  } finally {
    if (ownedClient) {
      effectiveClient.close();
    }
  }
}
