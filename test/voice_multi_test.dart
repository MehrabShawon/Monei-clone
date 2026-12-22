import 'package:flutter_test/flutter_test.dart';
import 'package:monei/models.dart';
import 'package:monei/state.dart';
import 'package:monei/voice_entry.dart';
import 'package:monei/voice_parse.dart';

void main() {
  group('voice multi + datetime (v1.0.18)', () {
    test('relative Bangla date/time', () {
      final now = DateTime(2026, 12, 14, 20, 35);
      expect(parseRelativeDateTime('ajke shokale 10 tay biryani khaisi', now: now),
          DateTime(2026, 12, 14, 10));
      expect(parseRelativeDateTime('gotokal rate cha khaisi', now: now),
          DateTime(2026, 12, 13, 21));
      expect(parseRelativeDateTime('biryani 50 taka', now: now), isNull);
    });

    test('mocked API JSON: 4 separate entries', () {
      final s = AppState();
      s.categories = [
        Category()..name = 'Transportation'..type = 'expense',
        Category()..name = 'Food'..type = 'expense',
        Category()..name = 'Others'..type = 'income',
      ];
      s.accounts = [Account()..name = 'Shan'];
      final r = voiceParsesFromJson({
        'transcript': 'rickshaw 50, biryani 30, cha 20, ammu 1000 pathaise',
        'entries': [
          {'description': 'Rickshaw', 'amount': 50, 'type': 'expense',
           'category': 'Transportation', 'account': 'Shan', 'datetime': null},
          {'description': 'Biryani', 'amount': 30, 'type': 'expense',
           'category': 'Food', 'account': null,
           'datetime': '2026-12-14T10:00:00'},
          {'description': 'Tea', 'amount': 20, 'type': 'expense',
           'category': 'Food', 'account': null, 'datetime': null},
          {'description': 'Mother sent', 'amount': 1000, 'type': 'income',
           'category': 'Others', 'account': 'Shan', 'datetime': null},
        ],
      }, s);
      expect(r.length, 4);
      expect(r.map((e) => e.amount), [50, 30, 20, 1000]);
      expect(r[3].type, 'income');
      expect(r[1].dateTime, DateTime(2026, 12, 14, 10));
    });

    test('single entry old shape still works', () {
      final s = AppState();
      final r = voiceParsesFromJson(
          {'transcript': 'lunch 50', 'description': 'Lunch', 'amount': 50,
           'type': 'expense', 'category': null, 'account': null}, s);
      expect(r.length, 1);
      expect(r.first.amount, 50);
    });

    test('failover: quota on first switches to second', () async {
      final a = newVoiceProfile('gemini')..apiKey = 'k1';
      final b = newVoiceProfile('grok')..apiKey = 'k2';
      final tried = <String>[];
      final (r, used) = await transcribeWithFailover([a, b], (prof) async {
        tried.add(prof.provider);
        if (prof.provider == 'gemini') {
          throw VoiceApiException('API error 429: quota exceeded', 429);
        }
        return [const VoiceParse(raw: 'cha 20', amount: 20, type: 'expense',
            categoryName: 'Food', accountName: null, description: 'Tea')];
      });
      expect(tried, ['gemini', 'grok']);
      expect(used.provider, 'grok');
      expect(r.first.amount, 20);
    });

    test('failover: all fail gives summary, keyless skipped', () async {
      final a = newVoiceProfile('gemini');
      final b = newVoiceProfile('openrouter')..apiKey = 'k';
      expect(
          () => transcribeWithFailover([a, b],
              (prof) async => throw VoiceApiException('API error 401', 401)),
          throwsA(predicate((e) =>
              e.toString().contains('All 1 API failed') &&
              e.toString().contains('OpenRouter'))));
    });

    test('presets: grok and openrouter base urls', () {
      expect(voiceProviderPresets['grok']!.baseUrl, 'https://api.x.ai/v1');
      expect(voiceProviderPresets['openrouter']!.baseUrl,
          'https://openrouter.ai/api/v1');
      expect(isFailoverError(VoiceApiException('x', 429)), isTrue);
      expect(isFailoverError(VoiceApiException('x', 503)), isTrue);
    });
  });
}
