class AppPreferences {
  const AppPreferences({
    required this.enablePos,
    this.localWifiMode = false,
    this.language = 'en',
    this.sheetUrl = '',
    this.notifications = true,
    this.reusableTags = false,
    this.autoSync = false,
    this.autoSyncMinutes = 30,
    this.stockTransferUrl = '',
    this.backupEmail = '',
    this.locationEnabled = false,
    this.radarEnabled = false,
  });

  final bool enablePos;

  /// On: Scan to Desktop serves the list on this device. Off: save goes online.
  final bool localWifiMode;

  /// en, hi, or ar. Used by Scan to Desktop, Reports, and Data tools.
  final String language;

  final String sheetUrl;
  final bool notifications;
  final bool reusableTags;
  final bool autoSync;
  final int autoSyncMinutes;
  final String stockTransferUrl;
  final String backupEmail;
  final bool locationEnabled;
  final bool radarEnabled;

  static const empty = AppPreferences(enablePos: false);

  AppPreferences copyWith({
    bool? enablePos,
    bool? localWifiMode,
    String? language,
    String? sheetUrl,
    bool? notifications,
    bool? reusableTags,
    bool? autoSync,
    int? autoSyncMinutes,
    String? stockTransferUrl,
    String? backupEmail,
    bool? locationEnabled,
    bool? radarEnabled,
  }) {
    return AppPreferences(
      enablePos: enablePos ?? this.enablePos,
      localWifiMode: localWifiMode ?? this.localWifiMode,
      language: language ?? this.language,
      sheetUrl: sheetUrl ?? this.sheetUrl,
      notifications: notifications ?? this.notifications,
      reusableTags: reusableTags ?? this.reusableTags,
      autoSync: autoSync ?? this.autoSync,
      autoSyncMinutes: autoSyncMinutes ?? this.autoSyncMinutes,
      stockTransferUrl: stockTransferUrl ?? this.stockTransferUrl,
      backupEmail: backupEmail ?? this.backupEmail,
      locationEnabled: locationEnabled ?? this.locationEnabled,
      radarEnabled: radarEnabled ?? this.radarEnabled,
    );
  }
}
