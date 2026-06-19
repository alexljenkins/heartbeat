/// Single source of truth for model IDs, voices, and the objectives an alarm can carry.
/// Model IDs move — change them here, nowhere else.
library;

/// Gemini Live native-audio model. Preview IDs rotate; keep this current.
const String kGeminiLiveModel = 'gemini-2.5-flash-native-audio-preview-12-2025';

/// Text model for off-call work (transcript summaries, memory folding).
const String kGeminiTextModel = 'gemini-2.5-flash';

/// Bidi-streaming endpoint (key appended at connect time).
const String kGeminiLiveWsBase =
    'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent';

/// Prebuilt voice names offered by the Live API.
const List<String> kGeminiVoices = [
  'Aoede',
  'Charon',
  'Fenrir',
  'Kore',
  'Puck',
  'Zephyr',
];

const String kDefaultVoice = 'Aoede';

/// Mic capture / playback formats the Live API expects.
const int kInputSampleRate = 16000; // PCM16 up
const int kOutputSampleRate = 24000; // PCM16 down

/// End-of-turn silence window (ms) before the server commits the user's turn.
/// Server default ~800ms. 600ms trims dead air while leaving room for thoughtful
/// mid-sentence pauses. Floor ~500ms (below that the Live API fragments audio).
const int kVadSilenceMs = 600;
/// Lead-in audio (ms) kept before detected speech so the first syllable isn't clipped.
const int kVadPrefixMs = 300;
/// Sliding-window context-compression target (tokens) for long live sessions.
const int kContextTargetTokens = 8000;

/// What a given alarm's call is for. Drives the system prompt, opening line, and
/// enabled function-tools (wired in M4). Stored on an alarm as a list of [key]s.
///
/// Taxonomy per Alex's 2026-06-18 refinement (supersedes PLAN.md's 4 objectives):
/// morning goal-setting -> evening reflection, plus a Monday weekly review.
/// Granular task-ticking was intentionally dropped (it implies calendar lookups).
enum Objective {
  morningGoals('morning_goals', 'Set goals for the day'),
  eveningReflect('evening_reflect', 'Reflect on the day'),
  weeklyReview('weekly_review', 'Weekly review');

  const Objective(this.key, this.label);

  final String key;
  final String label;

  static Objective? byKey(String key) {
    for (final o in Objective.values) {
      if (o.key == key) return o;
    }
    return null;
  }

  /// Parse a stored comma-separated objective list into objects (skips unknown).
  static List<Objective> parseList(String csv) {
    if (csv.trim().isEmpty) return const [];
    return csv
        .split(',')
        .map((k) => byKey(k.trim()))
        .whereType<Objective>()
        .toList();
  }

  static String encodeList(List<Objective> objectives) =>
      objectives.map((o) => o.key).join(',');
}
