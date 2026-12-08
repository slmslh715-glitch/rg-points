/// إعدادات التحكم عن بعد: وثيقة app_config/main في Firestore.
class AppConfig {
  final bool enabled;
  final String disabledMessage;
  final int minVersion;
  final int latestVersion;
  final String apkUrl;
  final String updateNotes;
  final String syncMode; // instant | periodic | open | manual
  final int syncIntervalMin;
  final bool allowMemberRefresh;

  const AppConfig({
    required this.enabled,
    required this.disabledMessage,
    required this.minVersion,
    required this.latestVersion,
    required this.apkUrl,
    required this.updateNotes,
    required this.syncMode,
    required this.syncIntervalMin,
    required this.allowMemberRefresh,
  });

  static const defaults = AppConfig(
    enabled: true,
    disabledMessage: '',
    minVersion: 0,
    latestVersion: 0,
    apkUrl: '',
    updateNotes: '',
    syncMode: 'instant',
    syncIntervalMin: 60,
    allowMemberRefresh: true,
  );

  factory AppConfig.fromMap(Map<String, dynamic>? m) {
    if (m == null) return defaults;
    int i(String k, int d) => (m[k] as num?)?.toInt() ?? d;
    String s(String k, String d) => (m[k] as String?) ?? d;
    final mode = s('syncMode', 'instant');
    return AppConfig(
      enabled: (m['enabled'] as bool?) ?? true,
      disabledMessage: s('disabledMessage', ''),
      minVersion: i('minVersionCode', 0),
      latestVersion: i('latestVersionCode', 0),
      apkUrl: s('apkUrl', ''),
      updateNotes: s('updateNotes', ''),
      syncMode: const ['instant', 'periodic', 'open', 'manual'].contains(mode)
          ? mode
          : 'instant',
      syncIntervalMin: i('syncIntervalMin', 60).clamp(1, 10080),
      allowMemberRefresh: (m['allowMemberRefresh'] as bool?) ?? true,
    );
  }
}
