import '../../../../core/constants/app_constants.dart';
import '../../../inventory/domain/entities/item.dart';
import '../entities/assistant_call.dart';
import '../entities/assistant_plan.dart';
import 'assistant_text.dart';
import 'home_snapshot.dart';

/// Checks proposed actions and resolves names against the user's home.
///
/// This is the only path from the model to the database: unknown actions, bad
/// arguments and names that do not exist stop here. If any action in a request
/// is invalid the whole request is rejected, so nothing runs partially.
final class AssistantPlanner {
  AssistantPlanner(this._home) {
    for (final room in _home.rooms) {
      _rooms.add(PlannedRoom.existing(room));
    }
    for (final unit in _home.units) {
      final room = _rooms.where((r) => r.existing!.id == unit.roomId);
      // A unit whose room is missing cannot be addressed safely.
      if (room.isEmpty) continue;
      _units.add(PlannedUnit.existing(unit, room.first));
    }
  }

  static const int maxUnitsPerAction = 20;
  static const int maxItemsPerAction = 50;
  static const int maxRoomsPerAction = 20;
  static const int maxSteps = 100;
  static const int maxNameLength = 60;
  static const int maxQuantity = 9999;

  final HomeSnapshot _home;
  final List<PlannedRoom> _rooms = [];
  final List<PlannedUnit> _units = [];

  final List<PlanStep> _steps = [];
  final List<String> _preview = [];
  final List<String> _notes = [];
  final List<String> _answers = [];

  late List<AssistantCall> _calls;
  int _index = 0;

  /// Plans [calls] in order. Use a new planner for every request.
  PlanOutcome plan(List<AssistantCall> calls) {
    _calls = calls;
    if (calls.isEmpty) {
      return const PlanRejected("I couldn't turn that into an action.");
    }
    try {
      for (_index = 0; _index < calls.length; _index++) {
        _planCall(calls[_index]);
        if (_steps.length > maxSteps) {
          throw const _Rejected(
            'That is too much for one request. Please split it up.',
          );
        }
      }
    } on _Rejected catch (e) {
      return PlanRejected(e.message);
    } on _Asked catch (e) {
      return e.question;
    }
    if (_steps.isEmpty && _answers.isEmpty) {
      return PlanRejected(
        _notes.isEmpty ? 'There is nothing to change.' : _notes.join('\n'),
      );
    }
    return PlanReady(
      homeId: _home.homeId,
      calls: calls,
      steps: List.unmodifiable(_steps),
      preview: List.unmodifiable([..._preview, ..._notes]),
      answers: List.unmodifiable(_answers),
    );
  }

  void _planCall(AssistantCall call) {
    final allowed = AssistantActions.arguments[call.name];
    if (allowed == null) {
      throw _Rejected("I can't do that yet (${_short(call.name)}).");
    }
    final unknown = call.arguments.keys.where((k) => !allowed.contains(k));
    if (unknown.isNotEmpty) {
      throw const _Rejected(
        "I didn't understand part of that. Please try rephrasing it.",
      );
    }
    switch (call.name) {
      case AssistantActions.findItems:
        _findItems(call);
      case AssistantActions.listStorageUnits:
        _listUnits(call);
      case AssistantActions.createRooms:
        _createRooms(call);
      case AssistantActions.createStorageUnits:
        _createUnits(call);
      case AssistantActions.addItems:
        _addItems(call);
      case AssistantActions.moveItems:
        _moveItems(call);
      case AssistantActions.moveStorageUnit:
        _moveUnit(
          _unit(_required(call, 'unit', 'Which storage unit?'), 'unit'),
          _room(_required(call, 'to_room', 'Which room?'), 'to_room'),
        );
      case AssistantActions.exportLabels:
        _exportLabels(call);
    }
  }

  // --- Writes ---------------------------------------------------------------

  void _createRooms(AssistantCall call) {
    final names = _list(call, 'names');
    if (names.isEmpty) throw const _Rejected('What should the room be called?');
    if (names.length > maxRoomsPerAction) {
      throw const _Rejected(
        'I can create at most $maxRoomsPerAction rooms at a time.',
      );
    }
    for (final raw in names) {
      final name = _newName(raw);
      if (_exactRooms(name).isNotEmpty) {
        _notes.add('$name already exists, so I left it alone.');
        continue;
      }
      _addRoom(name);
    }
  }

  PlannedRoom _addRoom(String name) {
    final room = PlannedRoom.toCreate(name);
    _rooms.add(room);
    _steps.add(CreateRoomStep(room));
    _preview.add('Create room $name');
    return room;
  }

  void _createUnits(AssistantCall call) {
    final count = _count(call);
    final rawType = _text(call, 'type') ?? 'Shelf';
    final type = _storageType(rawType);
    final givenName = _text(call, 'name');
    final room = _roomForNewUnits(call);

    final names = <String>[];
    if (givenName != null && count == 1) {
      final name = _newName(givenName);
      if (_unitsNamed(name, room).isNotEmpty) {
        throw _Rejected('${room.name} already has a unit called $name.');
      }
      names.add(name);
    } else {
      final base = _newName(
        (givenName ?? _baseName(rawType, type))
            .replaceAll(RegExp(r'\s*(?:\{n\}|#)\s*'), ''),
      );
      var next = _highestNumber(base, room) + 1;
      while (names.length < count) {
        names.add('$base ${next++}');
      }
    }

    for (final name in names) {
      final unit = PlannedUnit.toCreate(name: name, type: type, room: room);
      _units.add(unit);
      _steps.add(CreateUnitStep(unit));
    }
    _preview.add(
      names.length == 1
          ? 'Create ${names.single} in ${room.name}'
          : 'Create ${names.length} units in ${room.name}: ${names.join(', ')}',
    );
  }

  PlannedRoom _roomForNewUnits(AssistantCall call) {
    final raw = _text(call, 'room');
    if (raw == null) {
      if (_rooms.length == 1) return _rooms.single;
      if (_rooms.isEmpty) {
        throw const _Rejected(
          'You have no rooms yet. Try "create 4 shelves in Study" and I will '
          'add the room too.',
        );
      }
      throw _askRoom('Which room should they go in?', _rooms, 'room');
    }
    final found = _findRooms(raw);
    if (found.length == 1) return found.single;
    if (found.length > 1) {
      throw _askRoom('Which room do you mean?', found, 'room');
    }
    if (_findUnits(raw).isNotEmpty) {
      throw _Rejected('${_newName(raw)} is a storage unit, not a room.');
    }
    return _addRoom(_newName(raw));
  }

  void _addItems(AssistantCall call) {
    final items = _list(call, 'items');
    if (items.isEmpty) throw const _Rejected('What should I add?');
    if (items.length > maxItemsPerAction) {
      throw const _Rejected(
        'I can add at most $maxItemsPerAction items at a time.',
      );
    }
    final unit = _unit(
      _required(call, 'unit', 'Which storage unit should I put that in?'),
      'unit',
    );
    final lines = <String>[];
    for (final raw in items) {
      final parsed = AssistantText.quantity(raw);
      if (parsed.quantity < 1 || parsed.quantity > maxQuantity) {
        throw const _Rejected('Quantities must be from 1 to $maxQuantity.');
      }
      final name = _newName(parsed.name);
      _steps.add(
        AddItemStep(unit: unit, name: name, quantity: parsed.quantity),
      );
      lines.add(parsed.quantity == 1 ? name : '$name × ${parsed.quantity}');
    }
    _preview.add('Add to ${unit.label}: ${lines.join(', ')}');
  }

  void _moveItems(AssistantCall call) {
    final wanted = _list(call, 'items');
    if (wanted.isEmpty) throw const _Rejected('What should I move?');
    final toRaw = _required(call, 'to_unit', 'Where should I move it?');
    final fromRaw = _text(call, 'from_unit');

    // "Move Shelf 2 to the garage" reads like an item move, but names a unit
    // and a room.
    if (wanted.length == 1 &&
        fromRaw == null &&
        _findItemsNamed(wanted.single, null).isEmpty &&
        _findUnits(wanted.single).isNotEmpty &&
        _findUnits(toRaw).isEmpty &&
        _findRooms(toRaw).isNotEmpty) {
      _moveUnit(
        _unit(wanted.single, 'items', listIndex: 0),
        _room(toRaw, 'to_unit'),
      );
      return;
    }

    final to = _unit(toRaw, 'to_unit');
    final from = fromRaw == null ? null : _unit(fromRaw, 'from_unit');
    final moving = <Item>[];
    if (wanted.length == 1 && _isAll(wanted.single)) {
      if (from == null) {
        throw const _Rejected('Which storage unit should I empty?');
      }
      moving.addAll(
        _home.items.where((i) => i.currentStorageId == from.existing?.id),
      );
      if (moving.isEmpty) throw _Rejected('${from.label} is empty.');
    } else {
      for (var i = 0; i < wanted.length; i++) {
        moving.add(_item(wanted[i], from, i));
      }
    }

    final names = <String>[];
    for (final item in moving) {
      final alreadyPlanned = _steps
          .whereType<MoveItemStep>()
          .any((s) => s.item.id == item.id);
      if (alreadyPlanned) {
        throw _Rejected('You asked me to move ${item.name} twice.');
      }
      if (to.existing != null && item.currentStorageId == to.existing!.id) {
        _notes.add('${item.name} is already in ${to.label}.');
        continue;
      }
      _steps.add(MoveItemStep(item: item, to: to));
      names.add('${item.name} (from ${_unitLabel(item.currentStorageId)})');
    }
    if (names.isNotEmpty) {
      _preview.add('Move to ${to.label}: ${names.join(', ')}');
    }
  }

  void _moveUnit(PlannedUnit unit, PlannedRoom to) {
    final existing = unit.existing;
    if (existing == null) {
      throw _Rejected('${unit.name} does not exist yet, so I cannot move it.');
    }
    if (identical(unit.room, to)) {
      _notes.add('${unit.name} is already in ${to.name}.');
      return;
    }
    if (_unitsNamed(unit.name, to).isNotEmpty) {
      throw _Rejected('${to.name} already has a unit called ${unit.name}.');
    }
    _steps.add(MoveUnitStep(unit: existing, to: to));
    _preview.add(
      'Move ${unit.name} from ${unit.room.name} to ${to.name}, with its items',
    );
    if (existing.isPositionRegistered) {
      _notes.add(
        'Its saved position will be cleared. Scan its label in ${to.name} to '
        'set a new one.',
      );
    }
  }

  void _exportLabels(AssistantCall call) {
    final onlyNew = call.arguments['only_new'];
    final selected = <PlannedUnit>{};
    if (onlyNew == true || onlyNew == 'true') {
      selected.addAll(_steps.whereType<CreateUnitStep>().map((s) => s.unit));
    } else {
      final names = _list(call, 'units');
      final roomRaw = _text(call, 'room');
      for (var i = 0; i < names.length; i++) {
        if (_isAll(names[i])) {
          selected.addAll(_units);
          continue;
        }
        final rooms = _findRooms(names[i]);
        if (_findUnits(names[i]).isEmpty && rooms.length == 1) {
          selected.addAll(_unitsIn(rooms.single));
        } else {
          selected.add(_unit(names[i], 'units', listIndex: i));
        }
      }
      if (names.isEmpty) {
        selected.addAll(
          roomRaw == null ? _units : _unitsIn(_room(roomRaw, 'room')),
        );
      }
    }
    if (selected.isEmpty) {
      throw const _Rejected('There are no storage units to make labels for.');
    }
    final units = selected.toList();
    _steps.add(ExportLabelsStep(units));
    _preview.add(
      units.length == 1
          ? 'Make a PDF label for ${units.single.label}'
          : 'Make one PDF with ${units.length} labels: '
              '${_shorten(units.map((u) => u.name).toList())}',
    );
  }

  // --- Reads ----------------------------------------------------------------

  void _findItems(AssistantCall call) {
    var query = _text(call, 'query');
    final roomRaw = _text(call, 'room');
    final unitRaw = _text(call, 'unit');
    final category = _text(call, 'category');
    if (query != null) {
      query = query
          .replaceFirst(RegExp(r'^all\s+(?=.)', caseSensitive: false), '')
          .trim();
      if (_isAll(query)) query = null;
    }
    if (query == null &&
        roomRaw == null &&
        unitRaw == null &&
        category == null) {
      throw const _Rejected('What should I look for?');
    }

    PlannedUnit? unit;
    PlannedRoom? room = roomRaw == null ? null : _room(roomRaw, 'room');
    if (unitRaw != null) {
      final rooms = _findRooms(unitRaw);
      if (_findUnits(unitRaw).isEmpty && rooms.length == 1) {
        room = rooms.single;
      } else {
        unit = _unit(unitRaw, 'unit');
      }
    }

    final lines = <String>[];
    for (final item in _home.items) {
      final holder =
          _units.where((u) => u.existing?.id == item.currentStorageId);
      if (holder.isEmpty) continue;
      if (unit != null && !identical(holder.first, unit)) continue;
      if (room != null && !identical(holder.first.room, room)) continue;
      if (category != null &&
          !AssistantText.matches(category, item.category ?? '')) {
        continue;
      }
      if (query != null && !_itemMatches(item, query)) continue;
      final amount = item.quantity == 1 ? '' : ' × ${item.quantity}';
      lines.add(
        unit != null
            ? '• ${item.name}$amount'
            : '• ${item.name}$amount: ${holder.first.label}',
      );
    }

    final place = unit?.label ?? room?.name;
    final subject = query ?? category;
    if (lines.isEmpty) {
      _answers.add(
        subject == null
            ? '$place is empty.'
            : 'I found nothing matching "$subject"'
                '${place == null ? '' : ' in $place'}.',
      );
      return;
    }
    _answers.add(
      [if (subject == null) 'In $place:' else 'Found:', ..._cap(lines)]
          .join('\n'),
    );
  }

  void _listUnits(AssistantCall call) {
    final raw = _text(call, 'room');
    final rooms = raw == null ? _rooms : [_room(raw, 'room')];
    if (rooms.isEmpty) {
      _answers.add('You have no rooms yet.');
      return;
    }
    _answers.add(
      _cap([
        for (final room in rooms)
          _unitsIn(room).isEmpty
              ? '• ${room.name}: no storage units'
              : '• ${room.name}: '
                  '${_unitsIn(room).map((u) => u.name).join(', ')}',
      ]).join('\n'),
    );
  }

  // --- Name lookup ----------------------------------------------------------

  PlannedRoom _room(String raw, String argument) {
    final found = _findRooms(raw);
    if (found.length == 1) return found.single;
    if (found.isEmpty) {
      throw _Rejected("I can't find a room called ${_short(raw)}.");
    }
    throw _askRoom('Which room do you mean?', found, argument);
  }

  PlannedUnit _unit(String raw, String argument, {int? listIndex}) {
    final found = _findUnits(raw);
    if (found.length == 1) return found.single;
    if (found.isEmpty) {
      throw _Rejected("I can't find a storage unit called ${_short(raw)}.");
    }
    throw _ask(
      'Which one do you mean?',
      [
        for (final u in found)
          PlanOption(
            label: u.label,
            value: u.existing?.qrId ?? '${u.name} in ${u.room.name}',
          ),
      ],
      argument,
      listIndex: listIndex,
    );
  }

  Item _item(String raw, PlannedUnit? from, int listIndex) {
    var found = _findItemsNamed(raw, from);
    if (found.isEmpty) {
      final parsed = AssistantText.quantity(raw);
      found = _findItemsNamed(parsed.name, from);
      if (found.length == 1 &&
          parsed.name != raw.trim() &&
          !RegExp(r'^an?\s', caseSensitive: false).hasMatch(raw.trim()) &&
          parsed.quantity != found.single.quantity) {
        throw _Rejected(
          '${found.single.name} is stored as one entry of '
          '${found.single.quantity}. I can only move the whole entry.',
        );
      }
    }
    if (found.length == 1) return found.single;
    if (found.isEmpty) {
      throw _Rejected(
        "I can't find an item called ${_short(raw)}"
        '${from == null ? '' : ' in ${from.label}'}.',
      );
    }
    throw _ask(
      'Which item do you mean?',
      [
        for (final i in found)
          PlanOption(
            label: '${i.name}, in ${_unitLabel(i.currentStorageId)}',
            value: i.id,
          ),
      ],
      'items',
      listIndex: listIndex,
    );
  }

  List<PlannedRoom> _exactRooms(String raw) {
    final wanted = AssistantText.normalise(raw);
    return _rooms
        .where(
          (r) =>
              r.existing?.id == raw || AssistantText.normalise(r.name) == wanted,
        )
        .toList();
  }

  List<PlannedRoom> _findRooms(String raw) {
    final exact = _exactRooms(raw);
    if (exact.isNotEmpty) return exact;
    return _rooms.where((r) => AssistantText.matches(raw, r.name)).toList();
  }

  List<PlannedUnit> _findUnits(String raw) {
    final byId = _units.where(
      (u) =>
          u.existing != null &&
          (u.existing!.qrId.toLowerCase() == raw.trim().toLowerCase() ||
              u.existing!.id == raw),
    );
    if (byId.isNotEmpty) return byId.toList();

    final direct = _matchUnits(raw, _units);
    if (direct.isNotEmpty) return direct;

    // "Shelf 1 in the study" or "Shelf 1 (Study)".
    final split = RegExp(
      r'^(.+?)\s*(?:\s(?:in|inside|from|of)\s+(.+)|\((.+)\))$',
      caseSensitive: false,
    ).firstMatch(raw.trim());
    if (split == null) return const [];
    final rooms = _findRooms(split[2] ?? split[3]!);
    return _matchUnits(
      split[1]!,
      _units.where((u) => rooms.any((r) => identical(r, u.room))).toList(),
    );
  }

  static List<PlannedUnit> _matchUnits(String raw, List<PlannedUnit> from) {
    final wanted = AssistantText.normalise(raw);
    final exact =
        from.where((u) => AssistantText.normalise(u.name) == wanted).toList();
    if (exact.isNotEmpty) return exact;
    return from.where((u) => AssistantText.matches(raw, u.name)).toList();
  }

  List<Item> _findItemsNamed(String raw, PlannedUnit? from) {
    final pool = from == null
        ? _home.items
        : _home.items
            .where((i) => i.currentStorageId == from.existing?.id)
            .toList();
    final byId = pool.where((i) => i.id == raw);
    if (byId.isNotEmpty) return byId.toList();
    final wanted = AssistantText.normalise(raw);
    final exact =
        pool.where((i) => AssistantText.normalise(i.name) == wanted).toList();
    if (exact.isNotEmpty) return exact;
    return pool.where((i) => AssistantText.matches(raw, i.name)).toList();
  }

  static bool _itemMatches(Item item, String query) => AssistantText.matches(
        query,
        [
          item.name,
          item.category ?? '',
          item.description ?? '',
          ...item.tags,
        ].join(' '),
      );

  Iterable<PlannedUnit> _unitsIn(PlannedRoom room) =>
      _units.where((u) => identical(u.room, room));

  List<PlannedUnit> _unitsNamed(String name, PlannedRoom room) {
    final wanted = AssistantText.normalise(name);
    return _unitsIn(room)
        .where((u) => AssistantText.normalise(u.name) == wanted)
        .toList();
  }

  String _unitLabel(String storageId) {
    final found = _units.where((u) => u.existing?.id == storageId);
    return found.isEmpty ? 'an unknown unit' : found.first.label;
  }

  int _highestNumber(String base, PlannedRoom room) {
    final prefix = AssistantText.normalise(base);
    var highest = 0;
    for (final unit in _unitsIn(room)) {
      final name = AssistantText.normalise(unit.name);
      if (!name.startsWith('$prefix ')) continue;
      final number = int.tryParse(name.substring(prefix.length + 1));
      if (number != null && number > highest) highest = number;
    }
    return highest;
  }

  // --- Arguments ------------------------------------------------------------

  static String? _text(AssistantCall call, String key) {
    final value = call.arguments[key];
    if (value == null) return null;
    if (value is! String && value is! num) {
      throw const _Rejected(
        "I didn't understand part of that. Please try rephrasing it.",
      );
    }
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  static String _required(AssistantCall call, String key, String question) {
    final value = _text(call, key);
    if (value == null) throw _Rejected(question);
    return value;
  }

  static List<String> _list(AssistantCall call, String key) {
    final value = call.arguments[key];
    if (value == null) return const [];
    if (value is List) {
      return value
          .map((v) => v == null ? '' : v.toString().trim())
          .where((v) => v.isNotEmpty)
          .toList();
    }
    return AssistantText.splitList(value.toString());
  }

  static int _count(AssistantCall call) {
    final value = call.arguments['count'];
    final count = switch (value) {
      null => 1,
      final int v => v,
      final double v when v == v.roundToDouble() => v.toInt(),
      final String v => AssistantText.number(v.trim()),
      _ => null,
    };
    if (count == null || count < 1 || count > maxUnitsPerAction) {
      throw const _Rejected(
        'I can create from 1 to $maxUnitsPerAction units at a time.',
      );
    }
    return count;
  }

  static String _newName(String raw) {
    final name = AssistantText.displayName(raw);
    if (name.isEmpty) throw const _Rejected('That name is empty.');
    if (name.length > maxNameLength) {
      throw const _Rejected(
        'Names can have at most $maxNameLength characters.',
      );
    }
    return name;
  }

  static String _singular(String type) {
    final t = AssistantText.normalise(type);
    if (t == 'shelves') return 'shelf';
    if (t.endsWith('boxes')) return t.substring(0, t.length - 2);
    if (t.endsWith('s') && !t.endsWith('ss')) {
      return t.substring(0, t.length - 1);
    }
    return t;
  }

  /// Maps free text to one of the app's storage types, or "Other".
  static String _storageType(String raw) {
    final wanted = _singular(raw);
    return AppConstants.storageTypes.firstWhere(
      (t) => t.toLowerCase() == wanted,
      orElse: () => 'Other',
    );
  }

  static String _baseName(String raw, String type) =>
      type == 'Other' ? AssistantText.displayName(_singular(raw)) : type;

  static bool _isAll(String text) => RegExp(
        r'^(?:all|everything|all (?:the )?(?:items|things|units|storage units))$',
        caseSensitive: false,
      ).hasMatch(text.trim());

  static String _short(String text) {
    final clean = text.trim();
    return clean.length <= 40 ? '"$clean"' : '"${clean.substring(0, 40)}…"';
  }

  static String _shorten(List<String> names) => names.length <= 8
      ? names.join(', ')
      : '${names.take(8).join(', ')} and ${names.length - 8} more';

  static List<String> _cap(List<String> lines) => lines.length <= 20
      ? lines
      : [...lines.take(20), '…and ${lines.length - 20} more'];

  // --- Questions ------------------------------------------------------------

  _Asked _askRoom(String question, List<PlannedRoom> rooms, String argument) {
    // Two rooms may share a name, so an existing room answers with its ID.
    return _ask(
      question,
      [
        for (final r in rooms)
          PlanOption(label: r.name, value: r.existing?.id ?? r.name),
      ],
      argument,
    );
  }

  _Asked _ask(
    String question,
    List<PlanOption> options,
    String argument, {
    int? listIndex,
  }) {
    final calls = [..._calls];
    if (listIndex != null) {
      // Store the cleaned list, so listIndex points at the right entry.
      final call = calls[_index];
      calls[_index] = call.withArgument(argument, _list(call, argument));
    }
    return _Asked(
      PlanQuestion(
        question: question,
        options: options,
        calls: calls,
        callIndex: _index,
        argument: argument,
        listIndex: listIndex,
      ),
    );
  }
}

final class _Rejected implements Exception {
  const _Rejected(this.message);
  final String message;
}

final class _Asked implements Exception {
  const _Asked(this.question);
  final PlanQuestion question;
}
