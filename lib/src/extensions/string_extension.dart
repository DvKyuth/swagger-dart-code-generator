import 'package:recase/recase.dart';
import 'package:swagger_dart_code_generator/src/code_generators/constants.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_models_generator.dart';

extension CapitalizeExtension on String {
  String get capitalize {
    return isEmpty ? this : (this[0].toUpperCase() + substring(1));
  }

  String get lower {
    return isEmpty ? this : (this[0].toLowerCase() + substring(1));
  }

  bool get isUpper {
    return this == toUpperCase() && this != toLowerCase();
  }
}

extension TypeExtension on String {
  String makeNullable() {
    if (this == kDynamic) {
      return this;
    }

    if (endsWith('?')) {
      return this;
    }

    return '$this?';
  }

  String getRef() => split('/').last.pascalCase;

  String getUnformattedRef() => split('/').last;

  String withPostfix(String postfix) => this + postfix;

  String asList() => 'List<$this>';

  String removeListOrStream() {
    var result = this;
    final hasNullableSuffix = result.endsWith('?');
    if (hasNullableSuffix) {
      result = result.substring(0, result.length - 1);
    }

    while (true) {
      if (result.startsWith('List<') && result.endsWith('>')) {
        result = result.substring(5, result.length - 1);
      } else if (result.startsWith('Stream<') && result.endsWith('>')) {
        result = result.substring(7, result.length - 1);
      } else {
        break;
      }
    }

    return hasNullableSuffix ? '$result?' : result;
  }

  String asEnum() => 'enums.$this';

  String asFutureResponse() => 'Future<chopper.Response<$this>>';

  String asParameterName() {
    final result = SwaggerModelsGenerator.getValidatedParameterName(this);

    if (result.isEmpty) {
      return '\$';
    }

    return result;
  }

  String asParameterType() {
    if (isEmpty) {
      return kDynamic;
    }

    final result = split(
      '-',
    ).map((String str) => str.capitalize).toList().join();

    return result;
  }
}
