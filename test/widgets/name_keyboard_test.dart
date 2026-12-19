import 'package:flutter_photobooth/widgets/name_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';

String type(String keys, {String start = ''}) =>
    keys.split('').fold(start, typeNameKey);

void main() {
  test('title case per word, after spaces and hyphens', () {
    expect(type('MARY-JANE TAN'), 'Mary-Jane Tan');
    expect(type('mary jane'), 'Mary Jane');
  });

  test('no leading, double or mixed breaks', () {
    expect(type(' -  ANN'), 'Ann');
    expect(type('ANN  - BO'), 'Ann Bo');
  });

  test('backspace', () {
    expect(typeNameKey('Ann', '⌫'), 'An');
    expect(typeNameKey('', '⌫'), '');
  });

  test('at most maxNameLength characters', () {
    final long = type('A' * 30);
    expect(long.length, maxNameLength);
    expect(typeNameKey(long, '⌫').length, maxNameLength - 1);
  });
}
