// Smoke test : vérifie que l'app démarre et affiche l'écran de splash/
// onboarding quand aucune session n'est persistée (cas par défaut en test,
// flutter_secure_storage n'a pas de plateforme réelle mais répond avec des
// valeurs nulles, ce qui correspond à AuthStatus.unauthenticated).

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:psyconnect/app.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('Affiche le splash quand aucune session n\'est active',
      (WidgetTester tester) async {
    await tester.pumpWidget(const PsyConnectApp());
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();

    expect(find.text('Je cherche\nun psychologue'), findsOneWidget);
    expect(find.text("J'exerce et\nj'accompagne"), findsOneWidget);
  });

  testWidgets('Le bouton "patient" ouvre l\'inscription', (tester) async {
    await tester.pumpWidget(const PsyConnectApp());
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Je cherche\nun psychologue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Je cherche\nun psychologue'));
    await tester.pumpAndSettle();

    expect(find.text('Étape 1 sur 2, votre compte'), findsOneWidget);
  });
}
