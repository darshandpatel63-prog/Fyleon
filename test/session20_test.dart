// Session 20: GPS Camera maths and rules, legal links, consent memory, remote settings.
// Expected numbers were checked with an independent Python port of the same maths (and the official Plus Code vectors).
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/remote/remote_settings.dart';
import 'package:fyleon/core/storage/prefs.dart';
import 'package:fyleon/features/gpscamera/gps_format.dart';
import 'package:fyleon/features/gpscamera/gps_models.dart';
import 'package:fyleon/features/gpscamera/gps_policy.dart';
import 'package:fyleon/features/legal/legal_links.dart';
import 'package:fyleon/features/legal/legal_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A tiny JPEG header: size (and optionally the EXIF orientation). Enough for parseJpegInfo.
Uint8List _jpeg({required int w, required int h, int? orientation}) {
  final b = BytesBuilder();
  b.add([0xFF, 0xD8]);
  if (orientation != null) {
    final tiff = <int>[
      0x49, 0x49, 0x2A, 0x00, 0x08, 0x00, 0x00, 0x00, // II, 42, IFD at 8
      0x01, 0x00, // one entry
      0x12, 0x01, 0x03, 0x00, 0x01, 0x00, 0x00, 0x00, orientation, 0x00, 0x00, 0x00, // orientation
      0x00, 0x00, 0x00, 0x00,
    ];
    final payload = <int>[0x45, 0x78, 0x69, 0x66, 0x00, 0x00, ...tiff];
    final len = payload.length + 2;
    b.add([0xFF, 0xE1, len >> 8, len & 0xFF, ...payload]);
  }
  b.add([0xFF, 0xC0, 0x00, 0x0B, 0x08, h >> 8, h & 0xFF, w >> 8, w & 0xFF, 0x01, 0x01, 0x11, 0x00]);
  b.add([0xFF, 0xDA, 0x00, 0x02, 0xFF, 0xD9]);
  return b.toBytes();
}

void main() {
  group('coordinates', () {
    test('decimal and DMS text', () {
      expect(formatDecimalCoord(23.022505, isLat: true), '23.022505° N');
      expect(formatDecimalCoord(-72.571362, isLat: false), '72.571362° W');
      expect(formatDmsCoord(23.022505, isLat: true), '23°1\'21.02"N');
      expect(formatCoordinates(23.022505, 72.571362, CoordFormat.decimal), 'Lat 23.022505° N  Long 72.571362° E');
    });

    test('typing a location', () {
      expect(parseCoordinate('23.0225', isLat: true), 23.0225);
      expect(parseCoordinate('72,5714', isLat: false), 72.5714);
      expect(parseCoordinate('23.02 S', isLat: true), -23.02);
      expect(parseCoordinate('72.5W', isLat: false), -72.5);
      expect(parseCoordinate('91', isLat: true), isNull);
      expect(parseCoordinate('181', isLat: false), isNull);
      expect(parseCoordinate('72 E', isLat: true), isNull); // E is not a latitude letter
      expect(parseCoordinate('abc', isLat: true), isNull);
      expect(parseCoordinate('', isLat: true), isNull);
    });

    test('Plus Code (official vectors)', () {
      expect(plusCode(47.0000625, 8.0000625), '8FVC2222+22');
      expect(plusCode(0, 0), '6FG22222+22');
      expect(plusCode(-41.2730625, 174.7859375), '4VCPPQGP+Q9');
      expect(plusCode(37.4220, -122.0841), '849VCWC8+R9');
      expect(plusCode(10, 190), plusCode(10, -170)); // longitude wraps around
    });

    test('distance', () {
      expect(distanceMeters(0, 0, 1, 0), closeTo(111195, 5));
      expect(distanceMeters(23.0, 72.0, 23.0, 72.0), 0);
    });
  });

  group('text helpers', () {
    test('compass names', () {
      expect(compassName(0), 'N');
      expect(compassName(359), 'N');
      expect(compassName(90), 'E');
      expect(compassName(225), 'SW');
      expect(compassName(-90), 'W');
    });

    test('flag emoji', () {
      expect(flagEmoji('IN')!.runes.toList(), [0x1F1EE, 0x1F1F3]);
      expect(flagEmoji('in'), isNotNull);
      expect(flagEmoji('IND'), isNull);
      expect(flagEmoji('1N'), isNull);
      expect(flagEmoji(null), isNull);
    });

    test('accuracy, age, time zone, date, clock', () {
      expect(formatAccuracy(12.4), '±12 m');
      expect(formatAccuracy(1500), '±1.5 km');
      expect(accuracyClass(10), AccuracyClass.good);
      expect(accuracyClass(50), AccuracyClass.fair);
      expect(accuracyClass(500), AccuracyClass.low);
      expect(formatAge(const Duration(seconds: 30)), '30 s');
      expect(formatAge(const Duration(minutes: 3)), '3 min');
      expect(formatAge(const Duration(hours: 5)), '5 h');
      expect(formatAge(const Duration(days: 3)), '3 days');
      expect(formatOffset(const Duration(hours: 5, minutes: 30)), 'GMT +05:30');
      expect(formatOffset(const Duration(hours: -3)), 'GMT -03:00');
      final t = DateTime(2026, 3, 7, 0, 5, 9);
      expect(formatDate(t, DateStyle.dmy), '07/03/2026');
      expect(formatDate(t, DateStyle.mdy), '03/07/2026');
      expect(formatDate(t, DateStyle.ymd), '2026-03-07');
      expect(formatClock(t, hour24: true), '00:05:09');
      expect(formatClock(t, hour24: false), '12:05:09 AM');
      expect(formatClock(DateTime(2026, 1, 1, 15, 0, 0), hour24: false), '03:00:00 PM');
    });
  });

  group('map tiles', () {
    test('tiles around 0,0 at zoom 17', () {
      final c = tileCover(0, 0, 17, size: 512);
      expect(c.tiles.length, 4);
      expect(c.firstX, 65535);
      expect(c.offsetX, closeTo(0, 1e-6));
      expect(c.offsetY, closeTo(0, 1e-6));
      expect(c.tiles.first, const TileRef(65535, 65535, 17));
      expect(c.tiles.last, const TileRef(65536, 65536, 17));
    });

    test('tiles stay inside the world next to the date line', () {
      final c = tileCover(10, 179.9999, 17, size: 512);
      final maxTile = (1 << 17) - 1;
      expect(c.tiles, isNotEmpty);
      for (final t in c.tiles) {
        expect(t.x, inInclusiveRange(0, maxTile));
        expect(t.y, inInclusiveRange(0, maxTile));
      }
    });
  });

  group('photo geometry', () {
    test('reads size and orientation from the JPEG header', () {
      final i = parseJpegInfo(_jpeg(w: 4000, h: 3000, orientation: 6));
      expect(i.width, 4000);
      expect(i.height, 3000);
      expect(i.orientation, 6);
      final j = parseJpegInfo(_jpeg(w: 640, h: 480));
      expect(j.width, 640);
      expect(j.height, 480);
      expect(j.orientation, isNull);
      expect(parseJpegInfo(Uint8List.fromList([1, 2, 3])).width, isNull);
    });

    test('which orientation we must still apply', () {
      final info = parseJpegInfo(_jpeg(w: 4000, h: 3000, orientation: 6));
      expect(manualOrientation(info, 4000, 3000), 6); // decoder left it as stored
      expect(manualOrientation(info, 3000, 4000), 1); // decoder already turned it
      expect(manualOrientation(parseJpegInfo(_jpeg(w: 4000, h: 3000, orientation: 1)), 4000, 3000), 1);
      expect(manualOrientation(const JpegInfo(), 4000, 3000), 1);
    });

    test('orientation matrix 6 = turn 90 degrees clockwise', () {
      expect(orientationMatrix(6, 4000, 3000), [0, 1, 0, 0, -1, 0, 0, 0, 0, 0, 1, 0, 3000, 0, 0, 1]);
      expect(orientationMatrix(1, 4000, 3000), [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
    });

    test('centre crop', () {
      expect(centerCrop(4000, 3000, 2.0), const IntRect(0, 500, 4000, 2000));
      expect(centerCrop(3000, 4000, 2.0), const IntRect(500, 0, 2000, 4000));
      expect(centerCrop(4000, 1000, 2.0), const IntRect(1000, 0, 2000, 1000));
      expect(centerCrop(4000, 3000, null), const IntRect(0, 0, 4000, 3000));
      expect(centerCrop(4000, 3000, 4 / 3), const IntRect(0, 0, 4000, 3000));
    });
  });

  group('compass and level', () {
    test('flat on a table', () {
      // top of the phone to the north
      expect(headingFromSensors([0, 0, 9.81], [0, 30, -40]), closeTo(0, 1e-6));
      // top of the phone to the east
      expect(headingFromSensors([0, 0, 9.81], [-30, 0, -40]), closeTo(90, 1e-6));
      expect(headingFromSensors([0, 0, 0], [1, 2, 3]), isNull);
    });

    test('tilt', () {
      expect(tiltDegrees(0, 9.81), closeTo(0, 1e-9));
      expect(tiltDegrees(9.81 * 0.5, 9.81 * 0.8660254037844386), closeTo(-30, 1e-6));
      expect(tiltDegrees(9.81, 0), closeTo(0, 1e-9)); // landscape, level
    });

    test('smoothing goes the short way round', () {
      expect(smoothAngle(350, 10, 0.5), closeTo(0, 1e-9));
      expect(smoothAngle(null, -10, 0.5), closeTo(350, 1e-9));
      expect(smoothAngle(10, 350, 1.0), closeTo(350, 1e-9));
    });
  });

  group('stamp settings', () {
    test('save and load keeps everything', () {
      final s = const StampSettings().copyWith(
        customTitle: 'Site visit',
        note: '#roof',
        capturedBy: 'Darshan',
        showMap: false,
        mapSide: MapSide.right,
        posX: 0.2,
        posY: 0.3,
        widthFrac: 0.6,
        bgOpacity: 0.3,
        radius: 20,
        hour24: true,
        coordFormat: CoordFormat.dms,
        dateStyle: DateStyle.ymd,
      );
      final back = StampSettings.fromJson(s.toJson());
      expect(back.customTitle, 'Site visit');
      expect(back.note, '#roof');
      expect(back.capturedBy, 'Darshan');
      expect(back.showMap, isFalse);
      expect(back.mapSide, MapSide.right);
      expect(back.posX, 0.2);
      expect(back.widthFrac, 0.6);
      expect(back.radius, 20);
      expect(back.hour24, isTrue);
      expect(back.coordFormat, CoordFormat.dms);
      expect(back.dateStyle, DateStyle.ymd);
      expect(back.enabled, s.enabled);
      expect(back.order, s.order);
    });

    test('broken data never crashes and numbers are clamped', () {
      final s = StampSettings.fromJson({
        'widthFrac': 50,
        'posX': -4,
        'bgOpacity': 'x',
        'order': ['date', 'nonsense', 'date'],
        'enabled': 7,
        'mapSide': 'up',
      });
      expect(s.widthFrac, 0.98);
      expect(s.posX, 0);
      expect(s.bgOpacity, const StampSettings().bgOpacity);
      expect(s.mapSide, MapSide.left);
      expect(s.enabled, StampSettings.defaultEnabled);
      expect(s.order.length, StampField.values.length); // every field exactly once
      expect(s.order.first, StampField.date);
      expect(s.order.toSet().length, StampField.values.length);
    });

    test('default design is bottom centre, reset keeps your texts', () {
      const d = StampSettings();
      expect(d.posX, 0.5);
      expect(d.posY, 1.0);
      final moved = d.copyWith(posX: 0.1, posY: 0.1, note: 'keep me', bgOpacity: 0.9);
      final reset = moved.resetLayout();
      expect(reset.posX, 0.5);
      expect(reset.posY, 1.0);
      expect(reset.bgOpacity, d.bgOpacity);
      expect(reset.note, 'keep me');
    });

    test('presets', () {
      final c = const StampSettings().usePreset(StampPreset.compact);
      expect(c.showMap, isFalse);
      expect(c.has(StampField.place), isTrue);
      expect(c.has(StampField.address), isFalse);
      final m = const StampSettings().usePreset(StampPreset.mapDetails);
      expect(m.showMap, isTrue);
      expect(m.has(StampField.plusCode), isTrue);
    });

    test('template and camera prefs round trip', () {
      final t = StampTemplate('Site', const StampSettings(note: 'x'));
      final back = StampTemplate.fromJson(t.toJson())!;
      expect(back.name, 'Site');
      expect(back.settings.note, 'x');
      expect(StampTemplate.fromJson({'name': ' ', 'settings': {}}), isNull);
      const p = GpsCamPrefs(quality: CaptureQuality.balanced, aspect: AspectChoice.r16x9, timerSeconds: 5, saveOriginal: true, exifGps: false);
      final pb = GpsCamPrefs.fromJson(p.toJson());
      expect(pb.quality, CaptureQuality.balanced);
      expect(pb.aspect, AspectChoice.r16x9);
      expect(pb.timerSeconds, 5);
      expect(pb.saveOriginal, isTrue);
      expect(pb.exifGps, isFalse);
      expect(GpsCamPrefs.fromJson({'timer': 7}).timerSeconds, 0); // only 0, 3, 5, 10 exist
    });

    test('quality levels', () {
      expect(CaptureQuality.maximum.jpegQuality, 95);
      expect(CaptureQuality.maximum.maxLongEdge, isNull);
      expect(CaptureQuality.high.jpegQuality, 92);
      expect(CaptureQuality.balanced.maxLongEdge, 2560);
    });
  });

  group('what is printed on the photo', () {
    final now = DateTime(2026, 3, 7, 14, 30, 0);
    final liveFix = LocationFix(lat: 23.022505, lon: 72.571362, time: now.subtract(const Duration(seconds: 3)), accuracy: 8);
    const addr = AddressInfo(place: 'Navrangpura', region: 'Ahmedabad, Gujarat, India', address: 'CG Road, Navrangpura', isoCountry: 'IN');

    test('normal photo with a live fix', () {
      final c = buildStampContent(StampData(time: now, fix: liveFix, address: addr), const StampSettings(), logoFree: false);
      expect(c.showLogo, isTrue);
      expect(c.headerTitle, defaultStampTitle);
      expect(c.place, 'Navrangpura');
      expect(c.flag, flagEmoji('IN'));
      expect(c.status, isNull);
      final texts = c.lines.map((l) => l.text).toList();
      expect(texts.any((t) => t.startsWith('Lat 23.022505° N')), isTrue);
      expect(texts, contains('CG Road, Navrangpura'));
      expect(texts.any((t) => t.contains('07/03/2026')), isTrue);
      expect(texts.any((t) => t.contains('GMT')), isTrue);
    });

    test('logo hour: no logo and no default title', () {
      final c = buildStampContent(StampData(time: now, fix: liveFix, address: addr), const StampSettings(), logoFree: true);
      expect(c.showLogo, isFalse);
      expect(c.headerTitle, isNull);
      final custom = buildStampContent(StampData(time: now, fix: liveFix), const StampSettings(customTitle: 'My crew'), logoFree: true);
      expect(custom.headerTitle, 'My crew');
    });

    test('missing data is left out, never invented', () {
      final s = const StampSettings().withField(StampField.altitude, true).withField(StampField.accuracy, true).withField(StampField.compass, true).withField(StampField.weather, true);
      final c = buildStampContent(StampData(time: now, fix: liveFix), s, logoFree: false); // no address, no altitude, no heading, no weather
      final texts = c.lines.map((l) => l.text).toList();
      expect(c.place, isNull);
      expect(texts.any((t) => t.startsWith('Altitude')), isFalse);
      expect(texts.any((t) => t.startsWith('Direction')), isFalse);
      expect(texts.any((t) => t.contains('°C')), isFalse);
      expect(texts, contains('Accuracy: ±8 m'));
    });

    test('no location at all', () {
      final c = buildStampContent(StampData(time: now), const StampSettings(), logoFree: false);
      expect(c.status, 'Location not available');
      expect(c.statusWarning, isTrue);
      expect(c.lines.any((l) => l.text.startsWith('Lat')), isFalse);
    });

    test('older fix is labelled with its age', () {
      final old = LocationFix(lat: 1, lon: 2, time: now.subtract(const Duration(minutes: 3)));
      final c = buildStampContent(StampData(time: now, fix: old), const StampSettings(), logoFree: false);
      expect(c.status, 'Last known location (3 min old)');
      expect(c.statusWarning, isTrue);
    });

    test('manual and simulated locations are named as such', () {
      final manual = LocationFix(lat: 1, lon: 2, time: now, manual: true);
      expect(buildStampContent(StampData(time: now, fix: manual), const StampSettings(), logoFree: false).status, 'Manual location');
      final fake = LocationFix(lat: 1, lon: 2, time: now, mocked: true, accuracy: 5);
      expect(buildStampContent(StampData(time: now, fix: fake), const StampSettings(), logoFree: false).status, 'Simulated location');
      final weak = LocationFix(lat: 1, lon: 2, time: now, accuracy: 300);
      expect(buildStampContent(StampData(time: now, fix: weak), const StampSettings(), logoFree: false).status, 'Low GPS accuracy (±300 m)');
    });

    test('weather only when fresh', () {
      final fresh = WeatherInfo(tempC: 31.4, code: 1, windKmh: 12, humidity: 40, observed: now.toUtc().subtract(const Duration(minutes: 20)));
      final stale = WeatherInfo(tempC: 31.4, code: 1, observed: now.toUtc().subtract(const Duration(hours: 3)));
      final s = const StampSettings().withField(StampField.weather, true);
      expect(buildStampContent(StampData(time: now, fix: liveFix, weather: fresh), s, logoFree: false).lines.any((l) => l.text.startsWith('31°C Mainly clear')), isTrue);
      expect(buildStampContent(StampData(time: now, fix: liveFix, weather: stale), s, logoFree: false).lines.any((l) => l.text.contains('°C')), isFalse);
    });

    test('fields can be switched off', () {
      final s = const StampSettings().withField(StampField.coordinates, false).withField(StampField.address, false);
      final c = buildStampContent(StampData(time: now, fix: liveFix, address: addr), s, logoFree: false);
      expect(c.lines.any((l) => l.text.startsWith('Lat')), isFalse);
      expect(c.lines.any((l) => l.text.contains('CG Road')), isFalse);
    });
  });

  group('logo hour and ad rules', () {
    final now = DateTime(2026, 3, 7, 12, 0, 0);

    test('only a confirmed reward gives the hour', () {
      expect(LogoUnlock.afterAd(earned: false, current: null, now: now), isNull);
      final until = LogoUnlock.afterAd(earned: true, current: null, now: now)!;
      expect(until, now.add(const Duration(hours: 1)).millisecondsSinceEpoch);
      expect(LogoUnlock.isActive(until, now.add(const Duration(minutes: 59))), isTrue);
      expect(LogoUnlock.isActive(until, now.add(const Duration(minutes: 61))), isFalse);
      // a failed ad keeps what was there
      expect(LogoUnlock.afterAd(earned: false, current: until, now: now), until);
    });

    test('clock moved back never gives more than one hour', () {
      final farFuture = now.add(const Duration(days: 30)).millisecondsSinceEpoch;
      expect(LogoUnlock.remaining(farFuture, now), const Duration(hours: 1));
      expect(LogoUnlock.remaining(null, now), Duration.zero);
      expect(LogoUnlock.format(const Duration(minutes: 59, seconds: 5)), '59:05');
      expect(LogoUnlock.format(const Duration(hours: 1)), '1:00:00');
    });

    test('one shared counter: 3 openings OR 3 photos', () {
      const p = GpsAdPolicy();
      var s = const GpsAdState();
      s = p.afterOpen(s);
      s = p.afterOpen(s);
      expect(s.pending, isFalse);
      s = p.afterOpen(s);
      expect(s.pending, isTrue);

      var t = const GpsAdState();
      t = p.afterPhotoSaved(t);
      t = p.afterPhotoSaved(t);
      expect(t.pending, isFalse);
      t = p.afterPhotoSaved(t);
      expect(t.pending, isTrue);
    });

    test('only at a safe moment and never inside the cooldown', () {
      const p = GpsAdPolicy();
      final s = const GpsAdState(opens: 3, pending: true);
      expect(p.due(s, now, safeMoment: false), isFalse);
      expect(p.due(s, now, safeMoment: true), isTrue);
      final shown = p.afterShown(s, now);
      expect(shown.opens, 0);
      expect(shown.photos, 0);
      expect(shown.pending, isFalse);
      // counters reach 3 again after 4 minutes: still inside the 10 minute cooldown
      final again = shown.copyWith(opens: 3, pending: true);
      expect(p.due(again, now.add(const Duration(minutes: 4)), safeMoment: true), isFalse);
      expect(p.due(again, now.add(const Duration(minutes: 11)), safeMoment: true), isTrue);
    });

    test('saved state survives a restart and bad data', () {
      const s = GpsAdState(opens: 2, photos: 1, pending: true, lastShownMs: 123);
      final back = GpsAdState.fromJson(s.toJson());
      expect(back.opens, 2);
      expect(back.photos, 1);
      expect(back.pending, isTrue);
      expect(back.lastShownMs, 123);
      expect(GpsAdState.fromJson({'o': 'x', 'p': -5}).opens, 0);
    });
  });

  group('legal links', () {
    const wanted = [
      'https://dd-tech-labs-hub.vercel.app/',
      'https://dd-tech-labs-hub.vercel.app/products/Fyleon/index.html',
      'https://dd-tech-labs-hub.vercel.app/products/Fyleon/privacy-policy.html',
      'https://dd-tech-labs-hub.vercel.app/products/Fyleon/terms-of-service.html',
      'https://dd-tech-labs-hub.vercel.app/products/Fyleon/disclaimer.html',
      'https://dd-tech-labs-hub.vercel.app/products/Fyleon/permissions.html',
      'https://dd-tech-labs-hub.vercel.app/products/Fyleon/data-safety.html',
      'https://dd-tech-labs-hub.vercel.app/products/Fyleon/advertising-disclosure.html',
      'https://dd-tech-labs-hub.vercel.app/products/Fyleon/childrens-privacy.html',
      'https://dd-tech-labs-hub.vercel.app/products/Fyleon/copyright-dmca.html',
      'https://dd-tech-labs-hub.vercel.app/products/Fyleon/security.html',
      'https://dd-tech-labs-hub.vercel.app/products/Fyleon/refund-policy.html',
      'https://dd-tech-labs-hub.vercel.app/products/Fyleon/cookie-policy.html',
      'https://dd-tech-labs-hub.vercel.app/products/Fyleon/faq.html',
      'https://dd-tech-labs-hub.vercel.app/products/Fyleon/contact.html',
    ];

    test('every page of the website is in the app, once', () {
      final urls = LegalLinks.all.map((l) => l.url).toList();
      expect(urls.toSet(), wanted.toSet());
      expect(urls.length, wanted.length);
    });

    test('the first-start documents are terms, privacy and disclaimer', () {
      expect(LegalLinks.mustRead.map((l) => l.url), [LegalLinks.terms, LegalLinks.privacy, LegalLinks.disclaimer]);
    });
  });

  group('first start agreement', () {
    test('asked once, remembered after a restart', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final a = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
      expect(a.read(legalConsentProvider).accepted, isFalse);
      expect(a.read(legalConsentProvider).acceptedAt, isNull);
      await a.read(legalConsentProvider).accept();
      expect(a.read(legalConsentProvider).accepted, isTrue);
      expect(a.read(legalConsentProvider).acceptedAt, isNotNull);
      a.dispose();
      // "next start": a new container on the same saved data
      final b = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
      expect(b.read(legalConsentProvider).accepted, isTrue);
      b.dispose();
    });

    test('an older agreement version asks again', () async {
      SharedPreferences.setMockInitialValues({'legal_accepted_version_v1': legalVersion - 1});
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
      expect(c.read(legalConsentProvider).accepted, isFalse);
      c.dispose();
    });
  });

  group('remote settings for the GPS Camera', () {
    test('defaults', () {
      final s = RemoteSettings.fromJson({});
      expect(s.gpsBannerEnabled, isTrue);
      expect(s.gpsInterstitialEnabled, isTrue);
      expect(s.gpsInterstitialEvery, 3);
      expect(s.gpsInterstitialCooldownSeconds, 600);
      expect(s.gpsMapEnabled, isTrue);
      expect(s.gpsWeatherEnabled, isFalse); // weather needs a licence check first
      expect(s.gpsTileUrl, '');
    });

    test('values from the file, unsafe values refused', () {
      final s = RemoteSettings.fromJson({
        'ads': {'gpsBanner': false, 'gpsInterstitialEvery': 5, 'gpsInterstitialCooldown': 30},
        'gps': {'weather': true, 'tileUrl': 'http://insecure.example/{z}/{x}/{y}.png'},
      });
      expect(s.gpsBannerEnabled, isFalse);
      expect(s.gpsInterstitialEvery, 5);
      expect(s.gpsInterstitialCooldownSeconds, 120); // never below 2 minutes
      expect(s.gpsWeatherEnabled, isTrue);
      expect(s.gpsTileUrl, ''); // only https tile servers
      final ok = RemoteSettings.fromJson({
        'gps': {'tileUrl': 'https://tiles.example/{z}/{x}/{y}.png'},
      });
      expect(ok.gpsTileUrl, 'https://tiles.example/{z}/{x}/{y}.png');
    });

    test('saved and loaded again', () {
      final s = RemoteSettings.fromJson({
        'ads': {'gpsInterstitialEvery': 4},
        'gps': {'map': false},
      });
      final back = RemoteSettings.fromJson(s.toJson());
      expect(back.gpsInterstitialEvery, 4);
      expect(back.gpsMapEnabled, isFalse);
    });
  });
}
