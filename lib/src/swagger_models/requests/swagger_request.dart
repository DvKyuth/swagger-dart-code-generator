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

  factory SwaggerRequest.fromJson(Map<String, dynamic> json) =>
      _$SwaggerRequestFromJson(json);
}

@JsonSerializable()
class RequestBody {
  @JsonKey(name: 'content', fromJson: _contentFromJson)
  RequestContent? content;

  @JsonKey(name: '\$ref')
  String ref;

  @JsonKey(name: 'required')
  bool? isRequired;

  bool get hasRef => ref.isNotEmpty;

  RequestBody({
    this.content,
    this.ref = '',
    this.isRequired,
    this.additionalContents = const [],
  });

  @JsonKey(includeFromJson: false, includeToJson: false)
  List<RequestContent> additionalContents;

  Map<String, dynamic> toJson() => _$RequestBodyToJson(this);

  factory RequestBody.fromJson(Map<String, dynamic> json) {
    final body = _$RequestBodyFromJson(json);
    final rawContent = json['content'];
    if (rawContent is Map<String, dynamic>) {
      body.additionalContents = _additionalContentsFromJson(
        rawContent,
        body.content,
      );
    }
    return body;
  }
}

class RequestEncoding {
  const RequestEncoding({this.contentType = ''});

  final String contentType;

  String get normalizedContentType =>
      contentType.split(';').first.trim().toLowerCase();

  bool get isBinaryContentType {
    final normalized = normalizedContentType;
    return normalized.isNotEmpty && _isBinaryMediaType(normalized);
  }

  bool get isJsonContentType {
    final normalized = normalizedContentType;
    return normalized == 'application/json' || normalized.endsWith('+json');
  }
}

bool _isBinaryMediaType(String mediaType) {
  final normalized = mediaType.split(';').first.trim().toLowerCase();
  if (normalized == 'application/octet-stream' ||
      normalized == 'application/pdf' ||
      normalized == 'application/zip' ||
      normalized == '*/*') {
    return true;
  }
  return normalized.startsWith('image/') ||
      normalized.startsWith('video/') ||
      normalized.startsWith('audio/');
}

bool _isSchemaDirectlyBinary(SwaggerSchema? schema) {
  if (schema == null) {
    return false;
  }
  if (schema.format == 'byte' ||
      schema.contentEncoding == 'base64' ||
      schema.contentEncoding == 'base64url') {
    return false;
  }
  if (schema.format == 'binary' ||
      schema.type == 'file' ||
      schema.contentEncoding == 'binary') {
    return true;
  }
  if (schema.contentMediaType.isNotEmpty &&
      _isBinaryMediaType(schema.contentMediaType)) {
    return true;
  }
  return false;
}

Map<String, RequestEncoding> _encodingFromMediaType(Object? entry) {
  if (entry is! Map<String, dynamic>) {
    return const {};
  }
  final rawEncoding = entry['encoding'];
  if (rawEncoding is! Map<String, dynamic>) {
    return const {};
  }
  final result = <String, RequestEncoding>{};
  rawEncoding.forEach((key, value) {
    if (value is Map<String, dynamic>) {
      final contentType = value['contentType']?.toString() ?? '';
      if (contentType.isNotEmpty) {
        result[key] = RequestEncoding(contentType: contentType);
      }
    }
  });
  return result;
}

RequestContent? _parseRequestContent(String mediaType, Object? value) {
  final baseType = mediaType.split(';').first.trim().toLowerCase();
  final schema = _schemaFromMediaType(value);
  final encoding = _encodingFromMediaType(value);

  if (baseType.startsWith('multipart/')) {
    return RequestContent(
      isMultipart: true,
      mediaType: baseType,
      schema: schema,
      encoding: encoding,
    );
  }

  if (baseType == 'application/x-www-form-urlencoded') {
    return RequestContent(
      isUrlencoded: true,
      mediaType: baseType,
      schema: schema,
      encoding: encoding,
    );
  }

  if (baseType != 'application/json' &&
      !baseType.endsWith('+json') &&
      (_isBinaryMediaType(baseType) || _isSchemaDirectlyBinary(schema))) {
    return RequestContent(
      isBinary: true,
      mediaType: baseType,
      schema: schema,
      encoding: encoding,
    );
  }

  if (value is Map<String, dynamic>) {
    final parsed = RequestContent.fromJson(value);
    return RequestContent(
      isMultipart: parsed.isMultipart,
      isUrlencoded: parsed.isUrlencoded,
      isBinary: parsed.isBinary,
      mediaType: baseType,
      schema: parsed.schema ?? schema,
      encoding: encoding,
    );
  }

  if (schema != null) {
    return RequestContent(
      mediaType: baseType,
      schema: schema,
      encoding: encoding,
    );
  }

  return null;
}

List<RequestContent> _additionalContentsFromJson(
  Map<String, dynamic>? map,
  RequestContent? primary,
) {
  if (map == null || map.length <= 1) {
    return const [];
  }

  final extras = <RequestContent>[];
  var hasMultipart = primary?.isMultipart == true;
  var hasBinary = primary?.isBinary == true;
  var hasUrlencoded = primary?.isUrlencoded == true;

  for (final entry in map.entries) {
    final baseType = entry.key.split(';').first.trim().toLowerCase();
    if (baseType == primary?.mediaType) {
      continue;
    }
    final parsed = _parseRequestContent(entry.key, entry.value);
    if (parsed == null) {
      continue;
    }

    if (parsed.isMultipart == true && !hasMultipart) {
      hasMultipart = true;
      extras.add(parsed);
    } else if (parsed.isBinary == true && !hasBinary) {
      hasBinary = true;
      extras.add(parsed);
    } else if (parsed.isUrlencoded == true && !hasUrlencoded) {
      hasUrlencoded = true;
      extras.add(parsed);
    }
  }

  return extras;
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
    return _parseRequestContent(jsonEntry.key, jsonEntry.value);
  }

  for (final entry in map.entries) {
    final baseType = entry.key.split(';').first.trim().toLowerCase();
    if (baseType.endsWith('+json')) {
      return _parseRequestContent(entry.key, entry.value);
    }
  }

  final multipartFormEntry = findByMediaType('multipart/form-data');
  if (multipartFormEntry != null) {
    return _parseRequestContent(
      multipartFormEntry.key,
      multipartFormEntry.value,
    );
  }

  for (final entry in map.entries) {
    final baseType = entry.key.split(';').first.trim().toLowerCase();
    if (baseType.startsWith('multipart/')) {
      return _parseRequestContent(entry.key, entry.value);
    }
  }

  final urlencodedEntry = findByMediaType('application/x-www-form-urlencoded');
  if (urlencodedEntry != null) {
    return _parseRequestContent(urlencodedEntry.key, urlencodedEntry.value);
  }

  for (final entry in map.entries) {
    final parsed = _parseRequestContent(entry.key, entry.value);
    if (parsed != null && parsed.isBinary == true) {
      return parsed;
    }
  }

  final firstEntry = map.entries.first;
  return _parseRequestContent(firstEntry.key, firstEntry.value);
}

@JsonSerializable()
class RequestContent {
  RequestContent({
    this.isMultipart,
    this.isUrlencoded,
    this.isBinary,
    this.mediaType = '',
    this.schema,
    this.encoding = const {},
  });

  @JsonKey(name: 'schema')
  final SwaggerSchema? schema;

  final bool? isMultipart;
  final bool? isUrlencoded;
  final bool? isBinary;

  @JsonKey(includeFromJson: false, includeToJson: false)
  final String mediaType;

  @JsonKey(includeFromJson: false, includeToJson: false)
  final Map<String, RequestEncoding> encoding;

  Map<String, dynamic> toJson() => _$RequestContentToJson(this);

  factory RequestContent.fromJson(Map<String, dynamic> json) =>
      _$RequestContentFromJson(json);
}

List<String> _securityFromJson(List<dynamic>? map) {
  if (map == null) {
    return [];
  }

  final result = map
      .map((e) => (e as Map<String, dynamic>?)?.keys)
      .expand((ee) => ee?.toList() ?? <String>[])
      .toList();

  return result;
}
