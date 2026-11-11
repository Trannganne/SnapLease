import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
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
  Future<GeocodeResult> geocode(String address, {String? branchId});
}

/// Debug-console metadata only. Never pass URLs, responses, tokens or points.
class BranchMapDiagnostics {
  static String branchId(String? value) =>
      value != null && RegExp(r'^[A-Z0-9_-]{1,48}$').hasMatch(value)
          ? value
          : 'unspecified';

  static void record(Map<String, Object?> metadata) {
    if (kDebugMode) {
      debugPrint('SNAPLEASE_BRANCH_DIAG ${jsonEncode(metadata)}');
    }
  }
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
  final void Function(Map<String, Object?>)? diagnostics;
  final Map<String, GeocodeResult> _session = {};
  final Map<String, Future<GeocodeResult>> _inFlight = {};

  MapboxGeocodingService({required this.token, Dio? dio, this.diagnostics})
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
  Future<GeocodeResult> geocode(String address, {String? branchId}) {
    final id = BranchMapDiagnostics.branchId(branchId);
    final query = address.trim().replaceAll(RegExp(r'\s+'), ' ');
    _trace({
      'event': 'geocodeStart',
      'branchId': id,
      'validPublicToken': isValidToken(token),
      'hasAddress': query.isNotEmpty,
    });
    if (query.isEmpty) {
      return Future.value(const GeocodeResult(GeocodeStatus.notFound));
    }
    if (!isValidToken(token)) {
      return Future.value(const GeocodeResult(GeocodeStatus.unauthorized));
    }
    final cached = _session[query];
    if (cached != null && cached.status == GeocodeStatus.found) {
      _trace({
        'event': 'geocodeCached',
        'branchId': id,
        'status': cached.status.name,
        'accepted': cached.coordinates != null,
      });
      return Future.value(cached);
    }
    return _inFlight.putIfAbsent(
      query,
      () => _fetch(query, id).whenComplete(() {
        _inFlight.remove(query);
      }),
    );
  }

  void _trace(Map<String, Object?> metadata) =>
      diagnostics != null
          ? diagnostics!(metadata)
          : BranchMapDiagnostics.record(metadata);

  void _traceResponse(
    Object? body,
    String query,
    String id,
    String phase,
    int? http,
    RequestOptions options,
  ) {
    final features = body is Map ? body['features'] : null;
    final sent = options.uri.queryParameters;
    _trace({
      'event': 'geocodeResponse',
      'branchId': id,
      'phase': phase,
      'http': http,
      'validResponseShape': features is List,
      'featureCount': features is List ? features.length : 0,
      'exactAccepted': parseExactAddress(body, query).coordinates != null,
      'streetAccepted': parseReliableStreet(body, query) != null,
      'requestPolicy': 'vn-region-place-locality',
      'requestMetadata': {
        'limit': int.tryParse(sent['limit'] ?? ''),
        if (sent['region'] != null)
          'regionKey': _safeGeographicKey(sent['region']!),
        if (sent['place'] != null)
          'placeKey': _safeGeographicKey(sent['place']!),
        if (sent['locality'] != null)
          'localityKey': _safeGeographicKey(sent['locality']!),
      },
    });
    if (features is! List) return;
    for (var index = 0; index < features.length && index < 10; index++) {
      final feature = features[index];
      final props = feature is Map ? feature['properties'] : null;
      if (props is! Map) {
        _trace({
          'event': 'candidate',
          'branchId': id,
          'phase': phase,
          'index': index,
          'reason': 'invalidProperties',
        });
        continue;
      }
      final isStreet = props['feature_type'] == 'street';
      final streetMatches =
          _streetKey((props['name'] ?? '').toString()) ==
          _streetKey(extractStreet(query) ?? '');
      final area = _areaEvidence(props);
      final areaReason = _areaRejection(props, query);
      _trace({
        'event': 'candidate', 'branchId': id, 'phase': phase,
        'index': index, 'isStreet': isStreet,
        'hasValidCoordinates': feature is Map && _coordinates(feature) != null,
        'streetMatches': streetMatches,
        'preferredStreetMatches':
            props['name_preferred'] is String &&
            _streetKey(props['name_preferred'] as String) ==
                _streetKey(extractStreet(query) ?? ''),
        // Public, normalized road/administrative names, not full addresses.
        if (isStreet)
          'streetKey': _safeGeographicKey((props['name'] ?? '').toString()),
        'provinceKeys': area.provinces.map(_safeGeographicKey).toList(),
        'districtKeys': area.districts.map(_safeGeographicKey).toList(),
        'wardKeys': area.wards.map(_safeGeographicKey).toList(),
        'contextAreas': {
          if (props['context'] is Map)
            for (final key in [
              'region',
              'district',
              'place',
              'locality',
              'neighborhood',
            ])
              if ((props['context'] as Map)[key] is Map &&
                  ((props['context'] as Map)[key] as Map)['name'] is String)
                key: _safeGeographicKey(
                  ((props['context'] as Map)[key] as Map)['name'] as String,
                ),
        },
        'reason':
            !isStreet
                ? 'featureTypeNotStreet'
                : !streetMatches
                ? 'streetNameMismatch'
                : areaReason ??
                    (feature is! Map || _coordinates(feature) == null
                        ? 'invalidCoordinates'
                        : 'candidatePassed'),
      });
    }
  }

  static String _safeGeographicKey(String value) {
    final key = _normalize(value);
    if (key.isEmpty ||
        key.length > 80 ||
        RegExp(
          r'pk[. ]|sk[. ]|://|token|secret|bearer',
          caseSensitive: false,
        ).hasMatch(value) ||
        !RegExp(r'^[a-z0-9 ]+$').hasMatch(key)) {
      return 'withheld';
    }
    return key;
  }

  Future<GeocodeResult> _fetch(String query, String id) async {
    try {
      // Priority 2: Free-text query
      final response = await _dio.get<Object?>(
        endpoint,
        queryParameters: {
          'q': query,
          'country': 'vn',
          'autocomplete': 'false',
          'language': 'vi',
          'limit': 10,
          'types': 'address,street',
          'access_token': token,
        },
      );
      _traceResponse(
        response.data,
        query,
        id,
        'text',
        response.statusCode,
        response.requestOptions,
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
              'limit': 10,
              'types': 'address,street',
              'access_token': token,
            },
          );
          structuredData = sResp.data;
          _traceResponse(
            structuredData,
            query,
            id,
            'structured',
            sResp.statusCode,
            sResp.requestOptions,
          );
          final sExact = parseExactAddress(structuredData, query);
          if (sExact.status == GeocodeStatus.found) {
            _session[query] = sExact;
            return sExact;
          }
        } on DioException catch (error) {
          _trace({
            'event': 'geocodeFailure',
            'branchId': id,
            'phase': 'structured',
            'http': error.response?.statusCode,
            'category': error.type.name,
          });
        } catch (_) {
          _trace({
            'event': 'geocodeFailure',
            'branchId': id,
            'phase': 'structured',
            'category': 'invalidResponse',
          });
        }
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
      return result;
    } on DioException catch (error) {
      final code = error.response?.statusCode;
      _trace({
        'event': 'geocodeFailure',
        'branchId': id,
        'phase': 'text',
        'http': code,
        'category': error.type.name,
      });
      return GeocodeResult(
        code == 401 || code == 403
            ? GeocodeStatus.unauthorized
            : GeocodeStatus.failed,
      );
    } catch (_) {
      _trace({
        'event': 'geocodeFailure',
        'branchId': id,
        'category': 'invalidResponse',
      });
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
      final context = props['context'];
      final address = context is Map ? context['address'] : null;
      final actual =
          props['address_number'] ??
          (address is Map ? address['address_number'] : null) ??
          houseNumber((props['name'] ?? '').toString());
      if (actual?.toString().toLowerCase() != number) return null;
    }
    final context = props['context'];
    final street = context is Map ? context['street'] : null;
    final targetStreet = _streetKey(extractStreet(query) ?? '');
    final actualStreet = street is Map ? street['name'] : null;
    if (targetStreet.isEmpty ||
        _streetKey(
              actualStreet?.toString() ??
                  extractStreet((props['name'] ?? '').toString()) ??
                  '',
            ) !=
            targetStreet) {
      return null;
    }
    if (extractCityOrProvince(query) != null && !_matchesArea(props, query)) {
      return null;
    }
    return _coordinates(feature);
  }

  static GeoCoordinates? parseReliableStreet(Object? body, String query) {
    if (body is! Map) return null;
    final features = body['features'];
    if (features is! List || features.isEmpty) return null;

    final targetStreet = _streetKey(extractStreet(query) ?? '');
    if (targetStreet.isEmpty || extractCityOrProvince(query) == null) {
      return null;
    }
    final validCandidates =
        <
          ({
            GeoCoordinates coordinates,
            Set<String> districts,
            Set<String> wards,
          })
        >[];

    for (final feature in features) {
      if (feature is! Map) continue;
      final props = feature['properties'];
      if (props is! Map || props['feature_type'] != 'street') continue;

      // A substring (or an empty name) is not proof of the same road.
      if (_streetKey((props['name'] ?? '').toString()) != targetStreet ||
          !_matchesArea(props, query)) {
        continue;
      }
      final coords = _coordinates(feature);
      if (coords == null) continue;
      final area = _areaEvidence(props);
      validCandidates.add((
        coordinates: coords,
        districts: area.districts,
        wards: area.wards,
      ));
    }

    if (validCandidates.isEmpty) return null;

    // Missing lower-level context may only yield an approximate road location.
    // Reject conflicting areas and distant segments, including between candidates
    // other than the first; never promote a street to an exact address.
    for (var i = 0; i < validCandidates.length; i++) {
      for (var j = i + 1; j < validCandidates.length; j++) {
        final a = validCandidates[i], b = validCandidates[j];
        if (a.coordinates.distanceKmTo(b.coordinates) >= 8.0 ||
            {...a.districts, ...b.districts}.length > 1 ||
            {...a.wards, ...b.wards}.length > 1) {
          return null;
        }
      }
    }
    return validCandidates.first.coordinates;
  }

  static GeoCoordinates? _coordinates(Map feature) {
    final geometry = feature['geometry'];
    if (geometry is! Map || geometry['type'] != 'Point') return null;
    final raw = geometry['coordinates'];
    if (raw is! List || raw.length < 2) return null;
    final value = GeoCoordinates.parse(raw[1], raw[0]);
    if (value == null ||
        value.latitude < _minLat ||
        value.latitude > _maxLat ||
        value.longitude < _minLon ||
        value.longitude > _maxLon) {
      return null;
    }
    return value;
  }

  static bool _matchesArea(Map props, String query) =>
      _areaRejection(props, query) == null;

  static String? _areaRejection(Map props, String query) {
    final province = extractCityOrProvince(query);
    if (province == null) return 'queryProvinceMissing';
    final area = _areaEvidence(props);
    if (area.provinces.isEmpty) return 'providerProvinceMissing';
    if (area.provinces.any((value) => value != _provinceKey(province))) {
      return 'provinceMismatch';
    }
    final district = extractDistrict(query), ward = extractWard(query);
    if (area.districts.length > 1) return 'contradictoryDistricts';
    if (area.wards.length > 1) return 'contradictoryWards';
    if (district != null &&
        area.districts.any((v) => v != _adminKey(district))) {
      return 'districtMismatch';
    }
    if (ward != null && area.wards.any((v) => v != _adminKey(ward))) {
      return 'wardMismatch';
    }
    return null;
  }

  static ({Set<String> provinces, Set<String> districts, Set<String> wards})
  _areaEvidence(Map props) {
    final provinces = <String>{}, districts = <String>{}, wards = <String>{};
    var wardLevel = 0;
    void addWard(String name, int level) {
      if (level > wardLevel) {
        wards.clear();
        wardLevel = level;
      }
      if (level == wardLevel) wards.add(_adminKey(name));
    }

    for (final key in ['full_address', 'place_formatted']) {
      final text = props[key];
      if (text is! String) continue;
      final province = extractCityOrProvince(text);
      final district = extractDistrict(text), ward = extractWard(text);
      if (province != null) provinces.add(_provinceKey(province));
      if (district != null) districts.add(_adminKey(district));
      if (ward != null) addWard(ward, 1);
    }
    final context = props['context'];
    if (context is Map) {
      final region = context['region'];
      if (region is Map && region['name'] is String) {
        provinces.add(_provinceKey(region['name'] as String));
      }
      for (final entry in context.entries) {
        final value = entry.value;
        if (value is! Map || value['name'] is! String) continue;
        final name = value['name'] as String, key = _normalize(name);
        if (entry.key == 'country' ||
            entry.key == 'region' ||
            entry.key == 'street' ||
            entry.key == 'address' ||
            entry.key == 'postcode') {
          continue;
        }
        if (_wardPrefix.hasMatch(key)) {
          // A ward may be a municipality (place) with older subdivisions in
          // locality/neighborhood. Those child names are not competing wards.
          addWard(
            name,
            entry.key == 'place'
                ? 4
                : entry.key == 'locality'
                ? 3
                : 2,
          );
        } else if (_districtPrefix.hasMatch(key)) {
          districts.add(_adminKey(name));
        } else if (entry.key == 'locality') {
          // Sài Gòn is a ward here, even though the same text is also a city
          // alias. The provider's typed level takes precedence over aliases.
          addWard(name, 3);
        } else if (provinces.contains(_provinceKey(name))) {
          continue;
        } else if (entry.key == 'district') {
          districts.add(_adminKey(name));
        } else if (entry.key == 'place') {
          if (provinces.isEmpty) {
            provinces.add(_provinceKey(name));
          } else {
            districts.add(_adminKey(name));
          }
        }
      }
    }
    return (provinces: provinces, districts: districts, wards: wards);
  }

  static String? houseNumber(String query) {
    final match = RegExp(
      r'^\s*(?:s[ốo]\s*)?(\d+[a-zA-Z]?(?:[/-]\d+[a-zA-Z]?)*)\b',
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
                r'^\s*(?:s[ốo]\s*)?\d+[a-zA-Z]?(?:[/-]\d+[a-zA-Z]?)*\s+(?:đường\s+)?',
                caseSensitive: false,
              ),
              '',
            )
            .trim();
    return stripped.isNotEmpty ? stripped : null;
  }

  static String? extractDistrict(String query) {
    final parts = _parts(query);
    final province = _provincePart(parts);
    for (final part in parts) {
      final key = _normalize(part);
      if (_districtPrefix.hasMatch(key) ||
          (part != province && _cityPrefix.hasMatch(key))) {
        return part.toLowerCase();
      }
    }
    return null;
  }

  static String? extractCityOrProvince(String query) {
    final part = _provincePart(_parts(query));
    if (part == null) return null;
    final key = _provinceKey(part);
    if (key == 'ho chi minh') return 'hồ chí minh';
    if (key == 'ha noi') return 'hà nội';
    return part
        .replaceFirst(
          RegExp(
            r'^(?:thành\s+phố|thanh\s+pho|tp\.?|tỉnh|tinh)\s*',
            caseSensitive: false,
          ),
          '',
        )
        .toLowerCase();
  }

  static String? extractWard(String query) {
    for (final part in _parts(query)) {
      if (_wardPrefix.hasMatch(_normalize(part))) return part.toLowerCase();
    }
    return null;
  }

  static final _districtPrefix = RegExp(
    r'^(?:quan|q|huyen|h|thi xa|tx|district|county)\s+',
  );
  static final _wardPrefix = RegExp(
    r'^(?:phuong|p|xa|x|thi tran|tt|ward|commune|township)\s+',
  );
  static final _cityPrefix = RegExp(r'^(?:thanh pho|tp|city of)\s+');

  static List<String> _parts(String query) =>
      query
          .split(',')
          .map((v) => v.trim().replaceAll(RegExp(r'\s+'), ' '))
          .where(
            (v) =>
                v.isNotEmpty &&
                !{'viet nam', 'vietnam', 'vn'}.contains(_normalize(v)),
          )
          .toList();

  // Address order supplies the hierarchy, not a list of particular branches or
  // a city-name substring. A provincial city before the province remains a
  // district-level component; a trailing TP./Thành phố is the province level.
  static String? _provincePart(List<String> parts) {
    if (parts.length == 1 && _cityPrefix.hasMatch(_normalize(parts.single))) {
      return parts.single;
    }
    for (var i = parts.length - 1; i > 0; i--) {
      final key = _normalize(parts[i]);
      if (!_wardPrefix.hasMatch(key) && !_districtPrefix.hasMatch(key)) {
        return parts[i];
      }
    }
    return null;
  }

  static String _normalize(String value) {
    var result = value.toLowerCase();
    const accents = {
      'a': 'àáảãạăằắẳẵặâầấẩẫậ',
      'e': 'èéẻẽẹêềếểễệ',
      'i': 'ìíỉĩị',
      'o': 'òóỏõọôồốổỗộơờớởỡợ',
      'u': 'ùúủũụưừứửữự',
      'y': 'ỳýỷỹỵ',
      'd': 'đ',
    };
    accents.forEach((letter, variants) {
      result = result.replaceAll(RegExp('[$variants]'), letter);
    });
    return result
        .replaceAll(RegExp(r'[\u0300-\u036f]'), '')
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim()
        .replaceFirstMapped(RegExp(r'^(q|p|h|x)(?=\d)'), (m) => '${m[1]} ')
        .replaceFirst(RegExp(r'^tp(?=[a-z])'), 'tp ');
  }

  static String _adminKey(String value) => _normalize(value)
      .replaceFirst(
        RegExp(
          r'^(?:thanh pho|tp|tinh|quan|q|huyen|h|thi xa|tx|phuong|p|xa|x|thi tran|tt|city of|district|county|ward|commune|township|province)\s+',
        ),
        '',
      )
      .replaceFirst(RegExp(r'\s+(?:city|province|district|ward)$'), '');

  static String _provinceKey(String value) {
    final key = _adminKey(value);
    return switch (key) {
      'hcm' || 'sai gon' => 'ho chi minh',
      'hn' => 'ha noi',
      _ => key,
    };
  }

  static String _streetKey(String value) =>
      _normalize(value).replaceFirst(RegExp(r'^(?:duong|d|street)\s+'), '');

  static Map<String, String>? parseStructuredQuery(String query) {
    final number = houseNumber(query);
    final street = extractStreet(query);
    final city = extractCityOrProvince(query);
    final district = extractDistrict(query), ward = extractWard(query);
    if (number != null && street != null) {
      return {
        'address_number': number,
        'street': street,
        if (city != null) 'region': city,
        // Observed Vietnam responses put the city in region/place and the
        // current ward in locality. Do not put a ward or a numbered district
        // in place. A provincial city explicitly present remains a place.
        if (district != null && _cityPrefix.hasMatch(_normalize(district)))
          'place': _administrativeQueryName(district)
        else if (city != null)
          'place': city,
        if (ward != null) 'locality': _administrativeQueryName(ward),
      };
    }
    return null;
  }

  static String _administrativeQueryName(String value) =>
      value
          .replaceFirst(
            RegExp(
              r'^(?:thành\s+phố|thanh\s+pho|tp\.?|quận|quan|q\.?|huyện|huyen|h\.?|thị\s+xã|thi\s+xa|tx\.?|phường|phuong|p\.?|xã|xa|x\.?|thị\s+trấn|thi\s+tran|tt\.?)\s*',
              caseSensitive: false,
            ),
            '',
          )
          .trim();
}
