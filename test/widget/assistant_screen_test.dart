import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homestock/app/config/repository_providers.dart';
import 'package:homestock/app/theme/app_theme.dart';
import 'package:homestock/features/assistant/data/assistant_endpoint.dart';
import 'package:homestock/features/assistant/data/assistant_model_client.dart';
import 'package:homestock/features/assistant/domain/entities/assistant_call.dart';
import 'package:homestock/features/assistant/presentation/controllers/assistant_providers.dart';
import 'package:homestock/features/assistant/presentation/screens/assistant_screen.dart';
import 'package:homestock/shared/data/mock_database.dart';

class _MemoryStore implements AssistantEndpointStore {
  AssistantEndpoint? saved;

  @override
  Future<AssistantEndpoint?> load() async => saved;

  @override
  Future<void> save(AssistantEndpoint endpoint) async => saved = endpoint;
}

class _FakeClient implements AssistantModelClient {
  final List<String> asked = [];

  @override
  Future<AssistantHealth> health() async =>
      const AssistantHealth(modelLoaded: false);

  @override
  Future<List<AssistantCall>> plan(String message) async {
    asked.add(message);
    return const [
      AssistantCall('create_rooms', {
        'names': ['Attic'],
      }),
    ];
  }
}

void main() {
  final db = MockDatabase.instance;
  late _MemoryStore store;
  late _FakeClient client;

  setUp(() {
    db.clearAllData();
    store = _MemoryStore();
    client = _FakeClient();
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          assistantEndpointStoreProvider.overrideWithValue(store),
          assistantClientFactoryProvider.overrideWithValue((_) => client),
          assistantLabelExporterProvider
              .overrideWithValue((_, __) async => '/tmp/labels.pdf'),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const AssistantScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> say(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
  }

  testWidgets('previews a request, runs it on Confirm and undoes it',
      (tester) async {
    await open(tester);
    await say(tester, 'create 4 shelves in Study and print their labels');
    expect(find.text('• Create room Study'), findsOneWidget);
    expect(db.storageUnits, isEmpty);

    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(db.storageUnits, hasLength(4));
    expect(find.textContaining('created 4 storage units'), findsOneWidget);
    expect(find.textContaining('labels.pdf'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(db.storageUnits, isEmpty);
    expect(db.rooms, isEmpty);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('Cancel changes nothing', (tester) async {
    await open(tester);
    await say(tester, 'create 4 shelves in Study');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm'), findsNothing);
    expect(db.rooms, isEmpty);
  });

  testWidgets('shows a new preview if the home changed before Confirm',
      (tester) async {
    await open(tester);
    await say(tester, 'create 2 shelves in Study');
    final element = tester.element(find.byType(AssistantScreen));
    final container = ProviderScope.containerOf(element);
    await container
        .read(appRoomRepositoryProvider)
        .createRoom(homeId: 'home-001', name: 'Study');
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(db.storageUnits, isEmpty);
    expect(find.textContaining('made a new one'), findsOneWidget);

    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(db.storageUnits, hasLength(2));
    expect(db.rooms, hasLength(1));
  });

  testWidgets('switching home drops the pending plan', (tester) async {
    await open(tester);
    await say(tester, 'create 2 shelves in Study');
    final element = tester.element(find.byType(AssistantScreen));
    ProviderScope.containerOf(element)
        .read(activeHomeIdProvider.notifier)
        .state = 'home-002';
    await tester.pumpAndSettle();
    expect(find.text('Confirm'), findsNothing);
  });

  testWidgets('explains itself when no model is connected', (tester) async {
    await open(tester);
    await say(tester, 'sort out my attic for me');
    expect(find.textContaining('no AI model is connected'), findsOneWidget);
    expect(client.asked, isEmpty);
  });

  testWidgets('uses the model only for messages the rules do not cover',
      (tester) async {
    store.saved = const AssistantEndpoint(url: 'https://a.test', token: 't');
    await open(tester);
    await say(tester, 'show my storage units');
    expect(client.asked, isEmpty);

    await say(tester, 'sort out my attic for me');
    expect(client.asked, ['sort out my attic for me']);
    expect(find.text('• Create room Attic'), findsOneWidget);
    expect(db.rooms, isEmpty);
  });

  testWidgets('saves the server address and tests the connection',
      (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('AI model server'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('assistant-url')),
      'http://a.test',
    );
    await tester.enterText(find.byKey(const Key('assistant-token')), 'abc');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('must start with https'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('assistant-url')),
      'https://a.test',
    );
    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();
    expect(find.textContaining('not loaded yet'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.saved?.url, 'https://a.test');
    expect(find.byType(AlertDialog), findsNothing);
  });
}
