// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'parameter_item.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ParameterItem _$ParameterItemFromJson(Map<String, dynamic> json) =>
    ParameterItem(
      type: json['type'] as String? ?? '',
      enumValues: json['enum'] == null
          ? const []
          : _enumValuesFromJson(json['enum'] as List?),
      defaultValue: json['default'] == null
          ? ''
          : _defaultFromJson(json['default']),
    );

Map<String, dynamic> _$ParameterItemToJson(ParameterItem instance) =>
    <String, dynamic>{
      'type': instance.type,
      'enum': instance.enumValues,
      'default': instance.defaultValue,
    };
