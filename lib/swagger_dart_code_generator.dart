import 'dart:convert';

import 'package:build/build.dart';
import 'package:dart_style/dart_style.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:recase/recase.dart';
import 'package:swagger_dart_code_generator/src/code_generators/codebase_migrator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/enum_model.dart';
import 'package:swagger_dart_code_generator/src/code_generators/generic_wrapper_analyzer.dart';
import 'package:swagger_dart_code_generator/src/code_generators/migration_model.dart';
import 'package:swagger_dart_code_generator/src/code_generators/schema_deduplicator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_models_generator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v3/swagger_models_generator_v3.dart';
import 'package:swagger_dart_code_generator/src/extensions/file_name_extensions.dart';
import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';
import 'package:swagger_dart_code_generator/src/extensions/yaml_extensions.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_code_generator.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';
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
      if (options.services.isNotEmpty) {
        result[url]!.add(p.posix.join(out, '$name$_outputEnumsFileExtension'));
        result[url]!.add(p.posix.join(out, '$name$_outputModelsFileExtension'));
        for (final serviceKey in options.services.keys) {
          result[url]!.add(
            p.posix.join(out, '$serviceKey$_outputFileExtension'),
          );
        }
      } else {
        result[url]!.add(p.posix.join(out, '$name$_outputFileExtension'));
        result[url]!.add(p.posix.join(out, '$name$_outputEnumsFileExtension'));
        result[url]!.add(p.posix.join(out, '$name$_outputModelsFileExtension'));
      }
    }

    for (final inputUrl in options.inputUrls) {
      final fileBase = getFileNameBase(inputUrl.fileName ?? inputUrl.url);
      if (fileNames.contains(fileBase)) {
        continue;
      }

      _pendingInputUrls.add(inputUrl);
      final name = removeFileExtension(fileBase);

      if (options.services.isNotEmpty) {
        result[_additionalResultPath]!.add(
          p.posix.join(out, '$name$_outputEnumsFileExtension'),
        );
        result[_additionalResultPath]!.add(
          p.posix.join(out, '$name$_outputModelsFileExtension'),
        );
        for (final serviceKey in options.services.keys) {
          result[_additionalResultPath]!.add(
            p.posix.join(out, '$serviceKey$_outputFileExtension'),
          );
        }
      } else {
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
    final normalization = codeGenerator.normalizeRoot(contents, options);
    final normalizedRoot = normalization.root;

    if (options.services.isNotEmpty) {
      await _generateSplitGatewayFiles(
        codeGenerator: codeGenerator,
        root: normalizedRoot,
        normalization: normalization,
        fileNameWithoutExtension: fileNameWithoutExtension,
        fileWithoutExtension: fileWithoutExtension,
        buildStep: buildStep,
      );
      return;
    }

    final allEnums = codeGenerator.generateAllEnums(
      root: normalizedRoot,
      fileName: fileWithoutExtension,
      options: options,
    );

    final wrappers = codeGenerator.analyzeWrappers(
      root: normalizedRoot,
      options: options,
      allEnums: allEnums,
    );

    final models = codeGenerator.generateModels(
      normalizedRoot,
      fileWithoutExtension,
      options,
      allEnums,
      genericWrappers: wrappers,
      dedupTypedefs: normalization.schemaAliases,
    );

    final enums = codeGenerator.generateEnums(
      normalizedRoot,
      fileWithoutExtension,
      allEnums,
      options,
      enumAliases: normalization.enumAliases,
    );

    final hasSerializableModels = models.contains('@JsonSerializable');
    final hasModelsContent = models.trim().isNotEmpty;

    final requests = options.buildOnlyModels
        ? ''
        : codeGenerator.generateRequests(
            normalizedRoot,
            getClassNameFromFileName(fileNameWithExtension),
            removeFileExtension(fileNameWithExtension),
            options,
            allEnums,
            genericWrappers: wrappers,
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

    _runAutoMigrationIfEnabled(
      root: normalizedRoot,
      allEnums: allEnums,
      normalization: normalization,
      wrappers: wrappers,
      requestsCode: requests,
      fileNameWithoutExtension: fileNameWithoutExtension,
      out: out,
    );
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

    final indexFiles = options.services.isNotEmpty
        ? options.services.keys.map((k) => '$k.json').toList()
        : allFiles;
    final extraExports = options.services.isNotEmpty
        ? allFiles
              .map(
                (f) =>
                    "export '${removeFileExtension(getFileNameBase(f))}.models.swagger.dart';",
              )
              .toList()
        : const <String>[];

    final imports = codeGenerator.generateIndexes(
      indexFiles,
      options,
      extraExports: extraExports,
    );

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

  Future<void> _generateSplitGatewayFiles({
    required SwaggerCodeGenerator codeGenerator,
    required SwaggerRoot root,
    required SchemaNormalizationResult normalization,
    required String fileNameWithoutExtension,
    required String fileWithoutExtension,
    required BuildStep buildStep,
  }) async {
    final schemaAliases = normalization.schemaAliases;
    final enumAliases = normalization.enumAliases;
    final hasAnyEmptyInclude = options.services.values.any(
      (s) => s.includePaths.isEmpty,
    );
    final unionIncludePaths = hasAnyEmptyInclude
        ? const <String>[]
        : options.services.values.expand((s) => s.includePaths).toList();

    final unionOptions = options.copyWith(
      separateModels: true,
      includePaths: unionIncludePaths,
    );

    final allEnums = codeGenerator.generateAllEnums(
      root: root,
      fileName: fileWithoutExtension,
      options: unionOptions,
    );
    final wrappers = codeGenerator.analyzeWrappers(
      root: root,
      options: unionOptions,
      allEnums: allEnums,
    );
    final models = codeGenerator.generateModels(
      root,
      fileWithoutExtension,
      unionOptions,
      allEnums,
      genericWrappers: wrappers,
      dedupTypedefs: schemaAliases,
    );
    final enums = codeGenerator.generateEnums(
      root,
      fileWithoutExtension,
      allEnums,
      unionOptions,
      enumAliases: enumAliases,
    );

    final hasSerializableModels = models.contains('@JsonSerializable');
    final hasModelsContent = models.trim().isNotEmpty;
    final dateToJson = codeGenerator.generateDateToJson(unionOptions);
    final out = _posixOutputFolder();

    if (enums.isNotEmpty) {
      final enumsAssetId = AssetId(
        buildStep.inputId.package,
        p.posix.join(
          out,
          '$fileNameWithoutExtension$_outputEnumsFileExtension',
        ),
      );
      await buildStep.writeAsString(enumsAssetId, _tryFormatCode(enums));
    }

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
      p.posix.join(out, '$fileNameWithoutExtension$_outputModelsFileExtension'),
    );
    await buildStep.writeAsString(modelsAssetId, formattedModels);

    if (options.buildOnlyModels) {
      return;
    }

    final allRequestsBuffer = StringBuffer();
    for (final entry in options.services.entries) {
      final serviceFileName = entry.key;
      final serviceConfig = entry.value;
      final serviceOptions = options.copyWith(
        separateModels: true,
        includePaths: serviceConfig.includePaths,
        excludePaths: [...options.excludePaths, ...serviceConfig.excludePaths],
      );
      final serviceClassName = getClassNameFromFileName(
        '$serviceFileName.json',
      );
      final requests = codeGenerator.generateRequests(
        root,
        serviceClassName,
        serviceFileName,
        serviceOptions,
        allEnums,
        genericWrappers: wrappers,
      );
      allRequestsBuffer.writeln(requests);
      final imports = codeGenerator.generateImportsContent(
        serviceFileName,
        hasSerializableModels,
        false,
        enums.isNotEmpty,
        true,
        serviceOptions,
        hasModelsFile: hasModelsContent,
        needsJsonEncode: requests.contains('jsonEncode('),
        needsTypedData: requests.contains('Uint8List'),
        modelsFileName: fileNameWithoutExtension,
        enumsFileName: fileNameWithoutExtension,
      );
      final customDecoder = codeGenerator.generateCustomJsonConverter(
        serviceFileName,
        serviceOptions,
      );

      final serviceAssetId = AssetId(
        buildStep.inputId.package,
        p.posix.join(out, '$serviceFileName$_outputFileExtension'),
      );
      await buildStep.writeAsString(
        serviceAssetId,
        _generateFileContent(imports, requests, '', customDecoder, ''),
      );
    }

    _runAutoMigrationIfEnabled(
      root: root,
      allEnums: allEnums,
      normalization: normalization,
      wrappers: wrappers,
      requestsCode: allRequestsBuffer.toString(),
      fileNameWithoutExtension: fileNameWithoutExtension,
      out: out,
    );
  }

  void _runAutoMigrationIfEnabled({
    required SwaggerRoot root,
    required List<EnumModel> allEnums,
    required SchemaNormalizationResult normalization,
    required GenericWrapperAnalysis wrappers,
    required String requestsCode,
    required String fileNameWithoutExtension,
    required String out,
  }) {
    if (!options.autoMigrate) {
      return;
    }

    final helper = SwaggerModelsGeneratorV3(options);
    final modelRenames = <String, String>{};
    normalization.schemaAliases.forEach((oldKey, newKey) {
      final oldName =
          '${helper.getValidatedClassName(oldKey)}${options.modelPostfix}';
      final newName =
          '${helper.getValidatedClassName(newKey)}${options.modelPostfix}';
      if (oldName != newName) {
        modelRenames[oldName] = newName;
      }
    });

    final enumRenames = <String, String>{};
    final enumHelperRenames = <String, String>{};
    normalization.enumAliases.forEach((oldKey, newKey) {
      final oldName = helper.getValidatedClassName(oldKey);
      final newName = helper.getValidatedClassName(newKey);
      if (oldName != newName) {
        enumRenames[oldName] = newName;
        enumHelperRenames['${oldName.camelCase}FromJson'] =
            '${newName.camelCase}FromJson';
        enumHelperRenames['${oldName.camelCase}ToJson'] =
            '${newName.camelCase}ToJson';
      }
    });

    final genericWrapperTypes = options.autoMigrateGenericWrappers
        ? wrappers.validatedNameToGenericType.map(
            (key, value) => MapEntry(key, value.toDartType(useEnumPrefix: false)),
          )
        : const <String, String>{};
    final genericWrapperRefs = options.autoMigrateGenericWrappers
        ? wrappers.validatedNameToGenericType
        : const <String, GenericTypeRef>{};

    final enumValueRenames = <String, Map<String, String>>{};
    for (final enumModel in allEnums) {
      final escaped = enumModel.collectEscapedValueRenames();
      if (escaped.isNotEmpty) {
        enumValueRenames[enumModel.name] = escaped;
      }
    }
    enumRenames.forEach((oldName, newName) {
      final canonical = enumValueRenames[newName];
      if (canonical != null) {
        enumValueRenames[oldName] = canonical;
      }
    });

    final modelFieldRenames = <String, Map<String, String>>{};
    final modelPropertyTypes = <String, Map<String, String>>{};
    final allSchemas = <String, SwaggerSchema>{
      ...root.definitions,
      ...?root.components?.schemas,
    };
    final reachableKeys = helper.shouldPruneUnusedSchemas
        ? helper.getReachableSchemas(root).schemaKeys
        : null;

    SwaggerSchema unwrapSchema(SwaggerSchema s) {
      var cur = s.unwrappedNullableUnion ?? s;
      if (!cur.hasRef && cur.allOf.length == 1 && cur.allOf.first.hasRef) {
        cur = cur.allOf.first;
      }
      return cur;
    }

    allSchemas.forEach((key, schema) {
      if (reachableKeys != null && !reachableKeys.contains(key)) {
        return;
      }
      final className =
          '${helper.getValidatedClassName(key)}${options.modelPostfix}';
      final props = <String, SwaggerSchema>{...schema.properties};
      for (final sub in schema.allOf) {
        props.addAll(sub.properties);
      }
      if (props.isEmpty) {
        return;
      }
      final fieldRenames = <String, String>{};
      final propTypes = <String, String>{};
      props.forEach((rawPropKey, propSchema) {
        final dartName = SwaggerModelsGenerator.getValidatedParameterName(
          rawPropKey,
        ).asParameterName();
        String? unprefixed;
        if (dartName.startsWith('\$') && dartName.length > 1) {
          unprefixed = dartName.substring(1);
          if (!unprefixed.startsWith('\$')) {
            fieldRenames[unprefixed] = dartName;
          }
        }
        var target = unwrapSchema(propSchema);
        if (target.type == 'array' && target.items != null) {
          target = unwrapSchema(target.items!);
        }
        if (target.hasRef) {
          final rawRef = target.ref.getUnformattedRef();
          final validatedRef = helper.getValidatedClassName(rawRef);
          final targetType = enumValueRenames.containsKey(validatedRef) ||
                  allEnums.any((e) => e.name == validatedRef)
              ? validatedRef
              : '$validatedRef${options.modelPostfix}';
          propTypes[dartName] = targetType;
          if (unprefixed != null) {
            propTypes[unprefixed] = targetType;
          }
        }
      });
      if (fieldRenames.isNotEmpty) {
        modelFieldRenames[className] = fieldRenames;
      }
      if (propTypes.isNotEmpty) {
        modelPropertyTypes[className] = propTypes;
      }
    });
    modelRenames.forEach((oldName, newName) {
      final fRenames = modelFieldRenames[newName];
      if (fRenames != null) {
        modelFieldRenames[oldName] = fRenames;
      }
      final pTypes = modelPropertyTypes[newName];
      if (pTypes != null) {
        modelPropertyTypes[oldName] = pTypes;
      }
    });

    final widenedNullableFields = <String, Set<String>>{};
    normalization.widenedNullableFields.forEach((key, fields) {
      final className =
          '${helper.getValidatedClassName(key)}${options.modelPostfix}';
      widenedNullableFields[className] = fields;
    });
    modelRenames.forEach((oldName, newName) {
      final wFields = widenedNullableFields[newName];
      if (wFields != null) {
        widenedNullableFields[oldName] = wFields;
      }
    });

    final wrapperNullableFields = <String, String>{};
    for (final template in wrappers.templates.values) {
      if (template.isGenericFieldNullable) {
        final wName = helper.getValidatedClassName(template.config.name);
        final fName = SwaggerModelsGenerator.getValidatedParameterName(
          template.config.genericField,
        );
        wrapperNullableFields[wName] = fName;
      }
    }
    wrappers.validatedNameToGenericType.forEach((oldName, ref) {
      final wField = wrapperNullableFields[ref.wrapperName];
      if (wField != null) {
        wrapperNullableFields[oldName] = wField;
      }
    });

    final clientMethodReturnWrappers = _extractClientMethodReturnWrappers(
      requestsCode,
      wrapperNullableFields.keys.toSet(),
    );

    String joinOut(String fileName) =>
        out.isEmpty ? fileName : p.posix.join(out, fileName);

    final targetGeneratedFilePaths = <String>{
      joinOut(_indexFileName),
      joinOut('$fileNameWithoutExtension$_outputEnumsFileExtension'),
      joinOut('$fileNameWithoutExtension$_outputModelsFileExtension'),
      joinOut('$fileNameWithoutExtension$_outputFileExtension'),
      for (final serviceKey in options.services.keys)
        joinOut('$serviceKey$_outputFileExtension'),
    };

    final importUriReplacements =
        options.services.isNotEmpty && options.autoMigrateImports
        ? {
            joinOut('$fileNameWithoutExtension$_outputFileExtension'): joinOut(
              _indexFileName,
            ),
          }
        : const <String, String>{};

    final symbolMap = MigrationSymbolMap(
      modelRenames: modelRenames,
      enumRenames: enumRenames,
      enumHelperRenames: enumHelperRenames,
      genericWrapperTypes: genericWrapperTypes,
      genericWrapperRefs: genericWrapperRefs,
      enumValueRenames: enumValueRenames,
      modelFieldRenames: modelFieldRenames,
      modelPropertyTypes: modelPropertyTypes,
      wrapperNullableFields: wrapperNullableFields,
      clientMethodReturnWrappers: clientMethodReturnWrappers,
      widenedNullableFields: widenedNullableFields,
      targetGeneratedFilePaths: targetGeneratedFilePaths,
      importUriReplacements: importUriReplacements,
    );

    final projectRoot = Directory.current.path;
    final report = CodebaseMigrator().migrate(
      projectRoot: projectRoot,
      symbolMap: symbolMap,
      options: options,
    );

    log.info(report.toSummary());
    for (final warning in report.warnings) {
      log.warning(warning.toString());
    }

    if (options.autoMigrateReportPath.isNotEmpty && !symbolMap.isEmpty) {
      final reportFile = File(
        p.join(projectRoot, options.autoMigrateReportPath),
      );
      reportFile.parent.createSync(recursive: true);
      reportFile.writeAsStringSync(report.toMarkdown());
    }
  }

  static final RegExp _chopperReturnPrefixRegex = RegExp(
    r'Future<\s*chopper\.Response<\s*([A-Za-z_][A-Za-z0-9_]*)',
  );
  static final RegExp _methodNameAfterReturnRegex = RegExp(
    r'^\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(',
  );

  Map<String, String> _extractClientMethodReturnWrappers(
    String requestsCode,
    Set<String> nullableWrappers,
  ) {
    if (requestsCode.isEmpty || nullableWrappers.isEmpty) {
      return const {};
    }
    final result = <String, String>{};
    for (final match in _chopperReturnPrefixRegex.allMatches(requestsCode)) {
      final wrapperName = match.group(1)!;
      if (!nullableWrappers.contains(wrapperName)) {
        continue;
      }
      var depth = 2; // Future< chopper.Response<
      var i = match.start + 'Future<'.length;
      while (i < requestsCode.length &&
          requestsCode.codeUnitAt(i) != 60 /* < */ ) {
        i++;
      }
      i++; // move past '<' of chopper.Response<
      while (i < requestsCode.length && depth > 0) {
        final code = requestsCode.codeUnitAt(i);
        if (code == 60 /* < */ ) {
          depth++;
        } else if (code == 62 /* > */ ) {
          depth--;
        }
        i++;
      }
      if (depth == 0 && i < requestsCode.length) {
        final after = requestsCode.substring(i);
        final nameMatch = _methodNameAfterReturnRegex.firstMatch(after);
        if (nameMatch != null) {
          result[nameMatch.group(1)!] = wrapperName;
        }
      }
    }
    return result;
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
