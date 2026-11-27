import '../../core/constants/app_constants.dart';
import '../legal/legal_links.dart';

/// Fixed settings of the GPS Camera. Map / weather switches and the tile address can also be changed from the
/// remote settings JSON (keys `gps.*`, see RemoteSettings).
class GpsConfig {
  GpsConfig._();

  /// Album (folder) in the gallery: Pictures/Fyleon GPS Camera
  static const albumName = 'Fyleon GPS Camera';

  /// Map pictures: OpenStreetMap standard tiles. Their usage rules: a real User-Agent, attribution, light use
  /// (a few tiles per photo, cached). For heavy use switch to a paid tile provider through the remote setting `gps.tileUrl`.
  static const tileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const tileAttribution = '© OpenStreetMap contributors';
  static const tileZoom = 17;

  /// Weather: Open-Meteo (no key). Its free plan is for NON-commercial use: before you switch weather on in a
  /// monetised app, take a commercial plan or another provider (see MONETIZATION.md). Off by default (`gps.weather`).
  static const weatherUrl = 'https://api.open-meteo.com/v1/forecast';

  static String get userAgent => 'Fyleon/${AppConstants.version} (GPS Camera; +${LegalLinks.product})';
}
