import 'package:json_annotation/json_annotation.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/responses/swagger_schema.dart';

import '../responses/swagger_response.dart';
import 'swagger_request_parameter.dart';

part 'swagger_request.g.dart';

@JsonSerializable()
class SwaggerRequest {
  SwaggerRequest({
    this.summary = '',
    this.description = '',
    this.operationId = '',
    this.consumes = const [],
    this.responses = const {},
    this.parameters = const [],
    this.produces = const [],
    this.security = const [],
    this.requestBody,
    this.deprecated = false,
  });

  @JsonKey(name: 'summary')
  String summary;

  @JsonKey(name: 'description')
  String description;

  @JsonKey(name: 'deprecated')
  bool deprecated;

  @JsonKey(name: 'operationId')
  String operationId;

  @JsonKey(name: 'consumes')
  List<String> consumes;

  @JsonKey(name: 'produces')
  List<String> produces;

  @JsonKey(name: 'responses')
  Map<String, SwaggerResponse> responses;

  @JsonKey(name: 'security', fromJson: _securityFromJson)
  List<String> security;

  @JsonKey(name: 'parameters')
  List<SwaggerRequestParameter> parameters;

  @JsonKey(name: 'requestBody')
  RequestBody? requestBody;

  Map<String, dynamic> toJson() => _$SwaggerRequestToJson(this);

  factory SwaggerRequest.fromJson(Map<String, dynamic> json) => _$SwaggerRequestFromJson(json);
}

@JsonSerializable()
class RequestBody {
  @JsonKey(name: 'content', fromJson: _contentFromJson)
  RequestContent? content;

  @JsonKey(name: '\$ref')
  String ref;

  bool get hasRef => ref.isNotEmpty;

  RequestBody({
    this.content,
    this.ref = '',
  });

  Map<String, dynamic> toJson() => _$RequestBodyToJson(this);

  factory RequestBody.fromJson(Map<String, dynamic> json) => _$RequestBodyFromJson(json);
}

SwaggerSchema? _schemaFromMediaType(Object? entry) {
  if (entry is Map<String, dynamic>) {
    final rawSchema = entry['schema'];
    if (rawSchema is Map<String, dynamic>) {
      return SwaggerSchema.fromJson(rawSchema);
    }
  }
  return null;
}

RequestContent? _contentFromJson(Map<String, dynamic>? map) {
  if (map == null || map.isEmpty) {
    return null;
  }

  MapEntry<String, dynamic>? findByMediaType(String mediaType) {
    for (final entry in map.entries) {
      final baseType = entry.key.split(';').first.trim().toLowerCase();
      if (baseType == mediaType) {
        return entry;
      }
    }
    return null;
  }

  final jsonEntry = findByMediaType('application/json');
  if (jsonEntry != null) {
    final value = jsonEntry.value;
    if (value is Map<String, dynamic>) {
      return RequestContent.fromJson(value);
    }
    return RequestContent(schema: _schemaFromMediaType(value));
  }

  final multipartEntry = findByMediaType('multipart/form-data');
  if (multipartEntry != null) {
    return RequestContent(
      isMultipart: true,
      schema: _schemaFromMediaType(multipartEntry.value),
    );
  }

  final urlencodedEntry = findByMediaType('application/x-www-form-urlencoded');
  if (urlencodedEntry != null) {
    return RequestContent(
      isUrlencoded: true,
      schema: _schemaFromMediaType(urlencodedEntry.value),
    );
  }

  final firstValue = map.values.first;
  if (firstValue is Map<String, dynamic>) {
    return RequestContent.fromJson(firstValue);
  }
  return null;
}

@JsonSerializable()
class RequestContent {
  RequestContent({
    this.isMultipart,
    this.isUrlencoded,
    this.schema,
  });

  @JsonKey(name: 'schema')
  final SwaggerSchema? schema;

  final bool? isMultipart;
  final bool? isUrlencoded;

  Map<String, dynamic> toJson() => _$RequestContentToJson(this);

  factory RequestContent.fromJson(Map<String, dynamic> json) => _$RequestContentFromJson(json);
}

List<String> _securityFromJson(List<dynamic>? map) {
  if (map == null) {
    return [];
  }

  final result = map.map((e) => (e as Map<String, dynamic>?)?.keys).expand((ee) => ee?.toList() ?? <String>[]).toList();

  return result;
}
