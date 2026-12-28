package com.dexterous.flutterlocalnotifications;

/** Pure decisions for QDone's optional post-delivery refill hook. */
public final class QDoneRefillPolicy {
  public static final String PREFERENCES = "qdone.notification_refill.v1";
  public static final String NEXT_GAP_KEY = "next_gap_epoch_ms";
  public static final String ACTION = "com.volkoweb.qdone.action.REMINDER_FIRED";
  private static final String PAYLOAD_PREFIX = "qdone:v2:";
  // Mirror the app's fixed 48-slot cap; reserve one quarter before a refill
  // if the next gap is not imminent. No Android-wide alarm limit is inferred.
  private static final int LOW_WATERMARK = 36;
  private static final long URGENT_WINDOW_MS = 15 * 60 * 1000L;
  private QDoneRefillPolicy() {}

  public static boolean ownsOneShot(String channelId, String payload, boolean repeats) {
    if (repeats || !"qdone_tasks_v2".equals(channelId)
        || payload == null || !payload.startsWith(PAYLOAD_PREFIX)
        || payload.length() > 8192) return false;
    // Imports may contain non-ASCII and colon-delimited stable IDs. Do not
    // parse or forward the ID here; verify the prefix and final fingerprint.
    int separator = payload.lastIndexOf(':');
    int digits = payload.length() - separator - 1;
    if (separator <= PAYLOAD_PREFIX.length() || digits < 1 || digits > 12) return false;
    for (int i = separator + 1; i < payload.length(); i++) {
      char c = payload.charAt(i);
      if (c < '0' || c > '9') return false;
    }
    return true;
  }

  /**
   * Unknown hint (upgrade/interrupted save) is conservative. Zero means no
   * known omitted candidate. A far gap and ample installed alarms can wait for
   * periodic repair. An imminent omission overrides even a high pending count:
   * independent near-term alarms may occupy almost all reserved slots.
   */
  public static boolean shouldRequest(long nextGapMillis, long nowMillis, int remaining) {
    if (nextGapMillis == 0) return false;
    if (nextGapMillis < 0 || remaining < 0) return true;
    return remaining <= LOW_WATERMARK || nextGapMillis <= nowMillis
        || nextGapMillis - nowMillis <= URGENT_WINDOW_MS;
  }
}
