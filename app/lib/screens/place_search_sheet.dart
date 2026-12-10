import 'package:flutter/material.dart';
import '../services/location_service.dart';
import '../services/place_search.dart';

// 아래에서 올라오는 제외 구역 창: 검색 전에는 만든 구역 목록(삭제 가능),
// 검색 결과를 누르면 그 장소를 돌려주고 닫힘
class PlaceSearchSheet extends StatefulWidget {
  const PlaceSearchSheet({super.key});

  @override
  State<PlaceSearchSheet> createState() => _PlaceSearchSheetState();
}

class _PlaceSearchSheetState extends State<PlaceSearchSheet> {
  final input = TextEditingController();
  List<Place> results = [];
  bool loading = false;
  String message = '';

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> search() async {
    final query = input.text.trim();
    if (query.isEmpty || loading) return;
    setState(() => loading = true);
    try {
      final found = await searchPlaces(query);
      if (!mounted) return;
      setState(() {
        results = found;
        message = found.isEmpty ? '검색 결과가 없어요. 도로명 주소나 건물 이름으로 다시 찾아 주세요' : '';
      });
    } catch (e) {
      debugPrint('🔍 주소 검색 오류: $e');
      if (!mounted) return;
      setState(() {
        results = [];
        message = '검색하지 못했어요. 인터넷 연결을 확인해 주세요';
      });
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Widget resultList() {
    return ListView.builder(
      itemCount: results.length,
      itemBuilder: (context, i) {
        final place = results[i];
        return ListTile(
          leading: const Icon(Icons.place_outlined),
          title: Text(place.name, style: const TextStyle(fontSize: 15)),
          subtitle: Text(
            place.address,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
          onTap: () => Navigator.pop(context, place),
        );
      },
    );
  }

  // 만들어 둔 제외 구역 목록 (휴지통을 누르면 바로 삭제)
  Widget zoneList() {
    return ValueListenableBuilder(
      valueListenable: LocationService.quietZones,
      builder: (context, zones, _) {
        if (zones.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              '집, 학교처럼 알림을 끄고 싶은 곳을 검색해 주세요',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Color(0xFF5F5F5A)),
            ),
          );
        }
        return ListView(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('내 제외 구역', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            ),
            for (final zone in zones)
              ListTile(
                leading: const Icon(Icons.notifications_off_outlined, color: Colors.green),
                // 주소를 못 찾고 만든 구역은 좌표로 보여줌
                title: Text(
                  zone.name ?? '${zone.lat.toStringAsFixed(5)}, ${zone.lng.toStringAsFixed(5)}',
                  style: const TextStyle(fontSize: 15),
                ),
                subtitle: Text(
                  '반경 ${LocationService.quietRadius.round()}m',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: '삭제',
                  onPressed: () => LocationService.removeQuietZone(zone),
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      // 키보드에 가리지 않게
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.6,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                controller: input,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => search(),
                decoration: InputDecoration(
                  hintText: '주소나 장소 이름',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: search),
                ),
              ),
            ),
            if (loading) const LinearProgressIndicator(),
            if (message.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(message, style: const TextStyle(fontSize: 13, color: Color(0xFF5F5F5A))),
              ),
            Expanded(child: results.isEmpty ? zoneList() : resultList()),
          ],
        ),
      ),
    );
  }
}
