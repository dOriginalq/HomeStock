/// Names of every action the assistant may propose.
///
/// The model server publishes the same list in `assistant_server/tools.json`;
/// a unit test keeps the two in step.
abstract final class AssistantActions {
  static const String findItems = 'find_items';
  static const String listStorageUnits = 'list_storage_units';
  static const String createRooms = 'create_rooms';
  static const String createStorageUnits = 'create_storage_units';
  static const String addItems = 'add_items';
  static const String moveItems = 'move_items';
  static const String moveStorageUnit = 'move_storage_unit';
  static const String exportLabels = 'export_labels';

  /// Allowed argument names for each action.
  static const Map<String, Set<String>> arguments = {
    findItems: {'query', 'room', 'unit', 'category'},
    listStorageUnits: {'room'},
    createRooms: {'names'},
    createStorageUnits: {'room', 'type', 'count', 'name'},
    addItems: {'unit', 'items'},
    moveItems: {'items', 'to_unit', 'from_unit'},
    moveStorageUnit: {'unit', 'to_room'},
    exportLabels: {'units', 'room', 'only_new'},
  };
}

/// One action proposed by the rule matcher or the model.
///
/// Arguments are untrusted text such as room and item names, never database
/// IDs. `AssistantPlanner` checks and resolves them before anything runs.
final class AssistantCall {
  const AssistantCall(this.name, [this.arguments = const {}]);

  /// Parses `{"name": "...", "arguments": {...}}`.
  ///
  /// Throws [FormatException] if the shape is wrong.
  factory AssistantCall.fromJson(Object? json) {
    if (json is! Map) {
      throw const FormatException('Action is not a JSON object.');
    }
    final name = json['name'];
    final arguments = json['arguments'];
    if (name is! String || (arguments != null && arguments is! Map)) {
      throw const FormatException('Action has no valid name or arguments.');
    }
    return AssistantCall(name, {
      if (arguments is Map)
        for (final entry in arguments.entries)
          entry.key.toString(): entry.value as Object?,
    });
  }

  final String name;
  final Map<String, Object?> arguments;

  AssistantCall withArgument(String key, Object? value) =>
      AssistantCall(name, {...arguments, key: value});

  @override
  String toString() => 'AssistantCall($name, $arguments)';
}
