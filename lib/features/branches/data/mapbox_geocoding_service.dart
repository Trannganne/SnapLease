import 'package:dio/dio.dart';
import '../../../domain/entities/geo_coordinates.dart';

enum GeocodeStatus { found, notFound, unreliable, unauthorized, failed }

class GeocodeResult {
  final GeocodeStatus status;
  final GeoCoordinates? coordinates;
  final bool isApproximate;
  const GeocodeResult(
    this.status, [
    this.coordinates,
    this.isApproximate = false,
  ]);
}

abstract class BranchGeocoder {
  Future<GeocodeResult> geocode(String address);
}

/// Mapbox Geocoding API v6 forward geocoding (Temporary Geocoding).
///
/// Priority 2: Free-text forward geocoding for feature_type == 'address'
/// Priority 3: Structured Input forward geocoding for feature_type == 'address'
/// Priority 4: Verified street-level approximate location matching street + administrative context
class MapboxGeocodingService implements BranchGeocoder {
  static const endpoint = 'https://api.mapbox.com/search/geocode/v6/forward';
  static const _minLat = 8.0, _maxLat = 24.0, _minLon = 102.0, _maxLon = 110.0;
  static const _trusted = {'exact', 'high', 'medium'};

  final String token;
  final Dio _dio;
  final Map<String, GeocodeResult> _session = {};
  final Map<String, Future<GeocodeResult>> _inFlight = {};

  MapboxGeocodingService({required this.token, Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              sendTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 10),
            ),
          );

  static bool isValidToken(String token) =>
      token.startsWith('pk.') &&
      token.length > 20 &&
      !RegExp(r'\s').hasMatch(token);

  @override
  Future<GeocodeResult> geocode(String address) {
    final query = address.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (query.isEmpty) {
      return Future.value(const GeocodeResult(GeocodeStatus.notFound));
    }
    if (!isValidToken(token)) {
      return Future.value(const GeocodeResult(GeocodeStatus.unauthorized));
    }
    final cached = _session[query];
    if (cached != null) return Future.value(cached);
    return _inFlight.putIfAbsent(
      query,
      () => _fetch(query).whenComplete(() {
        _inFlight.remove(query);
      }),
    );
  }

  Future<GeocodeResult> _fetch(String query) async {
    try {
      // Priority 2: Free-text query
      final response = await _dio.get<Object?>(
        endpoint,
        queryParameters: {
          'q': query,
          'country': 'vn',
          'autocomplete': 'false',
          'language': 'vi',
          'limit': 5,
          'access_token': token,
        },
      );
      final exactResult = parseExactAddress(response.data, query);
      if (exactResult.status == GeocodeStatus.found) {
        _session[query] = exactResult;
        return exactResult;
      }

      // Priority 3: Structured Input query
      final structured = parseStructuredQuery(query);
      Object? structuredData;
      if (structured != null) {
        try {
          final sResp = await _dio.get<Object?>(
            endpoint,
            queryParameters: {
              ...structured,
              'country': 'vn',
              'autocomplete': 'false',
              'language': 'vi',
              'limit': 5,
              'access_token': token,
            },
          );
          structuredData = sResp.data;
          final sExact = parseExactAddress(structuredData, query);
          if (sExact.status == GeocodeStatus.found) {
            _session[query] = sExact;
            return sExact;
          }
        } catch (_) {}
      }

      // Priority 4: Verified street-level approximate fallback
      final streetCoords =
          parseReliableStreet(response.data, query) ??
          (structuredData != null
              ? parseReliableStreet(structuredData, query)
              : null);
      if (streetCoords != null) {
        final approxResult = GeocodeResult(
          GeocodeStatus.found,
          streetCoords,
          true,
        );
        _session[query] = approxResult;
        return approxResult;
      }

      final result =
          exactResult.status == GeocodeStatus.notFound
              ? const GeocodeResult(GeocodeStatus.notFound)
              : const GeocodeResult(GeocodeStatus.unreliable);
      _session[query] = result;
      return result;
    } on DioException catch (error) {
      final code = error.response?.statusCode;
      return GeocodeResult(
        code == 401 || code == 403
            ? GeocodeStatus.unauthorized
            : GeocodeStatus.failed,
      );
    } catch (_) {
      return const GeocodeResult(GeocodeStatus.failed);
    }
  }

  static GeocodeResult parseExactAddress(Object? body, String query) {
    if (body is! Map) return const GeocodeResult(GeocodeStatus.failed);
    final features = body['features'];
    if (features is! List) return const GeocodeResult(GeocodeStatus.failed);
    if (features.isEmpty) return const GeocodeResult(GeocodeStatus.notFound);
    for (final feature in features) {
      final coordinates = _reliableAddressCoordinates(feature, query);
      if (coordinates != null) {
        return GeocodeResult(GeocodeStatus.found, coordinates, false);
      }
    }
    return const GeocodeResult(GeocodeStatus.unreliable);
  }

  static GeoCoordinates? _reliableAddressCoordinates(
    Object? feature,
    String query,
  ) {
    if (feature is! Map) return null;
    final props = feature['properties'];
    if (props is! Map || props['feature_type'] != 'address') return null;
    final match = props['match_code'];
    if (match is! Map || !_trusted.contains(match['confidence'])) return null;
    if (match['address_number'] == 'unmatched' ||
        match['street'] == 'unmatched') {
      return null;
    }
    final number = houseNumber(query);
    if (number != null) {
      final actual =
          (props['address_number'] ?? props['name'] ?? '')
              .toString()
              .toLowerCase();
      if (!RegExp('(^|\\D)${RegExp.escape(number)}(?!\\d)').hasMatch(actual)) {
        return null;
      }
    }
    final geometry = feature['geometry'];
    if (geometry is! Map || geometry['type'] != 'Point') return null;
    final raw = geometry['coordinates'];
    if (raw is! List || raw.length < 2) return null;
    final coordinates = GeoCoordinates.parse(raw[1], raw[0]);
    if (coordinates == null) return null;
    final inside =
        coordinates.latitude >= _minLat &&
        coordinates.latitude <= _maxLat &&
        coordinates.longitude >= _minLon &&
        coordinates.longitude <= _maxLon;
    return inside ? coordinates : null;
  }

  static GeoCoordinates? parseReliableStreet(Object? body, String query) {
    if (body is! Map) return null;
    final features = body['features'];
    if (features is! List || features.isEmpty) return null;

    final targetStreet = extractStreet(query)?.toLowerCase();
    final targetCity = extractCityOrProvince(query)?.toLowerCase();
    final targetDistrict = extractDistrict(query)?.toLowerCase();
    if (targetStreet == null || targetCity == null) return null;

    final validCandidates = <GeoCoordinates>[];

    for (final feature in features) {
      if (feature is! Map) continue;
      final props = feature['properties'];
      if (props is! Map || props['feature_type'] != 'street') continue;

      final streetName = (props['name'] ?? '').toString().toLowerCase();
      final streetMatches =
          streetName.contains(targetStreet) ||
          targetStreet.contains(streetName);
      if (!streetMatches) continue;

      final fullAddress =
          (props['full_address'] ?? props['place_formatted'] ?? '')
              .toString()
              .toLowerCase();
      final context = props['context'];
      String contextStr = fullAddress;
      if (context is Map) {
        contextStr +=
            ' ${context.values.map((v) => v is Map ? v['name'] ?? '' : '').join(' ').toLowerCase()}';
      }

      // City / Province must strictly match
      final cityMatches =
          contextStr.contains(targetCity) ||
          (targetCity == 'hồ chí minh' &&
              (contextStr.contains('hồ chí minh') ||
                  contextStr.contains('ho chi minh')));
      if (!cityMatches) continue;

      // If query specifies a district, district must also match
      if (targetDistrict != null && !contextStr.contains(targetDistrict)) {
        continue;
      }

      final geometry = feature['geometry'];
      if (geometry is! Map || geometry['type'] != 'Point') continue;
      final raw = geometry['coordinates'];
      if (raw is! List || raw.length < 2) continue;
      final coords = GeoCoordinates.parse(raw[1], raw[0]);
      if (coords == null) continue;
      if (coords.latitude < _minLat ||
          coords.latitude > _maxLat ||
          coords.longitude < _minLon ||
          coords.longitude > _maxLon) {
        continue;
      }
      validCandidates.add(coords);
    }

    if (validCandidates.isEmpty) return null;

    // Disambiguation check: all matching candidates must be close segments of the same road
    // If multiple candidates are in different districts or far apart (> 8 km), reject as ambiguous
    final first = validCandidates.first;
    final allSameRoadSegment = validCandidates.every(
      (c) => c.distanceKmTo(first) < 8.0,
    );
    if (!allSameRoadSegment) {
      return null;
    }
    return first;
  }

  static String? houseNumber(String query) {
    final match = RegExp(
      r'^\s*(?:s[ốo]\s*)?(\d+[a-zA-Z]?)(?!\d)',
      caseSensitive: false,
    ).firstMatch(query);
    return match?.group(1)?.toLowerCase();
  }

  static String? extractStreet(String query) {
    final parts = query.split(',');
    if (parts.isEmpty) return null;
    final firstPart = parts[0].trim();
    final stripped =
        firstPart
            .replaceFirst(
              RegExp(
                r'^\s*(?:s[ốo]\s*)?\d+[a-zA-Z]?\s+(?:đường\s+)?',
                caseSensitive: false,
              ),
              '',
            )
            .trim();
    return stripped.isNotEmpty ? stripped : null;
  }

  static String? extractDistrict(String query) {
    final match = RegExp(
      r'(?:quận|huyện|thị xã|tp\.|thành phố)\s+([0-9a-zA-Z\s\u00C0-\u1EF9]+)',
      caseSensitive: false,
    ).firstMatch(query);
    return match?.group(0)?.trim().toLowerCase();
  }

  static String? extractCityOrProvince(String query) {
    final lower = query.toLowerCase();
    const knownCities = [
      'hồ chí minh',
      'tp. hcm',
      'tp hcm',
      'tphcm',
      'sài gòn',
      'hà nội',
      'đà nẵng',
      'hải phòng',
      'cần thơ',
      'bà rịa',
      'vũng tàu',
      'bình dương',
      'đồng nai',
      'nha trang',
      'khánh hòa',
      'huế',
      'thừa thiên huế',
      'quảng nam',
      'đà lạt',
      'lâm đồng',
    ];
    for (final city in knownCities) {
      if (lower.contains(city)) {
        if (city == 'tp. hcm' ||
            city == 'tp hcm' ||
            city == 'tphcm' ||
            city == 'sài gòn') {
          return 'hồ chí minh';
        }
        return city;
      }
    }
    final parts = query.split(',');
    if (parts.length >= 2) {
      return parts.last.trim().toLowerCase();
    }
    return null;
  }

  static Map<String, String>? parseStructuredQuery(String query) {
    final number = houseNumber(query);
    final street = extractStreet(query);
    final city = extractCityOrProvince(query);
    if (number != null && street != null) {
      return {
        'address_number': number,
        'street': street,
        if (city != null) 'place': city,
      };
    }
    return null;
  }
}
