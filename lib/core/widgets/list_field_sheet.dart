import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../locale/oq_text.dart';

class ListFieldChoice {
  static Future<Set<String>> read(String pref, Set<String> defaults) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(pref);
    if (saved == null) return defaults;
    return saved.toSet();
  }

  static Future<void> write(String pref, Set<String> keys) async {
    final prefs = await SharedPreferences.getInstance();
    final ordered = keys.toList()..sort();
    await prefs.setStringList(pref, ordered);
  }

  static Future<Set<String>?> show(
    BuildContext context, {
    required List<(String, String)> columns,
    required Set<String> selected,
  }) {
    final draft = Set<String>.from(selected);
    return showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheet) {
            final height = MediaQuery.sizeOf(context).height * 0.72;
            return SafeArea(
              child: SizedBox(
                height: height,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              tr('List fields'),
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Color(0xFF20201E)),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(sheetContext),
                            icon: const Icon(Icons.close, size: 20, color: Color(0xFF20201E)),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          tr('Tick the fields to show on each card.'),
                          style: const TextStyle(fontSize: 11, color: Color(0xFF6D6B66)),
                        ),
                      ),
                    ),
                    Expanded(
                      child: columns.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  tr('Open the list once so its fields can be shown here.'),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 13, color: Color(0xFF6D6B66)),
                                ),
                              ),
                            )
                          : ListView(
                              children: [
                                for (final column in columns)
                                  CheckboxListTile(
                                    value: draft.contains(column.$1),
                                    dense: true,
                                    activeColor: const Color(0xFF85652C),
                                    controlAffinity: ListTileControlAffinity.leading,
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                                    title: Text(tr(column.$2), style: const TextStyle(fontSize: 13, color: Color(0xFF20201E))),
                                    onChanged: (on) {
                                      setSheet(() {
                                        if (on == true) {
                                          draft.add(column.$1);
                                        } else {
                                          draft.remove(column.$1);
                                        }
                                      });
                                    },
                                  ),
                              ],
                            ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                      child: FilledButton(
                        onPressed: () => Navigator.pop(sheetContext, Set<String>.from(draft)),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF20201E),
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(tr('Show selected')),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class ListFieldBits extends StatelessWidget {
  const ListFieldBits({super.key, required this.fields});

  final List<(String, String)> fields;

  @override
  Widget build(BuildContext context) {
    if (fields.isEmpty) return const SizedBox.shrink();
    final maxWidth = MediaQuery.sizeOf(context).width - 70;
    return Padding(
      padding: const EdgeInsets.only(top: 4, right: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: 14,
          runSpacing: 8,
          children: [
            for (final field in fields)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tr(field.$1),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 9, color: Color(0xFF6D6B66)),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      field.$2.isEmpty ? '—' : field.$2,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF20201E)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
