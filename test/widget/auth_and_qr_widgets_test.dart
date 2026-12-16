import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homestock/features/authentication/presentation/screens/login_screen.dart';
import 'package:homestock/features/authentication/presentation/screens/register_screen.dart';
import 'package:homestock/features/qr/presentation/widgets/qr_print_sheet.dart';
import 'package:homestock/features/storage/domain/entities/storage_unit.dart';

void main() {
  testWidgets('LoginScreen renders sign in, guest mode, and register link',
      (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: LoginScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('HomeStock'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.text('Continue as Guest / Demo Mode'), findsOneWidget);
    expect(find.text("Don't have an account? Create Account"), findsOneWidget);
  });

  testWidgets('RegisterScreen renders form fields and CTA', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: RegisterScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Create Account'), findsOneWidget);
    expect(find.text('Register & Get Started'), findsOneWidget);
  });

  testWidgets('QrPrintCard renders storage label with room name and QR ID',
      (tester) async {
    final now = DateTime.now();
    final unit = StorageUnit(
      id: 'storage-test',
      homeId: 'home-001',
      roomId: 'room-bedroom',
      qrId: 'HS-ST-00099',
      name: 'Test Shelf',
      type: 'Shelf',
      createdAt: now,
      updatedAt: now,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: QrPrintCard(storageUnit: unit, roomName: 'Bedroom'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('HomeStock Storage Label'), findsOneWidget);
    expect(find.text('TEST SHELF'), findsOneWidget);
    expect(find.text('HS-ST-00099'), findsOneWidget);
    expect(find.textContaining('Bedroom'), findsOneWidget);
  });
}
