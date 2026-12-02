// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'swagger_root.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SwaggerRoot _$SwaggerRootFromJson(Map<String, dynamic> json) => SwaggerRoot(
  openapiVersion: json['openapi'] as String?,
  basePath: json['basePath'] as String? ?? '',
  components: json['components'] == null
      ? null
      : SwaggerComponents.fromJson(json['components'] as Map<String, dynamic>),
  info: json['info'] == null
      ? null
      : SwaggerInfo.fromJson(json['info'] as Map<String, dynamic>),
  host: json['host'] as String? ?? '',
  paths: _mapPaths(json['paths'] as Map<String, dynamic>?),
  tags:
      (json['tags'] as List<dynamic>?)
          ?.map((e) => SwaggerTag.fromJson(e as Map<String, dynamic>))
          .toList() ??
      [],
  schemes:
      (json['schemes'] as List<dynamic>?)?.map((e) => e as String).toList() ??
      [],
  parameters: _mapParameters(json['parameters'] as Map<String, dynamic>?),
  definitions:
      (json['definitions'] as Map<String, dynamic>?)?.map(
        (k, e) =>
            MapEntry(k, SwaggerSchema.fromJson(e as Map<String, dynamic>)),
      ) ??
      {},
  securityDefinitions: _mapSecurityDefinitions(
    json['securityDefinitions'] as Map<String, dynamic>?,
  ),
  servers:
      (json['servers'] as List<dynamic>?)
          ?.map((e) => SwaggerServer.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const [],
  consumes:
      (json['consumes'] as List<dynamic>?)?.map((e) => e as String).toList() ??
      const [],
);

Map<String, dynamic> _$SwaggerRootToJson(SwaggerRoot instance) =>
    <String, dynamic>{
      'openapi': instance.openapiVersion,
      'info': instance.info,
      'host': instance.host,
      'basePath': instance.basePath,
      'servers': instance.servers,
      'tags': instance.tags,
      'schemes': instance.schemes,
      'consumes': instance.consumes,
      'paths': instance.paths,
      'definitions': instance.definitions,
      'parameters': instance.parameters,
      'components': instance.components,
      'securityDefinitions': instance.securityDefinitions,
    };

SwaggerServer _$SwaggerServerFromJson(Map<String, dynamic> json) =>
    SwaggerServer(
      url: json['url'] as String? ?? '',
      description: json['description'] as String? ?? '',
      variables:
          (json['variables'] as Map<String, dynamic>?)?.map(
            (k, e) => MapEntry(
              k,
              SwaggerServerVariable.fromJson(e as Map<String, dynamic>),
            ),
          ) ??
          const {},
    );

Map<String, dynamic> _$SwaggerServerToJson(SwaggerServer instance) =>
    <String, dynamic>{
      'url': instance.url,
      'description': instance.description,
      'variables': instance.variables,
    };

SwaggerServerVariable _$SwaggerServerVariableFromJson(
  Map<String, dynamic> json,
) => SwaggerServerVariable(
  defaultValue: json['default'] as String? ?? '',
  enumValues:
      (json['enum'] as List<dynamic>?)?.map((e) => e as String).toList() ??
      const [],
  description: json['description'] as String? ?? '',
);

Map<String, dynamic> _$SwaggerServerVariableToJson(
  SwaggerServerVariable instance,
) => <String, dynamic>{
  'default': instance.defaultValue,
  'enum': instance.enumValues,
  'description': instance.description,
};
