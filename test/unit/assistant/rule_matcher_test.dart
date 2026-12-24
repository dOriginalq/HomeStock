import 'package:flutter_test/flutter_test.dart';
import 'package:homestock/features/assistant/domain/services/assistant_text.dart';
import 'package:homestock/features/assistant/domain/services/rule_matcher.dart';

void main() {
  void expectCall(String message, String name, Map<String, Object?> arguments) {
    final calls = RuleMatcher.match(message);
    expect(calls, isNotNull, reason: message);
    expect(calls!.single.name, name, reason: message);
    expect(calls.single.arguments, arguments, reason: message);
  }

  test('creates storage units', () {
    expectCall('create 4 shelves in Study', 'create_storage_units', {
      'type': 'shelves',
      'count': 4,
      'room': 'Study',
    });
    expectCall('Please add a shelf.', 'create_storage_units', {
      'type': 'shelf',
      'count': 1,
    });
    expectCall('make a box in Study called Pantry Box', 'create_storage_units', {
      'type': 'box',
      'count': 1,
      'name': 'Pantry Box',
      'room': 'Study',
    });
    expectCall(
      'create a cabinet called Tools in the garage',
      'create_storage_units',
      {'type': 'cabinet', 'count': 1, 'name': 'Tools', 'room': 'the garage'},
    );
  });

  test('creates units and labels them in one request', () {
    for (final message in [
      'create four shelves in the study and print their labels',
      'Can you please add 4 shelves to the study, then make qr codes for them?',
    ]) {
      final calls = RuleMatcher.match(message)!;
      expect(calls.map((c) => c.name), ['create_storage_units', 'export_labels']);
      expect(calls.first.arguments['count'], 4);
      expect(calls.last.arguments, {'only_new': true});
    }
  });

  test('creates rooms', () {
    expectCall('create rooms Kitchen, Garage and Attic', 'create_rooms', {
      'names': ['Kitchen', 'Garage', 'Attic'],
    });
    expectCall('add a living room', 'create_rooms', {
      'names': ['living room'],
    });
  });

  test('adds items', () {
    expectCall('add books, a lamp and 3 pens to Shelf 1', 'add_items', {
      'items': ['books', 'a lamp', '3 pens'],
      'unit': 'Shelf 1',
    });
    expectCall('add 3 boxes of pasta to Shelf 1', 'add_items', {
      'items': ['3 boxes of pasta'],
      'unit': 'Shelf 1',
    });
    expectCall('put my passport in Drawer 1 in the study', 'add_items', {
      'items': ['my passport'],
      'unit': 'Drawer 1 in the study',
    });
  });

  test('moves items', () {
    expectCall('move camera from Shelf A to Drawer 1', 'move_items', {
      'items': ['camera'],
      'from_unit': 'Shelf A',
      'to_unit': 'Drawer 1',
    });
    expectCall('move everything from Shelf A to Drawer 1', 'move_items', {
      'items': ['all'],
      'from_unit': 'Shelf A',
      'to_unit': 'Drawer 1',
    });
  });

  test('prints labels', () {
    expectCall('print labels for all units', 'export_labels', {});
    expectCall('create qr codes for all shelves in study', 'export_labels', {
      'room': 'study',
    });
    expectCall('print a label for Shelf 1 and Shelf 2', 'export_labels', {
      'units': ['Shelf 1', 'Shelf 2'],
    });
  });

  test('answers questions', () {
    expectCall('where is my passport?', 'find_items', {'query': 'my passport'});
    expectCall('find electronics in the study', 'find_items', {
      'query': 'electronics',
      'unit': 'the study',
    });
    expectCall("what's in Shelf A", 'find_items', {'unit': 'Shelf A'});
    expectCall('list storage units in study', 'list_storage_units', {
      'room': 'study',
    });
  });

  test('never runs part of a message it does not fully understand', () {
    for (final message in [
      'hello',
      'delete Shelf 1',
      'create 4 shelves in study and delete Shelf 1',
      'create 2 shelves in study and move camera to Shelf 1',
      'put milk in Shelf 1 and add eggs to Shelf 2',
      'create 4 shelves for books in study',
      'I moved house and need twelve shelves sorted for the new study',
    ]) {
      expect(RuleMatcher.match(message), isNull, reason: message);
    }
  });

  test('name matching treats numbers exactly and words as prefixes', () {
    expect(AssistantText.matches('bed', 'Bedroom'), isTrue);
    expect(AssistantText.matches('cameras', 'Digital SLR Camera'), isTrue);
    expect(AssistantText.matches('shelf 1', 'Shelf 10'), isFalse);
    expect(AssistantText.matches('master bedroom', 'Bedroom'), isFalse);
  });

  test('reads quantities without breaking names that start with numbers', () {
    expect(AssistantText.quantity('3x pens'), (quantity: 3, name: 'pens'));
    expect(AssistantText.quantity('a lamp'), (quantity: 1, name: 'lamp'));
    expect(
      AssistantText.quantity('65W charger'),
      (quantity: 1, name: '65W charger'),
    );
    expect(AssistantText.quantity('answers'), (quantity: 1, name: 'answers'));
  });
}
