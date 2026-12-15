class RemoteConfigPolicy {
  RemoteConfigPolicy._();

  static const bool productionApproved = false;

  static const Map<String, Object> defaults = {
    'announcement_enabled': false,
    'announcement_title': '',
    'announcement_message': '',
    'update_notice_enabled': false,
    'update_notice_message': '',
  };

  static bool isAllowedKey(String key) {
    return defaults.containsKey(key);
  }

  static bool allowsFetch({
    required bool productionApproved,
    required bool privacyResolved,
    required bool sessionReady,
    required bool internalUser,
  }) {
    return productionApproved &&
        privacyResolved &&
        sessionReady &&
        !internalUser;
  }

  static String sanitizeText(String value) {
    final text = value.trim();

    if (text.length > 500) {
      return text.substring(0, 500);
    }

    return text;
  }
}
