
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'models.dart';
import 'pages_transactions.dart';
import 'state.dart';
import 'voice_parse.dart';
import 'widgets.dart';

/// API voice entry (v1.0.17): records audio natively, sends it to a
/// user-configured AI API (Gemini or any OpenAI-compatible endpoint),
/// and opens the confirm screen. Old on-device speech recognition is
/// gone entirely. Never auto-saves.
const bool voiceEnabled = true;
const _recChannel = MethodChannel('com.shawon.xpense/voice');


/// One API profile (v1.0.20). Profiles are tried in list order;
/// quota/auth/server/network failures auto-switch to the next.
class VoiceApiProfile {
  String id, name, provider, apiKey, baseUrl, model;
  VoiceApiProfile({required this.id, required this.name, required this.provider,
      this.apiKey = '', required this.baseUrl, required this.model});
  bool get ready => apiKey.trim().isNotEmpty;
  String get providerLabel => voiceProviderPresets[provider]?.label ?? provider;
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'provider': provider,
      'apiKey': apiKey, 'baseUrl': baseUrl, 'model': model};
  factory VoiceApiProfile.fromJson(Map<String, dynamic> j) => VoiceApiProfile(
      id: (j['id'] ?? '').toString(), name: (j['name'] ?? 'API').toString(),
      provider: (j['provider'] ?? 'custom').toString(),
      apiKey: (j['apiKey'] ?? '').toString(),
      baseUrl: (j['baseUrl'] ?? '').toString(),
      model: (j['model'] ?? '').toString());
}

class VoiceProviderPreset {
  final String label, baseUrl, model, note;
  const VoiceProviderPreset(this.label, this.baseUrl, this.model, this.note);
}

const voiceProviderPresets = <String, VoiceProviderPreset>{
  'gemini': VoiceProviderPreset('Gemini',
      'https://generativelanguage.googleapis.com/v1beta', 'gemini-3.5-flash-lite',
      'Audio built in. Best for Bangla.'),
  'openai': VoiceProviderPreset('OpenAI', 'https://api.openai.com/v1',
      'gpt-4o-mini', 'Whisper transcription + chat parse. Paid.'),
  'grok': VoiceProviderPreset('Grok / xAI', 'https://api.x.ai/v1',
      'grok-4-fast', 'Tries transcription endpoint; if audio is unsupported it auto-switches.'),
  'openrouter': VoiceProviderPreset('OpenRouter',
      'https://openrouter.ai/api/v1', 'google/gemini-2.5-flash',
      'Pick an audio-capable model; audio goes with the chat request.'),
  'custom': VoiceProviderPreset('Custom (OpenAI-compatible)', '',
      '', 'Any OpenAI-compatible base URL, e.g. Clever Creator or a proxy.'),
};

VoiceApiProfile newVoiceProfile(String provider) {
  final preset = voiceProviderPresets[provider]!;
  return VoiceApiProfile(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: preset.label, provider: provider,
      baseUrl: preset.baseUrl, model: preset.model);
}

/// Repairs a saved profile in place (v1.0.21). Shawon's migrated Gemini
/// profile had base "...googleapis.com" (no /v1beta) and model
/// "v1beta, v1", so every request 404'd. Normalizing on load, on save,
/// and before each request makes that class of typo self-healing.
/// v1.0.22: gemini-2.5-flash is closed for new users (Google error on
/// Shawon's phone, Dec 15); saved profiles still on it migrate to
/// gemini-3.5-flash-lite, which he verified working on-device.
VoiceApiProfile normalizeVoiceProfile(VoiceApiProfile p) {
  p.baseUrl = p.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
  p.model = p.model.trim();
  if (p.provider == 'gemini') {
    if (p.baseUrl.isEmpty) {
      p.baseUrl = voiceProviderPresets['gemini']!.baseUrl;
    } else if (p.baseUrl.endsWith('/v1')) {
      p.baseUrl = '${p.baseUrl.substring(0, p.baseUrl.length - 3)}/v1beta';
    } else if (!p.baseUrl.endsWith('/v1beta')) {
      p.baseUrl = '${p.baseUrl}/v1beta';
    }
    var m = p.model;
    if (m.startsWith('models/')) m = m.substring(7);
    final invalid = m.isEmpty || m.contains(',') || m.contains(' ') ||
        m == 'v1' || m == 'v1beta' || !m.startsWith('gemini-') ||
        m == 'gemini-2.5-flash';
    p.model = invalid ? 'gemini-3.5-flash-lite' : m;
  }
  return p;
}

/// Exact Gemini endpoint, e.g.
/// https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent?key=...
Uri geminiGenerateContentUri(VoiceApiProfile cfg) {
  normalizeVoiceProfile(cfg);
  return Uri.parse('${cfg.baseUrl}/models/${cfg.model}:generateContent')
      .replace(queryParameters: {
        if (cfg.apiKey.trim().isNotEmpty) 'key': cfg.apiKey.trim(),
      });
}

/// Human-readable API error: prefer the server's error.message, never
/// show a bare "404:" with nothing after it.
String apiErrorMessage(int status, String body) {
  var detail = body.trim();
  try {
    final j = jsonDecode(detail);
    if (j is Map) {
      final err = j['error'];
      if (err is Map && (err['message'] ?? '').toString().trim().isNotEmpty) {
        detail = err['message'].toString().trim();
      } else if ((j['message'] ?? '').toString().trim().isNotEmpty) {
        detail = j['message'].toString().trim();
      }
    }
  } catch (_) {}
  if (detail.isEmpty) {
    detail = 'empty response from server (check model name and base URL)';
  }
  if (detail.length > 300) detail = detail.substring(0, 300);
  return 'API error $status: $detail';
}

/// Loads profiles; migrates the v1.0.17-19 single config to profile 1.
List<VoiceApiProfile> loadVoiceProfiles(AppState s) {
  final p = s.prefs;
  final raw = p?.getString('voice_api_profiles');
  if (raw != null && raw.isNotEmpty) {
    try {
      final list = jsonDecode(raw) as List;
      final out = [for (final e in list)
        if (e is Map) VoiceApiProfile.fromJson(Map<String, dynamic>.from(e))];
      if (out.isNotEmpty) {
        final before = jsonEncode([for (final e in out) e.toJson()]);
        for (final e in out) { normalizeVoiceProfile(e); }
        if (jsonEncode([for (final e in out) e.toJson()]) != before) {
          // Persist the repair silently: load can run during build, so
          // no notifyListeners here.
          p?.setString('voice_api_profiles',
              jsonEncode([for (final e in out) e.toJson()]));
        }
        return out;
      }
    } catch (_) {}
  }
  final oldKey = p?.getString('voice_api_key') ?? '';
  final oldProvider = p?.getString('voice_api_provider');
  if (oldKey.isNotEmpty || oldProvider != null) {
    final provider = oldProvider == 'openai' ? 'openai' : 'gemini';
    final prof = newVoiceProfile(provider)
      ..apiKey = oldKey
      ..baseUrl = p?.getString('voice_api_base') ?? newVoiceProfile(provider).baseUrl
      ..model = p?.getString('voice_api_model') ?? newVoiceProfile(provider).model;
    normalizeVoiceProfile(prof);
    saveVoiceProfiles(s, [prof]);
    return [prof];
  }
  return [newVoiceProfile('gemini')];
}

Future<void> saveVoiceProfiles(AppState s, List<VoiceApiProfile> profiles) async {
  await s.prefs?.setString('voice_api_profiles',
      jsonEncode([for (final e in profiles) e.toJson()]));
  s.refresh();
}

bool voiceApiReady(AppState s) => loadVoiceProfiles(s).any((e) => e.ready);

String voiceProfilesSummary(AppState s) {
  final ready = loadVoiceProfiles(s).where((e) => e.ready).toList();
  if (ready.isEmpty) return 'Add API keys for AI voice entry';
  if (ready.length == 1) return '${ready.first.name} · ${ready.first.model}';
  return '${ready.length} APIs · auto-switch · ${ready.map((e) => e.name).join(' → ')}';
}

class VoiceApiException implements Exception {
  final int? status;
  final String message;
  VoiceApiException(this.message, [this.status]);
  @override String toString() => message;
}

/// Failures worth switching profile for: quota, auth, server, network.
bool isFailoverError(Object e) {
  if (e is VoiceApiException) {
    final st = e.status;
    if (st == 401 || st == 403 || st == 404 || st == 408 || st == 429 ||
        (st != null && st >= 500)) return true;
  }
  final m = e.toString().toLowerCase();
  return m.contains('429') || m.contains('quota') || m.contains('rate limit') ||
      m.contains('401') || m.contains('403') || m.contains('socket') ||
      m.contains('timeout') || m.contains('timed out') ||
      m.contains('connection') || m.contains('network') ||
      m.contains('api error 5') || m.contains('transcription error') ||
      m.contains('not json') || m.contains('unsupported') ||
      m.contains('audio');
}

typedef VoiceAttempt = Future<List<VoiceParse>> Function(VoiceApiProfile profile);

/// Tries ready profiles in order. [onStatus] reports switching so the
/// UI can show which API is being used. Only fails when all fail.
Future<(List<VoiceParse>, VoiceApiProfile)> transcribeWithFailover(
    List<VoiceApiProfile> profiles, VoiceAttempt attempt,
    {void Function(String)? onStatus}) async {
  final ready = profiles.where((e) => e.ready).toList();
  if (ready.isEmpty) {
    throw VoiceApiException('No API key set. Add one in Settings > Voice API.');
  }
  final errors = <String>[];
  for (int i = 0; i < ready.length; i++) {
    final prof = ready[i];
    onStatus?.call(i == 0
        ? 'Asking ${prof.name}…'
        : 'Switching to ${prof.name}…');
    try {
      final r = await attempt(prof);
      if (r.isNotEmpty) return (r, prof);
      errors.add('${prof.name}: empty reply');
    } catch (e) {
      errors.add('${prof.name}: $e');
      if (!isFailoverError(e) && i == ready.length - 1) break;
      if (!isFailoverError(e)) {
        // Still try the next profile: a different provider may accept it.
        continue;
      }
    }
  }
  throw VoiceApiException(
      'All ${ready.length} API${ready.length == 1 ? '' : 's'} failed.\n${errors.join('\n')}');
}

String _prompt(AppState s) {
  final now = DateTime.now().toUtc().add(const Duration(hours: 6));
  final iso = now.toIso8601String().substring(0, 16);
  return 'You convert a spoken expense/income note (Bangla, English, or mixed) '
    'into JSON. Current date/time in Asia/Dhaka: $iso. '
    'The speaker may mention MULTIPLE separate transactions in one note; '
    'return one entry per transaction, never merge them. '
    'Reply with ONLY this JSON object, no markdown: '
    '{"transcript":"what was said, in English","entries":[{'
    '"description":"short title in English","amount":number or null,'
    '"type":"expense" or "income",'
    '"category":"exact name from list or null",'
    '"account":"exact name from list or null",'
    '"datetime":"ISO 8601 local datetime or null"}]}. '
    'Resolve spoken dates/times against the current date/time: '
    'ajke/today, gotokal/yesterday, agamikal/tomorrow, shokale=morning, '
    'dupure=midday, bikale=afternoon/evening, rate=night, '
    '"shokale 10 tay"=today 10:00, "gotokal rate"=yesterday night. '
    'If no date/time is spoken, datetime is null. '
    'Expense categories: ${s.categories.where((c) => c.type == 'expense').map((c) => c.name).join(', ')}. '
    'Income categories: ${s.categories.where((c) => c.type == 'income').map((c) => c.name).join(', ')}. '
    'Accounts: ${s.accounts.map((a) => a.name).join(', ')}. '
    'Amounts may be spoken in Bangla words (ponchash=50, eksho=100, hajar=1000, lakh=100000). '
    'Default type expense. Description is just the item, e.g. Rickshaw, Biryani, Tea. '
    'Money received from someone (e.g. mother sent 1000) is income.';
}

VoiceParse _toParse(Map<String, dynamic> j, AppState s, [String? transcriptIn]) {
  final transcript = transcriptIn ?? (j['transcript'] ?? '').toString();
  // Fallback parser fills anything the model missed.
  final fb = parseVoice(transcript,
      categories: [for (final c in s.categories) VoiceCategory(c.name, c.type)],
      accounts: [for (final a in s.accounts) a.name]);
  final amt = j['amount'];
  return VoiceParse(
    raw: transcript.isEmpty ? 'Voice entry' : transcript,
    amount: amt is num ? amt.toDouble() : fb.amount,
    type: j['type'] == 'income' ? 'income' : (j['type'] == 'expense' ? 'expense' : fb.type),
    categoryName: (j['category'] as String?) ?? fb.categoryName,
    accountName: (j['account'] as String?) ?? fb.accountName,
    description: ((j['description'] as String?)?.trim().isNotEmpty ?? false)
        ? (j['description'] as String).trim() : fb.description,
    dateTime: DateTime.tryParse((j['datetime'] ?? '').toString()) ??
        parseRelativeDateTime(transcript),
  );
}

List<VoiceParse> voiceParsesFromJson(Map<String, dynamic> j, AppState s) {
  final transcript = (j['transcript'] ?? '').toString();
  final entries = j['entries'];
  if (entries is List && entries.isNotEmpty) {
    return [for (final e in entries)
      if (e is Map) _toParse(Map<String, dynamic>.from(e), s, transcript)];
  }
  return [_toParse(j, s, transcript)];
}

Map<String, dynamic> _extractJson(String text) {
  final start = text.indexOf('{');
  final end = text.lastIndexOf('}');
  if (start < 0 || end <= start) throw 'AI reply was not JSON: $text';
  return jsonDecode(text.substring(start, end + 1)) as Map<String, dynamic>;
}

Future<String> _postJson(Uri uri, Map<String, String> headers, Object body) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final req = await client.postUrl(uri);
    headers.forEach(req.headers.set);
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode(body));
    final resp = await req.close().timeout(const Duration(seconds: 60));
    final text = await resp.transform(utf8.decoder).join();
    if (resp.statusCode >= 300) {
      throw VoiceApiException(apiErrorMessage(resp.statusCode, text), resp.statusCode);
    }
    return text;
  } finally {
    client.close();
  }
}


Future<List<VoiceParse>> transcribeWithProfile(
    AppState s, File audio, VoiceApiProfile cfg) async {
  final bytes = await audio.readAsBytes();
  normalizeVoiceProfile(cfg);
  final base = cfg.baseUrl;
  if (cfg.provider == 'gemini') {
    final text = await _postJson(
      geminiGenerateContentUri(cfg),
      {'x-goog-api-key': cfg.apiKey},
      {'contents': [{'parts': [
        {'text': _prompt(s)},
        {'inline_data': {'mime_type': 'audio/mp4', 'data': base64Encode(bytes)}},
      ]}], 'generationConfig': {'responseMimeType': 'application/json'}},
    );
    final j = jsonDecode(text) as Map<String, dynamic>;
    final parts = (((j['candidates'] as List).first as Map)['content'] as Map)['parts'] as List;
    return voiceParsesFromJson(_extractJson((parts.first as Map)['text'].toString()), s);
  }
  if (cfg.provider == 'openrouter') {
    // Audio goes inline with chat; needs an audio-capable model.
    final text = await _postJson(
      Uri.parse('$base/chat/completions'),
      {'Authorization': 'Bearer ${cfg.apiKey}'},
      {'model': cfg.model, 'messages': [
        {'role': 'user', 'content': [
          {'type': 'text', 'text': _prompt(s)},
          {'type': 'input_audio', 'input_audio': {
            'data': base64Encode(bytes), 'format': 'm4a'}},
        ]},
      ]},
    );
    final j = jsonDecode(text) as Map<String, dynamic>;
    final content = (((j['choices'] as List).first as Map)['message'] as Map)['content'].toString();
    return voiceParsesFromJson(_extractJson(content), s);
  }
  // OpenAI / Grok / custom: transcription endpoint, then chat parse.
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  String transcript;
  try {
    final boundary = 'xpense${DateTime.now().microsecondsSinceEpoch}';
    final req = await client.postUrl(Uri.parse('$base/audio/transcriptions'));
    req.headers.set('Authorization', 'Bearer ${cfg.apiKey}');
    req.headers.contentType =
        ContentType('multipart', 'form-data', parameters: {'boundary': boundary});
    final head = '--$boundary\r\nContent-Disposition: form-data; name="model"\r\n\r\nwhisper-1\r\n'
        '--$boundary\r\nContent-Disposition: form-data; name="file"; filename="voice.m4a"\r\n'
        'Content-Type: audio/mp4\r\n\r\n';
    req.write(head);
    req.add(bytes);
    req.write('\r\n--$boundary--\r\n');
    final resp = await req.close().timeout(const Duration(seconds: 60));
    final text = await resp.transform(utf8.decoder).join();
    if (resp.statusCode >= 300) {
      throw VoiceApiException(
          'Transcription error (audio may be unsupported by ${cfg.name}): '
          '${apiErrorMessage(resp.statusCode, text)}', resp.statusCode);
    }
    transcript = (jsonDecode(text) as Map)['text'].toString();
  } finally {
    client.close();
  }
  final text = await _postJson(
    Uri.parse('$base/chat/completions'),
    {'Authorization': 'Bearer ${cfg.apiKey}'},
    {'model': cfg.model, 'messages': [
      {'role': 'system', 'content': _prompt(s)},
      {'role': 'user', 'content': transcript},
    ], 'response_format': {'type': 'json_object'}},
  );
  final j = jsonDecode(text) as Map<String, dynamic>;
  final content = (((j['choices'] as List).first as Map)['message'] as Map)['content'].toString();
  final parsed = _extractJson(content);
  parsed['transcript'] ??= transcript;
  return voiceParsesFromJson(parsed, s);
}

Future<String> testVoiceProfile(VoiceApiProfile cfg) async {
  if (!cfg.ready) throw 'Enter an API key first.';
  normalizeVoiceProfile(cfg);
  final base = cfg.baseUrl;
  if (cfg.provider == 'gemini') {
    await _postJson(geminiGenerateContentUri(cfg),
        {'x-goog-api-key': cfg.apiKey},
        {'contents': [{'parts': [{'text': 'Reply with OK'}]}]});
  } else {
    await _postJson(Uri.parse('$base/chat/completions'),
        {'Authorization': 'Bearer ${cfg.apiKey}'},
        {'model': cfg.model, 'messages': [{'role': 'user', 'content': 'Reply with OK'}], 'max_tokens': 5});
  }
  return 'Connection OK (${cfg.name} · ${cfg.model})';
}

Future<void> startVoiceEntry(BuildContext context, AppState state) async {
  if (!voiceApiReady(state)) {
    final go = await showDialog<bool>(context: context, builder: (_) => AlertDialog(
      title: const Text('Voice API not set up'),
      content: const Text('Add a Gemini, Grok, OpenRouter or other API key in '
          'Settings > Voice API, then speak Bangla or English and the AI '
          'fills the expense for you.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Later')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Set up')),
      ]));
    if (go == true && context.mounted) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => VoiceApiPage(state)));
    }
    return;
  }
  final parses = await showModalBottomSheet<List<VoiceParse>>(
    context: context, isScrollControlled: true,
    builder: (_) => _RecordSheet(state));
  if (parses != null && parses.isNotEmpty && context.mounted) {
    Navigator.push(context, MaterialPageRoute(
        builder: (_) => parses.length == 1
            ? AddTransactionPage(state, voice: parses.first)
            : VoiceMultiConfirmPage(state, parses)));
  }
}

class _RecordSheet extends StatefulWidget {
  final AppState state;
  const _RecordSheet(this.state);
  @override State<_RecordSheet> createState() => _RecordSheetState();
}

class _RecordSheetState extends State<_RecordSheet> {
  bool recording = false, busy = false;
  String? error;
  String statusText = 'Asking AI…';
  int seconds = 0;
  Timer? timer;
  String? path;

  Future<void> _toggle() async {
    if (busy) return;
    if (!recording) {
      try {
        final dir = await getTemporaryDirectory();
        path = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
        await _recChannel.invokeMethod('start', {'path': path});
        setState(() { recording = true; error = null; seconds = 0; });
        timer = Timer.periodic(const Duration(seconds: 1),
            (_) => setState(() => seconds++));
      } on PlatformException catch (e) {
        setState(() => error = e.message ?? 'Microphone unavailable');
      }
    } else {
      timer?.cancel();
      setState(() { recording = false; busy = true; });
      try {
        await _recChannel.invokeMethod('stop');
        final (parses, used) = await transcribeWithFailover(
            loadVoiceProfiles(widget.state),
            (prof) => transcribeWithProfile(widget.state, File(path!), prof),
            onStatus: (msg) { if (mounted) setState(() => statusText = msg); });
        if (mounted) {
          setState(() => statusText = 'Done via ${used.name}');
          Navigator.pop(context, parses);
        }
      } catch (e) {
        if (mounted) setState(() { busy = false; error = '$e'; });
      }
    }
  }

  @override void dispose() {
    timer?.cancel();
    if (recording) _recChannel.invokeMethod('stop').catchError((_) => null);
    super.dispose();
  }

  @override Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.of(context).padding.bottom),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Text(busy ? statusText : recording ? 'Listening… $seconds s' : 'Tap mic and speak',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
      const SizedBox(height: 8),
      Text('Bangla or English, one or many: "rickshaw 50, biryani 30, cha 20 taka". '
          'You check everything before saving.',
          textAlign: TextAlign.center,
          style: TextStyle(color: xMuted(context), height: 1.4)),
      if (error != null) Padding(padding: const EdgeInsets.only(top: 12),
          child: Text(error!, textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFFFF8A80)))),
      const SizedBox(height: 20),
      SizedBox(width: 84, height: 84, child: FloatingActionButton(
        heroTag: 'recordFab',
        onPressed: busy ? null : _toggle,
        backgroundColor: recording ? const Color(0xFFD32F2F) : XColors.deepBlue,
        foregroundColor: Colors.white,
        shape: const CircleBorder(),
        child: busy
            ? const CircularProgressIndicator(color: Colors.white)
            : Icon(recording ? Icons.stop : Icons.mic, size: 38))),
      const SizedBox(height: 8),
      Text(recording ? 'Tap to stop and send' : 'Tap to record',
          style: TextStyle(color: xMuted(context), fontSize: 13)),
    ]));
}

/// Settings > Voice API (v1.0.20): ordered API profiles with
/// auto-switch when one hits its limit or fails.
class VoiceApiPage extends StatefulWidget {
  final AppState state;
  const VoiceApiPage(this.state, {super.key});
  @override State<VoiceApiPage> createState() => _VoiceApiPageState();
}

class _VoiceApiPageState extends State<VoiceApiPage> {
  late List<VoiceApiProfile> profiles;
  @override void initState() {
    super.initState();
    profiles = loadVoiceProfiles(widget.state);
  }

  Future<void> _persist() => saveVoiceProfiles(widget.state, profiles);

  Future<void> _add() async {
    final provider = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Padding(padding: EdgeInsets.all(18),
            child: Text('Add API profile', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
        for (final e in voiceProviderPresets.entries)
          ListTile(title: Text(e.value.label), subtitle: Text(e.value.note),
              onTap: () => Navigator.pop(context, e.key)),
        const SizedBox(height: 12),
      ])));
    if (provider == null || !mounted) return;
    final prof = newVoiceProfile(provider);
    final saved = await Navigator.push<bool>(context,
        MaterialPageRoute(builder: (_) => _VoiceProfileEditPage(widget.state, prof)));
    if (saved == true) {
      setState(() => profiles = [...profiles, prof]);
      await _persist();
    }
  }

  Future<void> _edit(int i) async {
    final saved = await Navigator.push<bool>(context,
        MaterialPageRoute(builder: (_) => _VoiceProfileEditPage(widget.state, profiles[i])));
    if (saved == true && mounted) {
      setState(() {});
      await _persist();
    }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Voice API')),
    floatingActionButton: FloatingActionButton.extended(
        onPressed: _add, icon: const Icon(Icons.add), label: const Text('Add API')),
    body: ListView(padding: const EdgeInsets.fromLTRB(18, 12, 18, 96), children: [
      const Text('Speak Bangla or English; the AI fills description, amount, '
          'category and account. You always check before saving.\n\n'
          'Profiles are tried top to bottom. If one hits its limit '
          '(quota, rate limit, auth or server error), the app automatically '
          'switches to the next. Keys stay on this phone.',
          style: TextStyle(height: 1.45)),
      const SizedBox(height: 18),
      for (int i = 0; i < profiles.length; i++) ...[
        Card(child: ListTile(
          leading: CircleAvatar(child: Text('${i + 1}')),
          title: Text(profiles[i].name),
          subtitle: Text('${profiles[i].providerLabel} · ${profiles[i].model}'
              '${profiles[i].ready ? '' : ' · no key'}'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(icon: const Icon(Icons.arrow_upward), tooltip: 'Higher priority',
                onPressed: i == 0 ? null : () async {
                  setState(() { final e = profiles.removeAt(i); profiles.insert(i - 1, e); });
                  await _persist();
                }),
            IconButton(icon: const Icon(Icons.arrow_downward), tooltip: 'Lower priority',
                onPressed: i == profiles.length - 1 ? null : () async {
                  setState(() { final e = profiles.removeAt(i); profiles.insert(i + 1, e); });
                  await _persist();
                }),
            IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Delete',
                onPressed: profiles.length == 1 ? null : () async {
                  setState(() => profiles.removeAt(i));
                  await _persist();
                }),
          ]),
          onTap: () => _edit(i),
        )),
        const SizedBox(height: 10),
      ],
      Text('Tip: put a free Gemini key first and Grok/OpenRouter second. '
          'When Gemini quota ends, voice keeps working through the next API.',
          style: TextStyle(height: 1.4, color: xMuted(context))),
    ]));
}

class _VoiceProfileEditPage extends StatefulWidget {
  final AppState state;
  final VoiceApiProfile profile;
  const _VoiceProfileEditPage(this.state, this.profile);
  @override State<_VoiceProfileEditPage> createState() => _EditState();
}

class _EditState extends State<_VoiceProfileEditPage> {
  late String provider;
  late final TextEditingController nameC, keyC, baseC, modelC;
  bool showKey = false, testing = false;
  String? status;

  @override void initState() {
    super.initState();
    final c = normalizeVoiceProfile(widget.profile);
    provider = c.provider;
    nameC = TextEditingController(text: c.name);
    keyC = TextEditingController(text: c.apiKey);
    baseC = TextEditingController(text: c.baseUrl);
    modelC = TextEditingController(text: c.model);
  }

  VoiceApiProfile _collect() => normalizeVoiceProfile(widget.profile
    ..name = nameC.text.trim().isEmpty ? voiceProviderPresets[provider]!.label : nameC.text.trim()
    ..provider = provider
    ..apiKey = keyC.text.trim()
    ..baseUrl = baseC.text.trim()
    ..model = modelC.text.trim());

  void _provider(String v) => setState(() {
        provider = v;
        final preset = voiceProviderPresets[v]!;
        baseC.text = preset.baseUrl;
        modelC.text = preset.model;
        if (nameC.text.trim().isEmpty ||
            voiceProviderPresets.values.any((e) => e.label == nameC.text.trim())) {
          nameC.text = preset.label;
        }
      });

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('API profile')),
    body: ListView(padding: const EdgeInsets.fromLTRB(18, 12, 18, 24), children: [
      DropdownButtonFormField<String>(
        value: provider,
        decoration: const InputDecoration(labelText: 'Provider', border: OutlineInputBorder()),
        items: [for (final e in voiceProviderPresets.entries)
          DropdownMenuItem(value: e.key, child: Text(e.value.label))],
        onChanged: (v) { if (v != null) _provider(v); }),
      const SizedBox(height: 8),
      Text(voiceProviderPresets[provider]!.note,
          style: TextStyle(fontSize: 13, height: 1.4, color: xMuted(context))),
      const SizedBox(height: 16),
      TextField(controller: nameC,
          decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder())),
      const SizedBox(height: 14),
      TextField(controller: keyC, obscureText: !showKey,
          decoration: InputDecoration(labelText: 'API key', border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                  icon: Icon(showKey ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => showKey = !showKey)))),
      const SizedBox(height: 14),
      TextField(controller: baseC,
          decoration: InputDecoration(labelText: 'Base URL', border: const OutlineInputBorder(),
              helperText: provider == 'gemini'
                  ? 'Leave as is. /v1beta is added automatically if missing.'
                  : null)),
      const SizedBox(height: 14),
      TextField(controller: modelC,
          decoration: InputDecoration(labelText: 'Model', border: const OutlineInputBorder(),
              helperText: provider == 'gemini'
                  ? 'Default gemini-3.5-flash-lite. A wrong name is auto-fixed.'
                  : null)),
      if (status != null) Padding(padding: const EdgeInsets.only(top: 14),
          child: Text(status!, style: TextStyle(height: 1.4,
              color: status!.startsWith('Connection OK')
                  ? const Color(0xFF7BD88F) : const Color(0xFFFF8A80)))),
      const SizedBox(height: 20),
      FilledButton(onPressed: () { _collect(); Navigator.pop(context, true); },
          child: const Text('Save')),
      const SizedBox(height: 10),
      OutlinedButton(onPressed: testing ? null : () async {
        setState(() { testing = true; status = null; });
        try {
          final r = await testVoiceProfile(_collect());
          baseC.text = widget.profile.baseUrl;
          modelC.text = widget.profile.model;
          if (mounted) setState(() => status = r);
        } catch (e) {
          if (mounted) setState(() => status = '$e');
        } finally {
          if (mounted) setState(() => testing = false);
        }
      }, child: Text(testing ? 'Testing…' : 'Test connection')),
    ]));
}

/// Multiple voice entries (v1.0.18): each editable/removable, Save all.
class VoiceMultiConfirmPage extends StatefulWidget {
  final AppState state;
  final List<VoiceParse> parses;
  const VoiceMultiConfirmPage(this.state, this.parses, {super.key});
  @override State<VoiceMultiConfirmPage> createState() => _MultiState();
}

class _Draft {
  final descC = TextEditingController();
  final amountC = TextEditingController();
  String type;
  Category? category;
  Account? account;
  DateTime date;
  _Draft(this.type, this.date);
}

class _MultiState extends State<VoiceMultiConfirmPage> {
  final List<_Draft> drafts = [];
  @override void initState() {
    super.initState();
    for (final v in widget.parses) {
      final d = _Draft(v.type, v.dateTime ?? DateTime.now());
      d.descC.text = v.description;
      if (v.amount != null) {
        d.amountC.text = v.amount == v.amount!.roundToDouble()
            ? v.amount!.toInt().toString() : v.amount.toString();
      }
      for (final c in widget.state.categories) {
        if (c.name == v.categoryName && c.type == v.type) d.category = c;
      }
      d.account = widget.state.defaultAccount ??
          (widget.state.accounts.isNotEmpty ? widget.state.accounts.first : null);
      for (final a in widget.state.accounts) {
        if (a.name == v.accountName) d.account = a;
      }
      drafts.add(d);
    }
  }

  void _saveAll() {
    for (final d in drafts) {
      final amt = double.tryParse(d.amountC.text.trim());
      if (amt == null || amt <= 0 || d.account == null || d.category == null) {
        snack(context, 'Check every entry: amount, category and account needed');
        return;
      }
    }
    for (final d in drafts) {
      final t = Transaction()
        ..description = d.descC.text.trim().isEmpty
            ? d.category!.name : d.descC.text.trim()
        ..amount = double.parse(d.amountC.text.trim())
        ..type = d.type
        ..creationDate = d.date;
      widget.state.saveTransaction(t, account: d.account, category: d.category);
    }
    Navigator.pop(context);
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Confirm ${drafts.length} entries')),
    body: ListView(padding: const EdgeInsets.fromLTRB(18, 10, 18, 24), children: [
      Text('Heard: “${widget.parses.first.raw}”\n'
          'Each entry is separate. Edit or remove any, then Save all.',
          style: TextStyle(fontSize: 13.5, height: 1.4, color: xMuted(context))),
      const SizedBox(height: 16),
      for (int i = 0; i < drafts.length; i++) ...[
        Card(child: Padding(padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: SegmentedPill(
                  options: const [('income', 'Income'), ('expense', 'Expense')],
                  selected: drafts[i].type,
                  onChanged: (v) => setState(() {
                        drafts[i].type = v; drafts[i].category = null; }))),
              IconButton(icon: const Icon(Icons.delete_outline),
                  onPressed: () => setState(() => drafts.removeAt(i))),
            ]),
            const SizedBox(height: 12),
            AppTextField(controller: drafts[i].descC, label: 'Description'),
            AppTextField(controller: drafts[i].amountC, label: 'Amount',
                keyboard: const TextInputType.numberWithOptions(decimal: true)),
            SelectorField(label: 'Category', value: drafts[i].category?.name,
                hint: 'Select a category',
                onTap: () async {
                  final c = await selectCategoryModal(
                      context, widget.state, drafts[i].type);
                  if (c != null) setState(() => drafts[i].category = c);
                }),
            SelectorField(label: 'Account', value: drafts[i].account?.name,
                hint: 'Select an account',
                onTap: () async {
                  final a = await selectAccountModal(context, widget.state,
                      selectedId: drafts[i].account?.id);
                  if (a != null) setState(() => drafts[i].account = a);
                }),
            Row(children: [
              Expanded(child: SelectorField(label: 'Date',
                  value: '${drafts[i].date.day}-${drafts[i].date.month}-${drafts[i].date.year}', hint: 'Select date',
                  onTap: () async {
                    final d = await showDatePicker(context: context,
                        initialDate: drafts[i].date,
                        firstDate: DateTime(2000), lastDate: DateTime(2100));
                    if (d != null) setState(() => drafts[i].date = DateTime(
                        d.year, d.month, d.day,
                        drafts[i].date.hour, drafts[i].date.minute));
                  })),
              const SizedBox(width: 14),
              Expanded(child: SelectorField(label: 'Time',
                  value: timeLabel(drafts[i].date), hint: 'Select time',
                  onTap: () async {
                    final tm = await showTimePicker(context: context,
                        initialTime: TimeOfDay.fromDateTime(drafts[i].date));
                    if (tm != null) setState(() => drafts[i].date = DateTime(
                        drafts[i].date.year, drafts[i].date.month,
                        drafts[i].date.day, tm.hour, tm.minute));
                  })),
            ]),
          ]))),
        const SizedBox(height: 14),
      ],
      if (drafts.isEmpty)
        const Padding(padding: EdgeInsets.all(24),
            child: Text('All entries removed.', textAlign: TextAlign.center)),
      FormButton('Save all (${drafts.length})', drafts.isEmpty ? () {} : _saveAll),
    ]));
}
