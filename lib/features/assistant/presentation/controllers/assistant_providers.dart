import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/config/repository_providers.dart';
import '../../../qr/domain/services/qr_pdf_service.dart';
import '../../data/assistant_endpoint.dart';
import '../../data/assistant_model_client.dart';
import '../../domain/services/assistant_executor.dart';
import 'assistant_controller.dart';

final assistantEndpointStoreProvider = Provider<AssistantEndpointStore>(
  (ref) => const FileAssistantEndpointStore(),
);

/// Current model server address and token.
final assistantEndpointProvider =
    StateNotifierProvider<AssistantEndpointNotifier, AssistantEndpoint>(
  (ref) => AssistantEndpointNotifier(ref.watch(assistantEndpointStoreProvider)),
);

class AssistantEndpointNotifier extends StateNotifier<AssistantEndpoint> {
  AssistantEndpointNotifier(this._store) : super(AssistantEndpoint.fromBuild) {
    ready = _load();
  }

  final AssistantEndpointStore _store;
  bool _edited = false;

  /// Completes once the saved endpoint has been read.
  late final Future<void> ready;

  Future<void> _load() async {
    try {
      final saved = await _store.load();
      if (saved != null && mounted && !_edited) state = saved;
    } catch (e) {
      debugPrint('Assistant endpoint not loaded: $e');
    }
  }

  /// Uses [endpoint] from now on. Returns false if it could not be saved, in
  /// which case it still works until the app is closed.
  Future<bool> update(AssistantEndpoint endpoint) async {
    _edited = true;
    state = endpoint;
    try {
      await _store.save(endpoint);
      return true;
    } catch (e) {
      debugPrint('Assistant endpoint not saved: $e');
      return false;
    }
  }
}

/// Builds a model client for an endpoint. Overridden in tests.
final assistantClientFactoryProvider =
    Provider<AssistantModelClient Function(AssistantEndpoint)>(
  (ref) => (endpoint) => HttpAssistantModelClient(endpoint: endpoint),
);

/// The client for the saved endpoint, or null while none is set.
final assistantModelClientProvider = Provider<AssistantModelClient?>((ref) {
  final endpoint = ref.watch(assistantEndpointProvider);
  if (!endpoint.isConfigured) return null;
  final client = ref.watch(assistantClientFactoryProvider)(endpoint);
  if (client is HttpAssistantModelClient) ref.onDispose(client.close);
  return client;
});

/// Writes the label PDF. Overridden in tests, which have no file viewer.
final assistantLabelExporterProvider = Provider<LabelExporter>(
  (ref) => (units, roomNames) => QrPdfService.saveAndOpenLabelSheetPdf(
        storageUnits: units,
        roomNames: roomNames,
      ),
);

final assistantExecutorProvider = Provider<AssistantExecutor>(
  (ref) => AssistantExecutor(
    rooms: ref.watch(appRoomRepositoryProvider),
    storage: ref.watch(appStorageRepositoryProvider),
    items: ref.watch(appItemRepositoryProvider),
    movement: ref.watch(appMovementRepositoryProvider),
    exportLabels: ref.watch(assistantLabelExporterProvider),
  ),
);

final assistantControllerProvider =
    StateNotifierProvider<AssistantController, AssistantState>((ref) {
  final controller = AssistantController(ref);
  // A plan or undo made for one home must never run against another.
  ref.listen<String>(
    activeHomeIdProvider,
    (_, __) => controller.onHomeChanged(),
  );
  ref.listen<bool>(
    useFirebaseBackendProvider,
    (_, __) => controller.onHomeChanged(),
  );
  return controller;
});
