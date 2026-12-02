import 'dart:convert';

import 'package:json_annotation/json_annotation.dart';
import 'package:swagger_dart_code_generator/src/code_generators/constants.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request_parameter.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_components.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_info.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_path.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_tag.dart';

part 'swagger_root.g.dart';

@JsonSerializable()
class SwaggerRoot {
  SwaggerRoot({
    required this.openapiVersion,
    required this.basePath,
    required this.components,
    required this.info,
    required this.host,
    required this.paths,
    required this.tags,
    required this.schemes,
    required this.parameters,
    required this.definitions,
    required this.securityDefinitions,
    this.servers = const [],
    this.consumes = const [],
  });

  @JsonKey(name: 'openapi')
  String? openapiVersion;

  @JsonKey(name: 'info')
  SwaggerInfo? info;

  @JsonKey(name: 'host', defaultValue: '')
  String host;

  @JsonKey(name: 'basePath', defaultValue: '')
  String basePath;

  @JsonKey(name: 'servers')
  List<SwaggerServer> servers;

  @JsonKey(name: 'tags', defaultValue: [])
  List<SwaggerTag> tags;

  @JsonKey(name: 'schemes', defaultValue: [])
  List<String> schemes;

  @JsonKey(name: 'consumes')
  List<String> consumes;

  @JsonKey(name: 'paths', fromJson: _mapPaths)
  Map<String, SwaggerPath> paths;

  @JsonKey(name: 'definitions', defaultValue: {})
  Map<String, SwaggerSchema> definitions;

  @JsonKey(name: 'parameters', fromJson: _mapParameters)
  Map<String, SwaggerRequestParameter> parameters;

  @JsonKey(name: 'components')
  SwaggerComponents? components;

  @JsonKey(name: 'securityDefinitions', fromJson: _mapSecurityDefinitions)
  Map<String, SwaggerRequestParameter> securityDefinitions;

  Map<String, dynamic> toJson() => _$SwaggerRootToJson(this);

  factory SwaggerRoot.parse(String encodedJson) =>
      SwaggerRoot.fromJson(jsonDecode(encodedJson) as Map<String, dynamic>);

  factory SwaggerRoot.fromJson(Map<String, dynamic> json) =>
      _$SwaggerRootFromJson(json);

  static final SwaggerRoot empty = SwaggerRoot.fromJson({});
}

@JsonSerializable()
class SwaggerServer {
  SwaggerServer({
    this.url = '',
    this.description = '',
    this.variables = const {},
  });

  @JsonKey(name: 'url', defaultValue: '')
  String url;

  @JsonKey(name: 'description', defaultValue: '')
  String description;

  @JsonKey(name: 'variables')
  Map<String, SwaggerServerVariable> variables;

  /// Resolves `{variable}` placeholders in [url] using each variable's default.
  String get resolvedUrl {
    if (url.isEmpty || variables.isEmpty) {
      return url;
    }
    var result = url;
    for (final entry in variables.entries) {
      if (entry.value.defaultValue.isNotEmpty) {
        result = result.replaceAll('{${entry.key}}', entry.value.defaultValue);
      }
    }
    return result;
  }

  Map<String, dynamic> toJson() => _$SwaggerServerToJson(this);

  factory SwaggerServer.fromJson(Map<String, dynamic> json) =>
      _$SwaggerServerFromJson(json);
}

@JsonSerializable()
class SwaggerServerVariable {
  SwaggerServerVariable({
    this.defaultValue = '',
    this.enumValues = const [],
    this.description = '',
  });

  @JsonKey(name: 'default', defaultValue: '')
  String defaultValue;

  @JsonKey(name: 'enum')
  List<String> enumValues;

  @JsonKey(name: 'description', defaultValue: '')
  String description;

  Map<String, dynamic> toJson() => _$SwaggerServerVariableToJson(this);

  factory SwaggerServerVariable.fromJson(Map<String, dynamic> json) =>
      _$SwaggerServerVariableFromJson(json);
}

Map<String, SwaggerRequestParameter> _mapParameters(
  Map<String, dynamic>? parameters,
) {
  if (parameters == null) {
    return {};
  }

  final result = <String, SwaggerRequestParameter>{};
  parameters.forEach((key, value) {
    if (value is Map<String, dynamic>) {
      final param = SwaggerRequestParameter.fromJson(value);
      if (param.key.isEmpty) {
        param.key = key;
      }
      result[key] = param;
    }
  });
  return result;
}

Map<String, SwaggerRequestParameter> _mapSecurityDefinitions(
  Map<String, dynamic>? definitions,
) {
  if (definitions == null) {
    return {};
  }

  final result = <String, SwaggerRequestParameter>{};
  definitions.forEach((key, value) {
    if (value is Map<String, dynamic>) {
      result[key] = SwaggerRequestParameter.fromJson(value);
    }
  });

  return result;
}

Map<String, SwaggerPath> _mapPaths(Map<String, dynamic>? paths) {
  if (paths == null) {
    return {};
  }

  final result = <String, SwaggerPath>{};
  paths.forEach((path, pathValue) {
    if (pathValue is! Map<String, dynamic>) {
      return;
    }

    final rawParameters = pathValue['parameters'] as List<dynamic>?;
    final requests = <String, SwaggerRequest>{};

    pathValue.forEach((key, request) {
      if (supportedRequestTypes.contains(key.toLowerCase()) &&
          request is Map<String, dynamic>) {
        requests[key] = SwaggerRequest.fromJson(request);
      }
    });

    result[path] = SwaggerPath(
      parameters:
          rawParameters
              ?.whereType<Map<String, dynamic>>()
              .map(SwaggerRequestParameter.fromJson)
              .toList() ??
          [],
      requests: requests,
    );
  });

  return result;
}
