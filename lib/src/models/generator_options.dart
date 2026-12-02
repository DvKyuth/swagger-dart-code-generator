import 'package:json_annotation/json_annotation.dart';

part 'generator_options.g.dart';

@JsonSerializable(fieldRename: FieldRename.snake, anyMap: true)
class GeneratorOptions {
  /// Instantiate generator options.
  GeneratorOptions({
    this.withBaseUrl = true,
    this.addBasePathToRequests = false,
    this.withConverter = true,
    this.ignoreHeaders = false,
    this.separateModels = false,
    this.classesWithNullabeLists = const [],
    this.buildOnlyModels = false,
    this.defaultValuesMap = const <DefaultValueMap>[],
    this.defaultHeaderValuesMap = const <DefaultHeaderValueMap>[],
    this.responseOverrideValueMap = const <ResponseOverrideValueMap>[],
    this.inputFolder = '',
    required this.outputFolder,
    this.enumsCaseSensitive = true,
    this.useRequiredAttributeForHeaders = true,
    this.usePathForRequestNames = true,
    this.includeIfNull,
    this.modelPostfix = '',
    this.customReturnType = '',
    this.includePaths = const [],
    this.importPaths = const [],
    this.excludePaths = const [],
    this.inputUrls = const [],
    this.nullableModels = const [],
    this.cutFromModelNames = const [],
    this.additionalHeaders = const [],
    this.overrideEqualsAndHashcode = true,
    this.overrideToString = true,
    this.pageWidth,
    this.scalars = const {},
    this.overridenModels = const [],
    this.generateToJsonFor = const [],
    this.includeNullQueryVars = false,
    this.multipartFileType = 'List<int>',
    this.binaryFileType = 'List<int>',
    this.urlencodedFileType = 'Map<String, String>',
    this.generateFirstSucceedResponse = true,
    this.pruneUnusedModels,
    this.deduplicatePrefixes = const [],
    this.schemaAliases = const {},
    this.mergeCompatibleModels = false,
    this.minSharedFieldsRatio = 0.5,
    this.emitDedupTypedefs = false,
    this.genericWrappers = const [],
    this.services = const {},
    this.autoMigrate = false,
    this.autoMigrateDryRun = false,
    this.autoMigratePaths = const ['lib'],
    this.autoMigrateExclude = const [],
    this.autoMigrateGenericWrappers = true,
    this.autoMigrateImports = true,
    this.autoMigrateReportPath = '',
  });

  /// Build options from a JSON map.
  factory GeneratorOptions.fromJson(Map<String, dynamic> json) =>
      _$GeneratorOptionsFromJson(json);

  final bool usePathForRequestNames;
  final bool generateFirstSucceedResponse;
  final bool? pruneUnusedModels;
  final bool withBaseUrl;
  final bool addBasePathToRequests;
  final bool includeNullQueryVars;
  final int? pageWidth;
  final bool overrideToString;
  final bool overrideEqualsAndHashcode;
  final String multipartFileType;
  final String binaryFileType;
  final String urlencodedFileType;
  final bool withConverter;
  final Map<String, CustomScalar> scalars;
  @JsonKey(readValue: _readOverridenModels)
  final List<OverridenModelsItem> overridenModels;
  final List<String> generateToJsonFor;
  final List<String> additionalHeaders;
  final List<InputUrl> inputUrls;
  final List<String> nullableModels;
  final bool separateModels;
  final bool useRequiredAttributeForHeaders;
  final bool ignoreHeaders;
  final bool enumsCaseSensitive;
  final bool? includeIfNull;
  @JsonKey(defaultValue: '')
  final String inputFolder;
  final String outputFolder;
  @JsonKey(readValue: _readClassesWithNullableLists)
  final List<String> classesWithNullabeLists;
  @JsonKey(fromJson: _cutFromModelNamesFromJson)
  final List<String> cutFromModelNames;
  final bool buildOnlyModels;
  final String modelPostfix;
  final List<DefaultValueMap> defaultValuesMap;
  final List<DefaultHeaderValueMap> defaultHeaderValuesMap;
  final List<ResponseOverrideValueMap> responseOverrideValueMap;
  final List<String> includePaths;
  final List<String> importPaths;
  final String customReturnType;
  final List<String> excludePaths;
  final List<String> deduplicatePrefixes;
  final Map<String, String> schemaAliases;
  final bool mergeCompatibleModels;
  final double minSharedFieldsRatio;
  final bool emitDedupTypedefs;
  @JsonKey(fromJson: _genericWrappersFromJson, toJson: _genericWrappersToJson)
  final List<GenericWrapperConfig> genericWrappers;
  @JsonKey(fromJson: _servicesFromJson, toJson: _servicesToJson)
  final Map<String, ServiceGroupConfig> services;
  final bool autoMigrate;
  final bool autoMigrateDryRun;
  final List<String> autoMigratePaths;
  final List<String> autoMigrateExclude;
  final bool autoMigrateGenericWrappers;
  final bool autoMigrateImports;
  final String autoMigrateReportPath;

  /// Creates a copy of this options instance with selected fields replaced.
  GeneratorOptions copyWith({
    bool? withBaseUrl,
    bool? addBasePathToRequests,
    bool? withConverter,
    bool? ignoreHeaders,
    bool? separateModels,
    List<String>? classesWithNullabeLists,
    bool? buildOnlyModels,
    List<DefaultValueMap>? defaultValuesMap,
    List<DefaultHeaderValueMap>? defaultHeaderValuesMap,
    List<ResponseOverrideValueMap>? responseOverrideValueMap,
    String? inputFolder,
    String? outputFolder,
    bool? enumsCaseSensitive,
    bool? useRequiredAttributeForHeaders,
    bool? usePathForRequestNames,
    bool? includeIfNull,
    String? modelPostfix,
    String? customReturnType,
    List<String>? includePaths,
    List<String>? importPaths,
    List<String>? excludePaths,
    List<InputUrl>? inputUrls,
    List<String>? nullableModels,
    List<String>? cutFromModelNames,
    List<String>? additionalHeaders,
    bool? overrideEqualsAndHashcode,
    bool? overrideToString,
    int? pageWidth,
    Map<String, CustomScalar>? scalars,
    List<OverridenModelsItem>? overridenModels,
    List<String>? generateToJsonFor,
    bool? includeNullQueryVars,
    String? multipartFileType,
    String? binaryFileType,
    String? urlencodedFileType,
    bool? generateFirstSucceedResponse,
    bool? pruneUnusedModels,
    List<String>? deduplicatePrefixes,
    Map<String, String>? schemaAliases,
    bool? mergeCompatibleModels,
    double? minSharedFieldsRatio,
    bool? emitDedupTypedefs,
    List<GenericWrapperConfig>? genericWrappers,
    Map<String, ServiceGroupConfig>? services,
    bool? autoMigrate,
    bool? autoMigrateDryRun,
    List<String>? autoMigratePaths,
    List<String>? autoMigrateExclude,
    bool? autoMigrateGenericWrappers,
    bool? autoMigrateImports,
    String? autoMigrateReportPath,
  }) {
    return GeneratorOptions(
      withBaseUrl: withBaseUrl ?? this.withBaseUrl,
      addBasePathToRequests:
          addBasePathToRequests ?? this.addBasePathToRequests,
      withConverter: withConverter ?? this.withConverter,
      ignoreHeaders: ignoreHeaders ?? this.ignoreHeaders,
      separateModels: separateModels ?? this.separateModels,
      classesWithNullabeLists:
          classesWithNullabeLists ?? this.classesWithNullabeLists,
      buildOnlyModels: buildOnlyModels ?? this.buildOnlyModels,
      defaultValuesMap: defaultValuesMap ?? this.defaultValuesMap,
      defaultHeaderValuesMap:
          defaultHeaderValuesMap ?? this.defaultHeaderValuesMap,
      responseOverrideValueMap:
          responseOverrideValueMap ?? this.responseOverrideValueMap,
      inputFolder: inputFolder ?? this.inputFolder,
      outputFolder: outputFolder ?? this.outputFolder,
      enumsCaseSensitive: enumsCaseSensitive ?? this.enumsCaseSensitive,
      useRequiredAttributeForHeaders:
          useRequiredAttributeForHeaders ?? this.useRequiredAttributeForHeaders,
      usePathForRequestNames:
          usePathForRequestNames ?? this.usePathForRequestNames,
      includeIfNull: includeIfNull ?? this.includeIfNull,
      modelPostfix: modelPostfix ?? this.modelPostfix,
      customReturnType: customReturnType ?? this.customReturnType,
      includePaths: includePaths ?? this.includePaths,
      importPaths: importPaths ?? this.importPaths,
      excludePaths: excludePaths ?? this.excludePaths,
      inputUrls: inputUrls ?? this.inputUrls,
      nullableModels: nullableModels ?? this.nullableModels,
      cutFromModelNames: cutFromModelNames ?? this.cutFromModelNames,
      additionalHeaders: additionalHeaders ?? this.additionalHeaders,
      overrideEqualsAndHashcode:
          overrideEqualsAndHashcode ?? this.overrideEqualsAndHashcode,
      overrideToString: overrideToString ?? this.overrideToString,
      pageWidth: pageWidth ?? this.pageWidth,
      scalars: scalars ?? this.scalars,
      overridenModels: overridenModels ?? this.overridenModels,
      generateToJsonFor: generateToJsonFor ?? this.generateToJsonFor,
      includeNullQueryVars: includeNullQueryVars ?? this.includeNullQueryVars,
      multipartFileType: multipartFileType ?? this.multipartFileType,
      binaryFileType: binaryFileType ?? this.binaryFileType,
      urlencodedFileType: urlencodedFileType ?? this.urlencodedFileType,
      generateFirstSucceedResponse:
          generateFirstSucceedResponse ?? this.generateFirstSucceedResponse,
      pruneUnusedModels: pruneUnusedModels ?? this.pruneUnusedModels,
      deduplicatePrefixes: deduplicatePrefixes ?? this.deduplicatePrefixes,
      schemaAliases: schemaAliases ?? this.schemaAliases,
      mergeCompatibleModels:
          mergeCompatibleModels ?? this.mergeCompatibleModels,
      minSharedFieldsRatio: minSharedFieldsRatio ?? this.minSharedFieldsRatio,
      emitDedupTypedefs: emitDedupTypedefs ?? this.emitDedupTypedefs,
      genericWrappers: genericWrappers ?? this.genericWrappers,
      services: services ?? this.services,
      autoMigrate: autoMigrate ?? this.autoMigrate,
      autoMigrateDryRun: autoMigrateDryRun ?? this.autoMigrateDryRun,
      autoMigratePaths: autoMigratePaths ?? this.autoMigratePaths,
      autoMigrateExclude: autoMigrateExclude ?? this.autoMigrateExclude,
      autoMigrateGenericWrappers:
          autoMigrateGenericWrappers ?? this.autoMigrateGenericWrappers,
      autoMigrateImports: autoMigrateImports ?? this.autoMigrateImports,
      autoMigrateReportPath:
          autoMigrateReportPath ?? this.autoMigrateReportPath,
    );
  }

  /// Convert this options instance to JSON.
  Map<String, dynamic> toJson() => _$GeneratorOptionsToJson(this);
}

@JsonSerializable(fieldRename: FieldRename.snake, anyMap: true)
class DefaultValueMap {
  DefaultValueMap({required this.typeName, required this.defaultValue});

  /// Build a default value map from a JSON map.
  factory DefaultValueMap.fromJson(Map<String, dynamic> json) =>
      _$DefaultValueMapFromJson(json);

  @JsonKey(defaultValue: '')
  final String typeName;

  @JsonKey(defaultValue: '')
  final String defaultValue;

  /// Convert this default value map instance to JSON.
  Map<String, dynamic> toJson() => _$DefaultValueMapToJson(this);
}

@JsonSerializable(fieldRename: FieldRename.snake, anyMap: true)
class ResponseOverrideValueMap {
  ResponseOverrideValueMap({
    required this.url,
    required this.method,
    required this.overriddenValue,
  });

  /// Build a default value map from a JSON map.
  factory ResponseOverrideValueMap.fromJson(Map<String, dynamic> json) =>
      _$ResponseOverrideValueMapFromJson(json);

  @JsonKey(defaultValue: '')
  final String url;

  @JsonKey(defaultValue: '')
  final String method;

  @JsonKey(defaultValue: '')
  final String overriddenValue;

  /// Convert this default value map instance to JSON.
  Map<String, dynamic> toJson() => _$ResponseOverrideValueMapToJson(this);
}

@JsonSerializable(fieldRename: FieldRename.snake, anyMap: true)
class DefaultHeaderValueMap {
  DefaultHeaderValueMap({required this.headerName, required this.defaultValue});

  @JsonKey(defaultValue: '')
  final String headerName;

  @JsonKey(defaultValue: '')
  final String defaultValue;

  Map<String, dynamic> toJson() => _$DefaultHeaderValueMapToJson(this);

  factory DefaultHeaderValueMap.fromJson(Map<String, dynamic> json) =>
      _$DefaultHeaderValueMapFromJson(json);
}

@JsonSerializable(fieldRename: FieldRename.snake, anyMap: true)
class InputUrl {
  InputUrl({required this.url, this.fileName});

  @JsonKey()
  final String url;

  @JsonKey()
  final String? fileName;

  Map<String, dynamic> toJson() => _$InputUrlToJson(this);

  factory InputUrl.fromJson(Map<String, dynamic> json) =>
      _$InputUrlFromJson(json);
}

@JsonSerializable(fieldRename: FieldRename.snake, anyMap: true)
class OverridenModelsItem {
  @JsonKey()
  final String fileName;
  @JsonKey()
  final List<String> overridenModels;
  @JsonKey()
  final String importUrl;

  OverridenModelsItem({
    required this.fileName,
    required this.overridenModels,
    required this.importUrl,
  });

  Map<String, dynamic> toJson() => _$OverridenModelsItemToJson(this);

  factory OverridenModelsItem.fromJson(Map<String, dynamic> json) =>
      _$OverridenModelsItemFromJson(json);
}

@JsonSerializable(fieldRename: FieldRename.snake, anyMap: true)
class CustomScalar {
  @JsonKey()
  final String type;
  @JsonKey()
  final String deserialize;
  @JsonKey(defaultValue: '')
  final String serialize;

  factory CustomScalar.fromJson(Map<String, dynamic> json) =>
      _$CustomScalarFromJson(json);

  CustomScalar({
    required this.type,
    required this.deserialize,
    this.serialize = '',
  });

  Map<String, dynamic> toJson() => _$CustomScalarToJson(this);
}

/// Configuration for collapsing monomorphized generic wrapper schemas (e.g. `ResponseOf<T>`).
class GenericWrapperConfig {
  const GenericWrapperConfig({
    required this.name,
    required this.pattern,
    this.genericField = 'data',
    this.isList = false,
    this.nullable = true,
  });

  factory GenericWrapperConfig.fromJson(Map<dynamic, dynamic> json) {
    return GenericWrapperConfig(
      name: (json['name'] ?? '').toString(),
      pattern: (json['pattern'] ?? '').toString(),
      genericField: (json['generic_field'] ?? json['genericField'] ?? 'data')
          .toString(),
      isList: (json['is_list'] ?? json['isList'] ?? false) == true,
      nullable: (json['nullable'] ?? true) == true,
    );
  }

  final String name;
  final String pattern;
  final String genericField;
  final bool isList;
  final bool nullable;

  Map<String, dynamic> toJson() => {
    'name': name,
    'pattern': pattern,
    'generic_field': genericField,
    'is_list': isList,
    'nullable': nullable,
  };
}

/// Configuration for splitting a gateway spec into a dedicated Chopper service.
class ServiceGroupConfig {
  const ServiceGroupConfig({
    this.includePaths = const [],
    this.excludePaths = const [],
  });

  factory ServiceGroupConfig.fromJson(Map<dynamic, dynamic> json) {
    final rawInclude = json['include_paths'] ?? json['includePaths'];
    final rawExclude = json['exclude_paths'] ?? json['excludePaths'];
    return ServiceGroupConfig(
      includePaths: rawInclude is List
          ? rawInclude.map((e) => e.toString()).toList()
          : const [],
      excludePaths: rawExclude is List
          ? rawExclude.map((e) => e.toString()).toList()
          : const [],
    );
  }

  final List<String> includePaths;
  final List<String> excludePaths;

  Map<String, dynamic> toJson() => {
    'include_paths': includePaths,
    'exclude_paths': excludePaths,
  };
}

List<GenericWrapperConfig> _genericWrappersFromJson(Object? value) {
  if (value is List) {
    return value
        .whereType<Map<dynamic, dynamic>>()
        .map(GenericWrapperConfig.fromJson)
        .where((w) => w.name.isNotEmpty && w.pattern.isNotEmpty)
        .toList();
  }
  return const [];
}

List<Map<String, dynamic>> _genericWrappersToJson(
  List<GenericWrapperConfig> wrappers,
) => wrappers.map((w) => w.toJson()).toList();

Map<String, ServiceGroupConfig> _servicesFromJson(Object? value) {
  if (value is Map<dynamic, dynamic>) {
    final result = <String, ServiceGroupConfig>{};
    value.forEach((key, val) {
      if (val is Map<dynamic, dynamic>) {
        result[key.toString()] = ServiceGroupConfig.fromJson(val);
      }
    });
    return result;
  }
  return const {};
}

Map<String, dynamic> _servicesToJson(
  Map<String, ServiceGroupConfig> services,
) => services.map((key, val) => MapEntry(key, val.toJson()));

List<String> _cutFromModelNamesFromJson(Object? value) {
  if (value is List) {
    return value.map((e) => e.toString()).toList();
  }
  if (value is String && value.isNotEmpty) {
    return [value];
  }
  return const [];
}

Object? _readClassesWithNullableLists(Map<dynamic, dynamic> json, String key) {
  return json['classes_with_nullabe_lists'] ??
      json['classes_with_nullable_lists'];
}

Object? _readOverridenModels(Map<dynamic, dynamic> json, String key) {
  return json['overriden_models'] ?? json['overridden_models'];
}
