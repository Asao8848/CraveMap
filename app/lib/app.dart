import 'package:material_ui/material_ui.dart';

import 'core/location_cache.dart';
import 'core/map_consent_store.dart';
import 'core/recall_unlock_store.dart';
import 'core/theme.dart';
import 'data/backup_file_gateway.dart';
import 'data/backup_service.dart';
import 'data/dish_photo_store.dart';
import 'data/shop_repository.dart';
import 'map/map_provider.dart';
import 'screens/home_page.dart';

class FoodMapApp extends StatelessWidget {
  const FoodMapApp({
    super.key,
    required this.store,
    this.mapProvider,
    this.consentStore,
    this.locationCache,
    this.photoStore,
    this.backupService,
    this.fileGateway,
    this.onChangeKey,
    this.recallUnlockStore,
  });

  final ShopStore store;
  final MapProvider? mapProvider;
  final MapConsentStore? consentStore;
  final LocationCache? locationCache;
  final DishPhotoStore? photoStore;
  final BackupService? backupService;
  final BackupFileGateway? fileGateway;
  final Future<void> Function(String key)? onChangeKey;
  final RecallUnlockStore? recallUnlockStore;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '馋',
      debugShowCheckedModeBanner: false,
      theme: buildWarmTheme(),
      home: HomePage(
        store: store,
        mapProvider: mapProvider,
        consentStore: consentStore ?? MemoryMapConsentStore(),
        locationCache: locationCache,
        photoStore: photoStore,
        backupService: backupService,
        fileGateway: fileGateway,
        onChangeKey: onChangeKey,
        recallUnlockStore: recallUnlockStore,
      ),
    );
  }
}
