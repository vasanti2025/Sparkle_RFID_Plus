import 'package:flutter/material.dart';

import '../../../core/locale/feature_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../domain/location_item.dart';
import '../location_sync_runner.dart';
import '../location_sync_service.dart';
import '../maps_helper.dart';

class LocationListPage extends StatefulWidget {
  const LocationListPage({super.key});

  @override
  State<LocationListPage> createState() => _LocationListPageState();
}

class _LocationListPageState extends State<LocationListPage> {
  DateTime? _selectedDate;
  List<LocationItem> _locations = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await LocationSyncRunner.fetchFromServer();
    if (!mounted) return;
    setState(() {
      _locations = rows;
      _loading = false;
    });
  }

  Future<void> _refresh() async {
    final result = await LocationSyncService.syncNow();
    final rows = await LocationSyncRunner.fetchFromServer();
    if (!mounted) return;
    setState(() => _locations = rows);
    final error = result.error;
    if (error != null && error.isNotEmpty && error != 'Sync already running' && error != 'Location sync disabled') {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  String _dateLabel(String? raw) {
    final parsed = _parse(raw);
    if (parsed == null) return (raw == null || raw.isEmpty) ? '-' : raw;
    final day = parsed.day.toString().padLeft(2, '0');
    final month = parsed.month.toString().padLeft(2, '0');
    return '$day/$month/${parsed.year}';
  }

  DateTime? _parse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final normalized = raw.length >= 19 ? raw.substring(0, 19) : raw;
    return DateTime.tryParse(normalized);
  }

  bool _sameDay(String? createdOn, DateTime selected) {
    final parsed = _parse(createdOn);
    if (parsed == null) return false;
    return parsed.year == selected.year && parsed.month == selected.month && parsed.day == selected.day;
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null && mounted) setState(() => _selectedDate = picked);
  }

  List<LocationItem> _routePoints() {
    final selected = _selectedDate;
    final source = selected == null
        ? _locations
        : _locations.where((item) => _sameDay(item.createdOn, selected)).toList();
    final points = [...source]..sort((a, b) => (a.createdOn ?? '').compareTo(b.createdOn ?? ''));
    return points;
  }

  Future<void> _openRoute() async {
    final points = _routePoints();
    if (points.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tx('routeNeedsPoints', 'At least two locations are needed to draw the route.'))),
      );
      return;
    }
    await MapsHelper.openDayRoute(points);
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selectedDate;
    final dateText = selected == null
        ? tx('selectDate', 'Select date')
        : _dateLabel(selected.toIso8601String());
    return Directionality(
      textDirection: featureDirection,
      child: Scaffold(
        backgroundColor: AppColors.white,
        appBar: AppBar(
          backgroundColor: AppColors.charcoal,
          foregroundColor: AppColors.white,
          title: Text(tx('locationList', 'Location list')),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _pickDate,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.charcoal,
                        side: const BorderSide(color: AppColors.cardBorder),
                      ),
                      child: Text(dateText, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: tx('route', 'Route'),
                    onPressed: _locations.isEmpty ? null : _openRoute,
                    icon: const Icon(Icons.navigation, color: AppColors.goldText),
                  ),
                ],
              ),
            ),
            Container(
              color: AppColors.charcoal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Expanded(flex: 1, child: Text(tx('sr', 'Sr'), style: _headerStyle())),
                  Expanded(flex: 2, child: Text(tx('date', 'Date'), style: _headerStyle())),
                  Expanded(flex: 2, child: Text(tx('userId', 'User'), style: _headerStyle(), textAlign: TextAlign.center)),
                  Expanded(flex: 3, child: Text(tx('address', 'Address'), style: _headerStyle())),
                  const SizedBox(width: 36),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.charcoal,
                onRefresh: _refresh,
                child: _loading && _locations.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          SizedBox(height: 160),
                          Center(child: CircularProgressIndicator(color: AppColors.charcoal)),
                        ],
                      )
                    : _locations.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              SizedBox(height: MediaQuery.sizeOf(context).height * 0.25),
                              Center(
                                child: Text(
                                  tx('noLocationsFound', 'No locations found'),
                                  style: const TextStyle(fontSize: 14, color: AppColors.muted),
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(),
                            itemCount: _locations.length,
                            separatorBuilder: (_, _) => const Divider(height: 1, color: AppColors.fieldBorder),
                            itemBuilder: (context, index) {
                              final item = _locations[index];
                              final dateLabel = _dateLabel(item.createdOn);
                              return Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                child: Row(
                                  children: [
                                    Expanded(flex: 1, child: Text('${index + 1}', style: _cellStyle())),
                                    Expanded(flex: 2, child: Text(dateLabel, style: _cellStyle())),
                                    Expanded(
                                      flex: 2,
                                      child: Text('${item.userId ?? '-'}', style: _cellStyle(), textAlign: TextAlign.center),
                                    ),
                                    Expanded(
                                      flex: 3,
                                      child: Text(
                                        item.address ?? '-',
                                        style: _cellStyle(),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    IconButton(
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                                      tooltip: tx('route', 'Route'),
                                      icon: const Icon(Icons.location_on, color: AppColors.error, size: 22),
                                      onPressed: () => _openDayOf(item),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openDayOf(LocationItem item) async {
    final day = _parse(item.createdOn);
    final points = day == null
        ? <LocationItem>[item]
        : ([..._locations.where((row) => _sameDay(row.createdOn, day))]
          ..sort((a, b) => (a.createdOn ?? '').compareTo(b.createdOn ?? '')));
    if (points.length < 2) {
      await MapsHelper.openSinglePoint(
        latitude: item.latitude,
        longitude: item.longitude,
        label: '${_dateLabel(item.createdOn)} - ${item.address ?? ''}',
      );
      return;
    }
    await MapsHelper.openDayRoute(points);
  }

  TextStyle _headerStyle() => const TextStyle(color: AppColors.white, fontWeight: FontWeight.w700, fontSize: 11, height: 1.1);

  TextStyle _cellStyle() => const TextStyle(fontSize: 11, height: 1.15, color: AppColors.charcoal);
}
