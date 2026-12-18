import 'package:material_ui/material_ui.dart';

import 'core/amap_key_store.dart';
import 'core/location_cache.dart';
import 'core/map_consent_store.dart';
import 'data/db.dart';
import 'data/dish_photo_store.dart';
import 'data/shop_repository.dart';
import 'map/amap_provider.dart';
import 'onboarding_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final database = await AppDatabase.open();
  final photoStore = await FileDishPhotoStore.open();
  runApp(
    AmapOnboardingGate(
      store: ShopRepository(database),
      keyStore: SharedPreferencesAmapKeyStore(),
      createMapProvider: (String key) => AmapMapProvider(androidKey: key),
      consentStore: SharedPreferencesMapConsentStore(),
      locationCache: SharedPreferencesLocationCache(),
      photoStore: photoStore,
    ),
  );
}
