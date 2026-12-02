// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'swagger_request_items.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SwaggerRequestItems _$SwaggerRequestItemsFromJson(Map<String, dynamic> json) =>
    SwaggerRequestItems(
      type: json['type'] as String? ?? '',
      enumValues: _enumValuesFromJson(json['enum'] as List?),
      ref: json[r'$ref'] as String? ?? '',
    );

Map<String, dynamic> _$SwaggerRequestItemsToJson(
  SwaggerRequestItems instance,
) => <String, dynamic>{
  'type': instance.type,
  'enum': instance.enumValues,
  r'$ref': instance.ref,
};
