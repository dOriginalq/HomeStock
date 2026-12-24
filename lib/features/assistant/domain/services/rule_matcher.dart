import '../entities/assistant_call.dart';
import 'assistant_text.dart';

/// Turns common phrasings into actions instantly, with no model.
///
/// Every pattern is anchored to the whole message. A message that only partly
/// matches returns null, so half of a request is never run by accident.
abstract final class RuleMatcher {
  static const String _number =
      r'\d{1,4}|an?|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|fifteen|twenty';
  static const String _unitType =
      r'shelf|shelves|cupboards?|drawers?|cabinets?|wardrobes?|racks?|toolbox(?:es)?|box(?:es)?|storage units?';

  static RegExp _re(String pattern) => RegExp(pattern, caseSensitive: false);

  static final RegExp _politeStart = _re(
    r'^(?:(?:hey|hi|ok|okay|please|kindly)[,\s]+|(?:can|could|would|will) you\s+(?:please\s+)?|i (?:want|need) (?:you )?to\s+)+',
  );
  static final RegExp _politeEnd = _re(r'[\s,]+(?:please|thanks|thank you)$');

  /// A second command inside a captured name means the message is compound.
  static final RegExp _secondCommand = _re(
    r'(?:\b(?:and|then)|[,;.])\s+(?:then\s+|also\s+)?(?:create|add|make|put|move|transfer|print|export|find|show|list|delete|remove|rename|store|place)\b',
  );

  static final RegExp _labelSuffix = _re(
    r'^(.+?)(?:\s*,)?\s+(?:and then|and|then)\s+(?:also\s+)?(?:print|export|make|create|generate|get)\s+(?:me\s+)?(?:(?:their|its|the|all|qr)\s+)*(?:labels?|qr\s?codes?|qrs?|stickers?)(?:\s+for\s+(?:them|it|each|all)(?:\s+of\s+them)?)?$',
  );

  static final RegExp _createUnits = _re(
    '^(?:create|add|make|set up|register)\\s+(?:($_number)\\s+)?(?:(?:new|more)\\s+)?'
    '($_unitType)(?:\\s+(?:called|named)\\s+(.+?))?'
    r'(?:\s+(?:in|to|for|inside)\s+(.+?))?(?:\s+(?:called|named)\s+(.+))?$',
  );

  /// A preposition inside a room name means the pattern read too much.
  static final RegExp _preposition = _re(r'\b(?:in|to|into|on|for|with|of)\b');
  static final RegExp _createNamedRooms = _re(
    r'^(?:create|add|make)\s+(?:(?:a|an|the|some)\s+)?(?:new\s+)?rooms?(?:\s+(?:called|named)\s+|\s*:\s*|\s+(?!to\b|in\b|for\b|with\b|on\b))(.+)$',
  );
  static final RegExp _createKnownRoom = _re(
    r'^(?:create|add|make)\s+(?:(?:a|an|the)\s+)?(?:new\s+)?((?:[a-z0-9]+\s+){0,2}(?:[a-z]*room|kitchen|garage|study|office|pantry|attic|basement|hallway|balcony|laundry))$',
  );
  static final RegExp _moveAll = _re(
    r'^(?:move|transfer|shift)\s+(?:everything|all(?:\s+(?:the|of the))?(?:\s+(?:items|things|stuff))?)\s+(?:from|in|inside|on)\s+(.+?)\s+(?:to|into|onto)\s+(.+)$',
  );
  static final RegExp _move = _re(
    r'^(?:move|transfer|shift)\s+(.+?)(?:\s+from\s+(.+?))?\s+(?:to|into|onto)\s+(.+)$',
  );
  static final RegExp _addStrong = _re(
    r'^(?:add|put|store|place|keep)\s+(.+?)\s+(?:to|into|onto)\s+(.+)$',
  );
  static final RegExp _addWeak = _re(
    r'^(?:add|put|store|place|keep)\s+(.+?)\s+(?:inside|in|on)\s+(.+)$',
  );
  static final RegExp _contents = _re(
    r"^(?:what(?:'s|’s| is| are)|show(?:\s+me)?\s+(?:what(?:'s|’s| is)|everything)|list\s+(?:the\s+)?(?:items|things))\s+(?:stored\s+)?(?:in|inside|on)\s+(.+)$",
  );
  static final RegExp _find = _re(
    r"^(?:where(?:'s|’s| is| are| did i (?:put|leave|keep|store))|find|search(?:\s+for)?|locate|look for)\s+(.+?)(?:\s+(?:in|inside)\s+(.+))?$",
  );
  static final RegExp _listUnits = _re(
    r'^(?:list|show(?:\s+me)?|what)\s+(?:all\s+)?(?:(?:my|the|of my)\s+)?(?:rooms|storage units|storage|units|shelves)(?:\s+do i have)?(?:\s+(?:are\s+)?in\s+(.+))?$',
  );
  static final RegExp _labels = _re(
    r'^(?:print|export|create|make|generate|get|save)\s+(?:me\s+)?(?:(?:all|the|a|my|qr|pdf)\s+)*(?:labels?|qr\s?codes?|qrs?|stickers?)(?:\s+pdf)?(?:\s+(?:for|of|in)\s+(.+))?$',
  );
  static final RegExp _allUnits = _re(
    r'^(?:all|every|everything)(?:\s+(?:of\s+)?(?:my|the))?(?:\s+(?:storage units?|storage|units?|shelves|shelf|drawers?|boxes))?(?:\s+(?:in|of)\s+(.+))?$',
  );

  /// Returns the actions for [message], or null when no rule covers it.
  static List<AssistantCall>? match(String message) {
    var text = message.replaceAll(RegExp(r'\s+'), ' ').trim();
    text = text.replaceFirst(RegExp(r'[.!?\s]+$'), '');
    text = text.replaceFirst(_politeStart, '').replaceFirst(_politeEnd, '');
    if (text.isEmpty) return null;

    final withLabels = _labelSuffix.firstMatch(text);
    if (withLabels != null) {
      final head = _matchSingle(withLabels[1]!);
      if (head == null || head.name != AssistantActions.createStorageUnits) {
        return null;
      }
      return [
        head,
        const AssistantCall(AssistantActions.exportLabels, {'only_new': true}),
      ];
    }

    final single = _matchSingle(text);
    return single == null ? null : [single];
  }

  static AssistantCall? _matchSingle(String text) {
    if (_secondCommand.hasMatch(text)) return null;

    var m = _createUnits.firstMatch(text);
    if (m != null) {
      final room = m[4];
      final name = m[3] ?? m[5];
      if (room != null && _preposition.hasMatch(room)) return null;
      return AssistantCall(AssistantActions.createStorageUnits, {
        'type': m[2],
        'count': m[1] == null ? 1 : AssistantText.number(m[1]!),
        if (name != null) 'name': name,
        if (room != null) 'room': room,
      });
    }

    m = _createNamedRooms.firstMatch(text) ?? _createKnownRoom.firstMatch(text);
    if (m != null && !_preposition.hasMatch(m[1]!)) {
      return AssistantCall(AssistantActions.createRooms, {
        'names': AssistantText.splitList(m[1]!),
      });
    }

    m = _labels.firstMatch(text);
    if (m != null) return _labelCall(m[1]);

    m = _moveAll.firstMatch(text);
    if (m != null) {
      return AssistantCall(AssistantActions.moveItems, {
        'items': const ['all'],
        'from_unit': m[1],
        'to_unit': m[2],
      });
    }

    m = _move.firstMatch(text);
    if (m != null) {
      return AssistantCall(AssistantActions.moveItems, {
        'items': AssistantText.splitList(m[1]!),
        if (m[2] != null) 'from_unit': m[2],
        'to_unit': m[3],
      });
    }

    m = _addStrong.firstMatch(text) ?? _addWeak.firstMatch(text);
    if (m != null) {
      return AssistantCall(AssistantActions.addItems, {
        'items': AssistantText.splitList(m[1]!),
        'unit': m[2],
      });
    }

    m = _contents.firstMatch(text);
    if (m != null) {
      return AssistantCall(AssistantActions.findItems, {'unit': m[1]});
    }

    m = _listUnits.firstMatch(text);
    if (m != null) {
      return AssistantCall(AssistantActions.listStorageUnits, {
        if (m[1] != null) 'room': m[1],
      });
    }

    m = _find.firstMatch(text);
    if (m != null) {
      return AssistantCall(AssistantActions.findItems, {
        'query': m[1],
        if (m[2] != null) 'unit': m[2],
      });
    }
    return null;
  }

  static AssistantCall _labelCall(String? target) {
    if (target == null) return const AssistantCall(AssistantActions.exportLabels);
    final all = _allUnits.firstMatch(target);
    if (all != null) {
      return AssistantCall(AssistantActions.exportLabels, {
        if (all[1] != null) 'room': all[1],
      });
    }
    return AssistantCall(AssistantActions.exportLabels, {
      'units': AssistantText.splitList(target),
    });
  }
}
