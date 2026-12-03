import 'dart:convert';

import 'package:flutter/services.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/session/app_session.dart';
import '../../delivery/data/page_layout.dart';

const sampleLayoutAsset = 'assets/samples/mob_sample.json';

class SampleScreenLayout {
  const SampleScreenLayout({required this.title, required this.controls});

  final String title;
  final List<PageControl> controls;
}

/// Server `mob_sample_out` / `mob_sample_in` when that page has the sample controls.
/// A partial permissions payload falls back to the bundled file.
Future<SampleScreenLayout> loadSampleLayout({required bool incoming}) async {
  final pageName = incoming ? AppConstants.sampleInPageName : AppConstants.sampleOutPageName;
  if (AppSession.clientCode.isNotEmpty && AppSession.userId.isNotEmpty) {
    try {
      final live = await PageLayoutApi().load(pageName: pageName);
      if (live.isNotEmpty && _isSampleLayout(live.first.controls, incoming: incoming)) {
        return SampleScreenLayout(
          title: live.first.displayName,
          controls: live.first.controls,
        );
      }
    } catch (_) {}
  }
  final raw = await rootBundle.loadString(sampleLayoutAsset);
  final modules = pageModulesFrom(jsonDecode(raw), pageName: pageName);
  if (modules.isEmpty) return const SampleScreenLayout(title: '', controls: []);
  return SampleScreenLayout(title: modules.first.displayName, controls: modules.first.controls);
}

bool _isSampleLayout(List<PageControl> controls, {required bool incoming}) {
  final headKey = incoming ? 'SampleOutNo' : 'customerName';
  var head = false;
  var save = false;
  for (final control in controls) {
    if (control.key == headKey && control.place == 'top') head = true;
    if (control.key == 'save' && control.place == 'button') save = true;
  }
  return head && save;
}

List<PageControl> sampleControlsIn(List<PageControl> controls, String place) {
  final rows = [for (final control in controls) if (control.place == place) control];
  rows.sort((a, b) => a.priority.compareTo(b.priority));
  return rows;
}
