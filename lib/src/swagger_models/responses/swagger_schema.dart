import 'package:json_annotation/json_annotation.dart';
import 'package:swagger_dart_code_generator/src/code_generators/constants.dart';

part 'swagger_schema.g.dart';

@JsonSerializable()
class SwaggerSchema {
  SwaggerSchema({
    dynamic type = '',
    this.originalRef = '',
    this.enumValuesObj = const [],
    this.properties = const {},
    this.items,
    this.ref = '',
    this.defaultValue,
    this.format = '',
    this.schema,
    this.oneOf = const [],
    this.anyOf = const [],
    this.allOf = const [],
    this.required = const [],
    this.description = '',
    this.enumNames,
    this.isNullable,
    this.hasAdditionalProperties = false,
    this.additionalPropertiesSchema,
    this.msEnum,
    this.title = '',
    this.readOnly = false,
    this.writeOnly = false,
    this.deprecated = false,
    this.contentMediaType = '',
    this.contentEncoding = '',
  }) : _type = type;

  @JsonKey(name: 'readOnly')
  bool readOnly;

  @JsonKey(name: 'writeOnly')
  bool writeOnly;

  @JsonKey(name: 'type')
  dynamic _type;
  String get type {
    if (_type is String?) return _type as String? ?? '';
    if (_type is List) {
      for (final types in _type as List) {
        if ((types as String?) != 'null') return types ?? '';
      }
    }
    return '';
  }

  set type(dynamic value) {
    _type = value;
  }

  @JsonKey(name: 'deprecated')
  bool deprecated;

  @JsonKey(name: 'title')
  String title;

  @JsonKey(name: 'format')
  String format;

  @JsonKey(name: 'contentMediaType')
  String contentMediaType;

  @JsonKey(name: 'contentEncoding')
  String contentEncoding;

  @JsonKey(name: 'default')
  Object? defaultValue;

  @JsonKey(name: 'originalRef')
  String originalRef;

  bool get hasOriginalRef => originalRef.isNotEmpty;

  @JsonKey(name: '\$ref')
  String ref;

  bool get hasRef => ref.isNotEmpty;

  @JsonKey(name: 'description')
  String description;

  @JsonKey(name: 'enum')
  List<Object?> enumValuesObj;

  @JsonKey(name: 'x-ms-enum')
  MsEnum? msEnum;

  List<String> get enumValues {
    final values =
        (msEnum?.values.isNotEmpty == true
            ? msEnum?.values.map((e) => e.value)
            : enumValuesObj) ??
        [];

    return values.where((e) => e != null).map((e) => e.toString()).toList();
  }

  bool get isEnum =>
      enumValuesObj.where((e) => e != null).isNotEmpty ||
      (msEnum?.values.isNotEmpty == true);

  bool get isListEnum => type == 'array' && items != null && items!.isEnum;

  @JsonKey(name: 'required', fromJson: _requiredFromJson)
  List<String> required;

  @JsonKey(name: 'items')
  SwaggerSchema? items;

  @JsonKey(name: 'properties')
  Map<String, SwaggerSchema> properties;

  @JsonKey(name: 'nullable')
  bool? isNullable;

  bool get isNullableUnion => unwrappedNullableUnion != null;

  /// If this schema is an OpenAPI 3.1 nullable union (`anyOf`/`oneOf` with
  /// a `'null'` branch and a single non-null branch), returns the non-null branch.
  SwaggerSchema? get unwrappedNullableUnion {
    if (type.isNotEmpty || hasRef || properties.isNotEmpty) {
      return null;
    }

    final branches = anyOf.isNotEmpty ? anyOf : oneOf;
    if (branches.length < 2) {
      return null;
    }

    final hasNullBranch = branches.any(
      (b) => b.type == 'null' && !b.hasRef && b.properties.isEmpty,
    );
    if (!hasNullBranch) {
      return null;
    }

    final nonNullBranches = branches
        .where((b) => !(b.type == 'null' && !b.hasRef && b.properties.isEmpty))
        .toList();
    if (nonNullBranches.length == 1) {
      return nonNullBranches.first;
    }
    return null;
  }

  bool get shouldBeNullable =>
      isNullable == true ||
      readOnly ||
      writeOnly ||
      enumValuesObj.contains(null) ||
      isNullableUnion ||
      (_type is List && (_type as List).contains('null'));

  @JsonKey(name: 'schema')
  SwaggerSchema? schema;

  @JsonKey(name: 'oneOf')
  List<SwaggerSchema> oneOf;

  @JsonKey(name: 'anyOf')
  List<SwaggerSchema> anyOf;

  @JsonKey(name: 'allOf')
  List<SwaggerSchema> allOf;

  @JsonKey(name: 'additionalProperties', fromJson: _additionalsFromJson)
  bool hasAdditionalProperties;

  @JsonKey(includeFromJson: false, includeToJson: false)
  SwaggerSchema? additionalPropertiesSchema;

  List<String>? enumNames;

  factory SwaggerSchema.fromJson(Map<String, dynamic> json) =>
      _$SwaggerSchemaFromJson(json)
        ..enumNames = ((json[kEnumNames] ?? json[kEnumVarnames]) as List?)
            ?.map((e) => e.toString())
            .toList()
        ..isNullable =
            (json[kIsNullable] as bool?) ?? (json[kNullable] as bool?) ?? false
        ..additionalPropertiesSchema = _additionalSchemaFromJson(
          json['additionalProperties'],
        );

  Map<String, dynamic> toJson() => {
    ..._$SwaggerSchemaToJson(this),
    if (enumNames != null) kEnumNames: enumNames,
  };
}

bool _additionalsFromJson(dynamic value) => value != false && value != null;

SwaggerSchema? _additionalSchemaFromJson(dynamic value) {
  if (value is Map<String, dynamic> && value.isNotEmpty) {
    return SwaggerSchema.fromJson(value);
  }
  return null;
}

List<String> _requiredFromJson(dynamic value) {
  if (value is List) {
    return value.map((e) => e as String).toList();
  }

  return [];
}

@JsonSerializable()
class MsEnum {
  @JsonKey(name: 'values')
  final List<MsEnumValue> values;

  const MsEnum({this.values = const []});

  Map<String, dynamic> toJson() => _$MsEnumToJson(this);

  factory MsEnum.fromJson(Map<String, dynamic> json) => _$MsEnumFromJson(json);
}

@JsonSerializable()
class MsEnumValue {
  @JsonKey(name: 'value')
  final Object? value;

  const MsEnumValue({this.value = const []});

  Map<String, dynamic> toJson() => _$MsEnumValueToJson(this);

  factory MsEnumValue.fromJson(Map<String, dynamic> json) =>
      _$MsEnumValueFromJson(json);
}
