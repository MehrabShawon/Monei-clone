import 'package:flutter_test/flutter_test.dart';
import 'package:monei/voice_entry.dart';

VoiceApiProfile gemini(String base, String model) => VoiceApiProfile(
    id: '1', name: 'Gemini API Key', provider: 'gemini',
    apiKey: 'TESTKEY', baseUrl: base, model: model);

void main() {
  test("Shawon's exact broken profile repairs to correct endpoint", () {
    final uri = geminiGenerateContentUri(gemini(
        'https://generativelanguage.googleapis.com', 'v1beta, v1'));
    expect(uri.toString(),
        'https://generativelanguage.googleapis.com/v1beta/models/'
        'gemini-3.5-flash-lite:generateContent?key=TESTKEY');
  });

  test('saved gemini-2.5-flash migrates, base missing /v1beta (his second screenshot)', () {
    final uri = geminiGenerateContentUri(gemini(
        'https://generativelanguage.googleapis.com', 'gemini-2.5-flash'));
    expect(uri.path, '/v1beta/models/gemini-3.5-flash-lite:generateContent');
  });

  test('already-correct base is not doubled, trailing slash stripped', () {
    final p = gemini(
        'https://generativelanguage.googleapis.com/v1beta/', 'gemini-2.5-flash');
    expect(geminiGenerateContentUri(p).path,
        '/v1beta/models/gemini-3.5-flash-lite:generateContent');
    expect(p.baseUrl, 'https://generativelanguage.googleapis.com/v1beta');
  });

  test('base ending /v1 becomes /v1beta, models/ prefix stripped', () {
    final uri = geminiGenerateContentUri(gemini(
        'https://generativelanguage.googleapis.com/v1', 'models/gemini-2.5-pro'));
    expect(uri.path, '/v1beta/models/gemini-2.5-pro:generateContent');
  });

  test('empty base/model fall back to preset defaults', () {
    final p = normalizeVoiceProfile(gemini('', ''));
    expect(p.baseUrl, 'https://generativelanguage.googleapis.com/v1beta');
    expect(p.model, 'gemini-3.5-flash-lite');
  });

  test('non-Gemini profile untouched except trim/slash', () {
    final p = normalizeVoiceProfile(VoiceApiProfile(
        id: '2', name: 'Groq', provider: 'custom', apiKey: 'k',
        baseUrl: 'https://api.groq.com/openai/v1/', model: 'llama-3.3-70b'));
    expect(p.baseUrl, 'https://api.groq.com/openai/v1');
    expect(p.model, 'llama-3.3-70b');
  });

  test('error message shows server detail, never bare 404:', () {
    expect(apiErrorMessage(404, '{"error":{"message":"models/x is not found"}}'),
        'API error 404: models/x is not found');
    expect(apiErrorMessage(404, ''),
        contains('empty response from server'));
    expect(apiErrorMessage(429, 'quota exceeded'), 'API error 429: quota exceeded');
  });
  test('new Gemini profile defaults to gemini-3.5-flash-lite', () {
    final p = newVoiceProfile('gemini');
    expect(p.model, 'gemini-3.5-flash-lite');
    expect(p.baseUrl, 'https://generativelanguage.googleapis.com/v1beta');
  });

  test('invalid Gemini model repairs to gemini-3.5-flash-lite', () {
    expect(normalizeVoiceProfile(gemini('', 'v1beta, v1')).model,
        'gemini-3.5-flash-lite');
    expect(normalizeVoiceProfile(gemini('', 'not-a-model')).model,
        'gemini-3.5-flash-lite');
  });

  test('exact gemini-2.5-flash migrates, with or without models/ prefix', () {
    expect(normalizeVoiceProfile(gemini('', 'gemini-2.5-flash')).model,
        'gemini-3.5-flash-lite');
    expect(normalizeVoiceProfile(gemini('', 'models/gemini-2.5-flash')).model,
        'gemini-3.5-flash-lite');
  });

  test('different valid Gemini model left untouched', () {
    expect(normalizeVoiceProfile(gemini('', 'gemini-3.5-flash-lite')).model,
        'gemini-3.5-flash-lite');
    expect(normalizeVoiceProfile(gemini('', 'gemini-2.5-pro')).model,
        'gemini-2.5-pro');
  });
}
