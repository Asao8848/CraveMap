import 'package:material_ui/material_ui.dart';

import 'core/amap_key_store.dart';
import 'core/location_cache.dart';
import 'core/map_consent_store.dart';
import 'core/recall_unlock_store.dart';
import 'data/backup_file_gateway.dart';
import 'data/backup_service.dart';
import 'data/dish_photo_store.dart';
import 'data/local_shop_store.dart';
import 'map/amap_provider.dart';
import 'onboarding_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await LocalShopStore.open();
  final photoStore = await FileDishPhotoStore.open();
  final backupService = BackupService(store: store, photoStore: photoStore);
  runApp(
    AmapOnboardingGate(
      store: store,
      keyStore: SharedPreferencesAmapKeyStore(),
      createMapProvider: (String key) => AmapMapProvider(androidKey: key),
      consentStore: SharedPreferencesMapConsentStore(),
      recallUnlockStore: SharedPreferencesRecallUnlockStore(),
      locationCache: SharedPreferencesLocationCache(),
      photoStore: photoStore,
      backupService: backupService,
      fileGateway: const MethodChannelBackupFileGateway(),
    ),
  );
}
