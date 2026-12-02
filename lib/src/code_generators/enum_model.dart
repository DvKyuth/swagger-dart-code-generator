import 'package:recase/recase.dart';
import 'package:swagger_dart_code_generator/src/exception_words.dart';
import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';

class EnumModel {
  final String name;
  final List<String> values;
  final bool isInteger;
  final List<String> enumNames;

  static const String defaultEnumFieldName = 'value_';

  static final RegExp _invalidEnumCharRegex = RegExp(r'[^\w]');
  static final RegExp _startsWithDigitRegex = RegExp(r'^[0-9]+');
  static const Set<String> _enumReservedNames = {
    'values',
    'index',
    'name',
    'swaggerGeneratedUnknown',
  };

  const EnumModel({
    required this.name,
    required this.values,
    required this.isInteger,
    required this.enumNames,
  });

  @override
  String toString() => _getEnumContent();

  static String _normalizeJsonKeyString(String jsonKey) {
    return jsonKey
        .replaceAll('\\', '\\\\')
        .replaceAll('\$', '\\\$')
        .replaceAll('\'', '\\\'')
        .replaceAll('\n', '\\n')
        .replaceAll('\r', '\\r');
  }

  String _getEnumContent() {
    final resultStrings = <String>[];
    final allFieldNames = <String>{};

    for (var i = 0; i < values.length; i++) {
      final value = values[i];
      var validatedValue = i < enumNames.length ? enumNames[i] : value;

      validatedValue = getValidatedEnumFieldName(
        validatedValue,
        value,
        isInteger,
        allFieldNames,
      );

      allFieldNames.add(
        validatedValue.substring(0, validatedValue.indexOf('(')).lower,
      );

      if (isInteger) {
        resultStrings.add(
          '\t@JsonValue(${_normalizeJsonKeyString(value)})\n\t$validatedValue',
        );
      } else {
        resultStrings.add(
          "\t@JsonValue('${_normalizeJsonKeyString(value)}')\n\t$validatedValue",
        );
      }
    }

    return '''
enum $name {
@JsonValue(null)
swaggerGeneratedUnknown(null),

${resultStrings.join(',\n')};

final ${isInteger ? 'int' : 'String'}? value;

const $name(this.value);
}''';
  }

  static String getValidatedEnumFieldName(
    String fieldName,
    String fieldValue,
    bool isInteger,
    Iterable<String> allFieldNames,
  ) {
    if (fieldName.isEmpty) {
      fieldName = 'null';
    }

    var result = fieldName
        .replaceAll(_invalidEnumCharRegex, '_')
        .split('_')
        .where((element) => element.isNotEmpty)
        .map((String word) => word.toLowerCase().capitalize)
        .join();

    if (_startsWithDigitRegex.hasMatch(result)) {
      result = defaultEnumFieldName + result;
    }

    result = result.lower;

    if (exceptionWordsSet.contains(result) ||
        _enumReservedNames.contains(result)) {
      result = '\$$result';
    }

    if (result.isEmpty) {
      result = 'undefined';
    }

    final existingSet = allFieldNames is Set<String>
        ? allFieldNames
        : allFieldNames.map((e) => e.lower).toSet();

    while (existingSet.contains(result.lower)) {
      result = '\$$result';
    }

    return '$result(${isInteger ? fieldValue : '\'${_normalizeJsonKeyString(fieldValue)}\''})';
  }

  String generateFromJsonToJson([bool caseSensitive = true]) {
    final type = isInteger ? 'int' : 'String';
    final camelName = name.camelCase;
    final listItemArg = isInteger ? 'e' : 'e?.toString()';

    String enumParse(bool nullCheck) => caseSensitive
        ? 'return enums.$name.values.firstWhereOrNull((e) => e.value != null && e.value == $camelName) ?? defaultValue'
        : 'return enums.$name.values.firstWhereOrNull((e) => e.value != null && e.value.toString().toLowerCase() == $camelName${nullCheck ? '?' : ''}.toString().toLowerCase()) ?? defaultValue';

    return '''
$type? ${camelName}NullableToJson(enums.$name? $camelName) {
  return $camelName?.value;
}

$type? ${camelName}ToJson(enums.$name $camelName) {
  return $camelName.value;
}

enums.$name ${camelName}FromJson(
  Object? $camelName,
  [enums.$name? defaultValue,]
  ) {
  if ($camelName == null) {
    return defaultValue ?? enums.$name.swaggerGeneratedUnknown;
  }
${enumParse(true)} ?? enums.$name.swaggerGeneratedUnknown;
}

enums.$name? ${camelName}NullableFromJson(
  Object? $camelName,
  [enums.$name? defaultValue,]
  ) {
    if ($camelName == null) {
      return null;
    }
    ${enumParse(false)};
}

String ${camelName}ExplodedListToJson(
    List<enums.$name>? $camelName) {

    return $camelName?.map((e) => e.value).whereNotNull().join(',') ?? '';
}


List<$type> ${camelName}ListToJson(
    List<enums.$name>? $camelName) {

  if ($camelName == null) {
    return [];
  }

  return $camelName
      .map((e) => e.value)
      .whereNotNull()
      .toList();
}

List<enums.$name> ${camelName}ListFromJson(
    List? $camelName,
    [List<enums.$name>? defaultValue,]) {

  if ($camelName == null) {
    return defaultValue ?? [];
  }

  return $camelName
      .map((e) => ${camelName}FromJson($listItemArg))
      .toList();
}


List<enums.$name>? ${camelName}NullableListFromJson(
    List? $camelName,
    [List<enums.$name>? defaultValue,]) {

  if ($camelName == null) {
    return defaultValue;
  }

  return $camelName
      .map((e) => ${camelName}FromJson($listItemArg))
      .toList();
}
    ''';
  }
}
