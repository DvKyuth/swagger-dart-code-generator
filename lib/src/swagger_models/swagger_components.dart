import 'package:json_annotation/json_annotation.dart';
import 'package:swagger_dart_code_generator/src/code_generators/constants.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/requests/swagger_request_parameter.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';

part 'swagger_components.g.dart';

@JsonSerializable()
class SwaggerComponents {
  SwaggerComponents({
    required this.parameters,
    required this.schemas,
    required this.responses,
    required this.requestBodies,
    this.requestBodyDefinitions = const {},
  });

  @JsonKey(name: 'parameters', fromJson: _mapParameters)
  Map<String, SwaggerRequestParameter> parameters;

  @JsonKey(name: 'schemas', defaultValue: {})
  Map<String, SwaggerSchema> schemas;

  @JsonKey(name: 'responses', fromJson: _mapResponses)
  Map<String, SwaggerSchema> responses;

  @JsonKey(name: 'requestBodies', fromJson: _mapResponses)
  Map<String, SwaggerSchema> requestBodies;

  @JsonKey(includeFromJson: false, includeToJson: false)
  Map<String, RequestBody> requestBodyDefinitions;

  Map<String, dynamic> toJson() => _$SwaggerComponentsToJson(this);

  factory SwaggerComponents.fromJson(Map<String, dynamic> json) {
    final components = _$SwaggerComponentsFromJson(json);
    components.requestBodyDefinitions = _mapRequestBodies(
      json['requestBodies'] as Map<String, dynamic>?,
    );
    return components;
  }
}

Map<String, RequestBody> _mapRequestBodies(Map<String, dynamic>? json) {
  final results = <String, RequestBody>{};
  if (json == null) {
    return results;
  }

  json.forEach((key, value) {
    if (value is Map<String, dynamic>) {
      results[key] = RequestBody.fromJson(value);
    }
  });

  return results;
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

Map<String, dynamic>? _selectJsonMediaEntry(Map<String, dynamic>? content) {
  if (content == null || content.isEmpty) {
    return null;
  }

  for (final entry in content.entries) {
    final baseType = entry.key.split(';').first.trim().toLowerCase();
    if (baseType == 'application/json' && entry.value is Map<String, dynamic>) {
      return entry.value as Map<String, dynamic>;
    }
  }

  for (final entry in content.entries) {
    final baseType = entry.key.split(';').first.trim().toLowerCase();
    if (baseType.endsWith('+json') && entry.value is Map<String, dynamic>) {
      return entry.value as Map<String, dynamic>;
    }
  }

  for (final value in content.values) {
    if (value is Map<String, dynamic>) {
      return value;
    }
  }

  return null;
}

Map<String, SwaggerSchema> _mapResponses(Map<String, dynamic>? json) {
  var results = <String, SwaggerSchema>{};

  if (json == null) {
    return results;
  }

  json.forEach((key, value) {
    final map = value as Map<String, dynamic>? ?? {};
    if (kBasicTypes.contains(map['type'])) {
      results[key] = SwaggerSchema(type: map['type'].toString());
    }

    final content = map['content'] as Map<String, dynamic>?;
    final appJson = _selectJsonMediaEntry(content);

    if (appJson != null && appJson['schema'] is Map<String, dynamic>) {
      results[key] = SwaggerSchema.fromJson(
        appJson['schema'] as Map<String, dynamic>,
      );
    }
  });

  return results;
}
