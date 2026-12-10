import 'dart:convert';
import 'dart:io';

// 검색 결과 1건
class Place {
  const Place({required this.name, required this.address, required this.lat, required this.lng});

  final String name;
  final String address;
  final double lat;
  final double lng;
}

// 주소·장소 이름 → 좌표 (OpenStreetMap의 Nominatim, 무료)
// 이용 규칙: 1초에 1번 이하, 앱 이름을 밝힐 것 → 글자 칠 때마다가 아니라 '검색'을 누를 때만 요청
Future<List<Place>> searchPlaces(String query) async {
  final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
    'q': query,
    'format': 'jsonv2',
    'limit': '8',
    'countrycodes': 'kr',
    'accept-language': 'ko',
  });

  final list = await _getJson(uri) as List;
  return list.map((e) {
    final full = e['display_name'] as String;
    final name = e['name'] as String? ?? '';
    return Place(
      name: name.isEmpty ? full.split(',').first : name,
      address: full,
      lat: double.parse(e['lat'] as String),
      lng: double.parse(e['lon'] as String),
    );
  }).toList();
}

// 좌표 → "동작구 흑석동 흑석로 84" 같은 짧은 주소. 못 찾으면(인터넷 끊김 등) null
Future<String?> findAddress(double lat, double lng) async {
  final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
    'lat': '$lat',
    'lon': '$lng',
    'format': 'jsonv2',
    'zoom': '18', // 건물 단위
    'accept-language': 'ko',
  });
  try {
    final result = await _getJson(uri) as Map<String, dynamic>;
    final a = result['address'] as Map<String, dynamic>;
    final name = result['name'] as String? ?? '';
    final road = [a['road'], a['house_number']].nonNulls.join(' ');
    final text = [
      a['borough'] ?? a['county'] ?? a['city'],
      a['quarter'] ?? a['suburb'] ?? a['village'],
      name.isNotEmpty ? name : road,
    ].nonNulls.where((s) => s != '').toSet().join(' ');
    return text.isEmpty ? null : text;
  } catch (_) {
    return null;
  }
}

Future<dynamic> _getJson(Uri uri) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final request = await client.getUrl(uri);
    request.headers.set(HttpHeaders.userAgentHeader, 'Hipper/1.0 (com.eunhyo17.hipper)');
    final response = await request.close().timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      throw HttpException('검색 실패 (${response.statusCode})', uri: uri);
    }
    return jsonDecode(await response.transform(utf8.decoder).join());
  } finally {
    client.close();
  }
}
