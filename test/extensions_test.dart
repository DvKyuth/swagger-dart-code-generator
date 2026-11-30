import 'package:swagger_dart_code_generator/src/exception_words.dart';
import 'package:swagger_dart_code_generator/src/extensions/file_name_extensions.dart';
import 'package:swagger_dart_code_generator/src/extensions/string_extension.dart';
import 'package:swagger_dart_code_generator/src/extensions/yaml_extensions.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

void main() {
  group('StringExtension', () {
    test('capitalize and lower', () {
      expect('hello'.capitalize, 'Hello');
      expect(''.capitalize, '');
      expect('Hello'.lower, 'hello');
      expect(''.lower, '');
    });

    test('makeNullable and asList', () {
      expect('String'.makeNullable(), 'String?');
      expect('String?'.makeNullable(), 'String?');
      expect('dynamic'.makeNullable(), 'dynamic');
      expect('String'.asList(), 'List<String>');
    });

    test('removeListOrStream', () {
      expect('List<User>'.removeListOrStream(), 'User');
      expect('List<User>?'.removeListOrStream(), 'User?');
    });

    test('asParameterType converts hyphenated names to PascalCase', () {
      expect(''.asParameterType(), 'dynamic');
      expect('user-id'.asParameterType(), 'UserId');
      expect('content-type'.asParameterType(), 'ContentType');
    });
  });

  group('FileNameExtensions', () {
    test('getClassNameFromFileName formats snake and kebab names', () {
      expect(getClassNameFromFileName('pet_store-api.swagger'), 'PetStoreApi');
      expect(getClassNameFromFileName('users.yaml'), 'Users');
    });

    test('removeFileExtension and getFileNameBase', () {
      expect(removeFileExtension('api.swagger.json'), 'api');
      expect(
        getFileNameBase('assets/swagger/pet-store.yaml'),
        'pet_store.yaml',
      );
      expect(
        getFileNameBase(r'assets\swagger\pet-store.yaml'),
        'pet_store.yaml',
      );
    });
  });

  group('YamlMapConverter', () {
    test('converts nested YamlMap and YamlList to Dart Map and List', () {
      final yaml =
          loadYaml('''
openapi: 3.0.0
info:
  title: Test API
  version: "1.0"
tags:
  - name: pets
  - name: users
''')
              as YamlMap;

      final map = yaml.toMap();
      expect(map['openapi'], '3.0.0');
      expect(map['info'], {'title': 'Test API', 'version': '1.0'});
      expect(map['tags'], [
        {'name': 'pets'},
        {'name': 'users'},
      ]);
    });
  });

  group('exceptionWords', () {
    test('contains finally (without typo) and Dart 2/3 keywords', () {
      expect(exceptionWords, contains('finally'));
      expect(exceptionWords, isNot(contains('finnaly')));
      expect(
        exceptionWords,
        containsAll([
          'late',
          'required',
          'sealed',
          'base',
          'interface',
          'mixin',
          'runtimeType',
        ]),
      );
    });
  });
}
