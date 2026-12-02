import 'package:json_annotation/json_annotation.dart';

part 'parameter_item.g.dart';

@JsonSerializable()
class ParameterItem {
  ParameterItem({
    this.type = '',
    this.enumValues = const [],
    this.defaultValue = '',
  });

  factory ParameterItem.fromJson(Map<String, dynamic> json) =>
      _$ParameterItemFromJson(json);

  @JsonKey(name: 'type')
  String type;

  @JsonKey(name: 'enum', fromJson: _enumValuesFromJson)
  List<String> enumValues;

  @JsonKey(name: 'default', fromJson: _defaultFromJson)
  String defaultValue;

  Map<String, dynamic> toJson() => _$ParameterItemToJson(this);
}

List<String> _enumValuesFromJson(List<dynamic>? values) {
  if (values == null) {
    return const [];
  }
  return values.where((e) => e != null).map((e) => e.toString()).toList();
}

String _defaultFromJson(Object? value) => value?.toString() ?? '';
