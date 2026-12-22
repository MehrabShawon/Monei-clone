import 'package:flutter_test/flutter_test.dart';
import 'package:monei/voice_parse.dart';

void main() {
  const cats = [
    VoiceCategory('Food', 'expense'),
    VoiceCategory('Transportation', 'expense'),
    VoiceCategory('Groceries', 'expense'),
    VoiceCategory('Bills', 'expense'),
    VoiceCategory('Salary', 'income'),
    VoiceCategory('Education', 'expense'),
    VoiceCategory('Health', 'expense'),
    VoiceCategory('Entertainment', 'expense'),
    VoiceCategory('Clothing', 'expense'),
    VoiceCategory('Others', 'expense'),
  ];
  const accounts = ['Shan', 'Bkash', 'Nagad'];
  VoiceParse p(String s) =>
      parseVoice(s, categories: cats, accounts: accounts);

  group('voice parser (v1.0.8)', () {
    test('Shawon example 1: lunch category food expense fifty taka', () {
      final r = p('lunch category food expense fifty taka');
      expect(r.amount, 50);
      expect(r.type, 'expense');
      expect(r.categoryName, 'Food');
      expect(r.description, 'Lunch');
      expect(r.accountName, isNull);
    });
    test('Shawon example 2: rickshaw category transportation expense fifty',
        () {
      final r = p('rickshaw category transportation expense fifty');
      expect(r.amount, 50);
      expect(r.categoryName, 'Transportation');
      expect(r.description, 'Rickshaw');
    });
    test('digits and glued currency', () {
      expect(p('food 250 taka').amount, 250);
      expect(p('food 50tk').amount, 50);
      expect(p('food tk50').amount, 50);
      expect(p('food 1,200 taka').amount, 1200);
      expect(p('food ৫০ taka').amount, 50); // Bangla digits
    });
    test('english number words', () {
      expect(p('lunch one hundred twenty taka').amount, 120);
      expect(p('rent two thousand five hundred').amount, 2500);
      expect(p('phone 1.5 thousand taka').amount, 1500);
      expect(p('half lakh taka expense').amount, 50000);
      expect(p('tea fifty point five taka').amount, 50.5);
    });
    test('bangla transliteration', () {
      final r = p('bazaar khoroch ponchash taka');
      expect(r.amount, 50);
      expect(r.type, 'expense');
      expect(r.description, 'Bazaar');
      expect(p('rickshaw dui sho taka').amount, 200);
      expect(p('bari bhara pach hajar taka').amount, 5000);
      expect(p('ek hajar pach sho taka khoroch').amount, 1500);
    });
    test('income keywords and category type flip', () {
      final r = p('salary income received twenty thousand');
      expect(r.type, 'income');
      expect(r.amount, 20000);
      expect(r.categoryName, 'Salary');
      expect(p('salary pelam 20000 taka').type, 'income');
      // No type word: Salary category alone implies income.
      expect(p('salary 20000').type, 'income');
      expect(p('food 200').type, 'expense');
    });
    test('category fuzzy match from description words', () {
      expect(p('transport 80 taka').categoryName, 'Transportation');
      expect(p('grocerys 900 taka').categoryName, 'Groceries');
      final r = p('food 300 taka');
      expect(r.categoryName, 'Food');
      expect(r.description, 'Food'); // falls back to category name
    });
    test('account named or bare', () {
      expect(p('lunch 50 taka account bkash').accountName, 'Bkash');
      final r = p('bkash cashout 1000 taka');
      expect(r.accountName, 'Bkash');
      expect(r.amount, 1000);
      expect(r.description, 'Cashout');
    });
    test('amount choice: currency-adjacent beats other numbers', () {
      expect(p('2 plates lunch 300 taka').amount, 300);
      expect(p('lunch 50 taka for 2 people').amount, 50);
    });
    test('no amount heard: null, user fills it on confirm screen', () {
      final r = p('lunch category food expense');
      expect(r.amount, isNull);
      expect(r.categoryName, 'Food');
      expect(r.description, 'Lunch');
    });
    test('natural sentences (v1.0.9, no robotic structure)', () {
      void check(String s, double amt, String type, String? cat, String desc) {
        final r = p(s);
        expect(r.amount, amt, reason: s);
        expect(r.type, type, reason: s);
        expect(r.categoryName, cat, reason: s);
        expect(r.description, desc, reason: s);
      }
      check('rickshaw journey category transportation expense was fifty taka',
          50, 'expense', 'Transportation', 'Rickshaw');
      check('I paid fifty taka for the rickshaw', 50, 'expense',
          'Transportation', 'Rickshaw');
      check('lunch cost me 120 taka', 120, 'expense', 'Food', 'Lunch');
      check('got my salary, twenty thousand taka', 20000, 'income',
          'Salary', 'Salary');
      check('bazaar e ponchash taka khoroch holo', 50, 'expense',
          'Groceries', 'Bazaar');
      check('bus fare was thirty taka', 30, 'expense', 'Transportation',
          'Bus Fare');
      check('spent 300 taka on dinner with friends', 300, 'expense',
          'Food', 'Dinner Friends');
      check('mobile recharge dilam eksho taka', 100, 'expense', 'Bills',
          'Mobile Recharge');
      check('bought medicine for 450 taka', 450, 'expense', 'Health',
          'Medicine');
      check('movie ticket was 350 taka', 350, 'expense', 'Entertainment',
          'Movie Ticket');
      check('new shirt kinlam baro sho taka', 1200, 'expense', 'Clothing',
          'New Shirt');
      check('tuition fee dilam pach hajar', 5000, 'expense', 'Education',
          'Tuition Fee');
      check('tea and snacks 80 taka', 80, 'expense', 'Food', 'Tea And Snacks');
      check('CNG vara dui sho taka', 200, 'expense', 'Transportation',
          'Cng Vara');
      check('internet bill paid 800 taka', 800, 'expense', 'Bills',
          'Internet');
      check('received five thousand taka salary', 5000, 'income', 'Salary',
          'Salary');
      check('biryani lunch 250 taka khoroch', 250, 'expense', 'Food',
          'Biryani Lunch');
      check('uber ride cost 320 taka', 320, 'expense', 'Transportation',
          'Uber Ride');
      check('groceries from bazaar 1500 taka', 1500, 'expense', 'Groceries',
          'Bazaar');
      check('doctor visit 700 taka', 700, 'expense', 'Health',
          'Doctor Visit');
      check('coffee with a friend, 150 taka', 150, 'expense', 'Food',
          'Coffee Friend');
      check('pathao bike 90 taka', 90, 'expense', 'Transportation',
          'Pathao Bike');
    });
    test('inference only when category exists; explicit category wins', () {
      // No Tuition category in list -> falls back to Education.
      expect(p('tuition 5000 taka').categoryName, 'Education');
      // Explicit category beats keyword inference.
      expect(p('lunch category others 100 taka').categoryName, 'Others');
      // Income verb + expense-only category: not forced.
      final r = p('got my tuition money five thousand');
      expect(r.type, 'income');
      expect(r.amount, 5000);
      expect(r.categoryName, isNull);
      expect(r.description, 'Tuition');
    });
    test('order-independent permutations give same result', () {
      for (final s in [
        'rickshaw journey fifty taka category expense',
        'fifty taka rickshaw',
        'expense rickshaw fifty',
        'transportation fifty rickshaw',
        'rickshaw expense fifty taka',
        'fifty rickshaw expense transportation',
      ]) {
        final r = p(s);
        expect(r.amount, 50, reason: s);
        expect(r.type, 'expense', reason: s);
        expect(r.categoryName, 'Transportation', reason: s);
        expect(r.description, 'Rickshaw', reason: s);
      }
      for (final s in [
        'lunch 120 taka',
        '120 taka lunch',
        'expense lunch one hundred twenty',
        'food lunch 120',
      ]) {
        final r = p(s);
        expect(r.amount, 120, reason: s);
        expect(r.categoryName, 'Food', reason: s);
        expect(r.description, 'Lunch', reason: s);
      }
    });
    test('Bangla script, mixed with English, any order (v1.0.9)', () {
      // Shawon's exact example.
      final r = p('চা খাইছি দশ টাকা category food');
      expect(r.amount, 10);
      expect(r.type, 'expense');
      expect(r.categoryName, 'Food');
      expect(r.description, 'Tea');
      void check(String s, double amt, String type, String? cat, String desc) {
        final x = p(s);
        expect(x.amount, amt, reason: s);
        expect(x.type, type, reason: s);
        expect(x.categoryName, cat, reason: s);
        expect(x.description, desc, reason: s);
      }
      check('রিকশা ভাড়া পঞ্চাশ টাকা', 50, 'expense', 'Transportation',
          'Rickshaw Fare');
      check('পঞ্চাশ টাকা রিকশা', 50, 'expense', 'Transportation', 'Rickshaw');
      check('বাজার করলাম পাঁচশো টাকা', 500, 'expense', 'Groceries', 'Bazaar');
      check('বেতন পাইছি বিশ হাজার টাকা', 20000, 'income', 'Salary', 'Salary');
      check('টিউশন ফি দিলাম পাঁচ হাজার', 5000, 'expense', 'Education',
          'Tuition Fee');
      check('ওষুধ কিনলাম দুইশো টাকা', 200, 'expense', 'Health', 'Medicine');
      check('মোবাইল রিচার্জ একশো টাকা', 100, 'expense', 'Bills',
          'Mobile Recharge');
      check('সিনেমা টিকিট তিনশো পঞ্চাশ টাকা', 350, 'expense',
          'Entertainment', 'Movie Ticket');
      check('lunch খাইছি একশো বিশ টাকা', 120, 'expense', 'Food', 'Lunch');
      check('কফি ৮০ টাকা', 80, 'expense', 'Food', 'Coffee');
      check('বই কিনেছি তিনশো টাকা', 300, 'expense', 'Education', 'Book');
      check('শার্ট বারোশো টাকা', 1200, 'expense', 'Clothing', 'Shirt');
    });
    test('amount after taka: spent taka fifty', () {
      final r = p('lunch category food spent taka fifty');
      expect(r.amount, 50);
      expect(r.type, 'expense');
      expect(r.categoryName, 'Food');
      expect(r.description, 'Lunch');
    });
    test('mergeTranscript keeps dropped first words', () {
      expect(mergeTranscript('lunch category', 'category food fifty taka'),
          'lunch category food fifty taka');
      expect(mergeTranscript('lunch category food fifty taka', 'fifty taka'),
          'lunch category food fifty taka');
      expect(mergeTranscript('', 'rickshaw fifty'), 'rickshaw fifty');
      expect(mergeTranscript('rickshaw', 'fifty taka'), 'rickshaw fifty taka');
      expect(mergeTranscript('lunch', 'lunch category food'),
          'lunch category food');
    });
    test('Shawon Dec 14 stutter transcript cleans to Rickshaw', () {
      final r = p('15 Taka riekshavara Uh cate Uh categ Uh category '
          'trans Uh category transport Uh category transportation');
      expect(r.amount, 15);
      expect(r.type, 'expense');
      expect(r.categoryName, 'Transportation');
      expect(r.description, 'Rickshaw');
    });
    test('mergeTranscript never concatenates revision stutter', () {
      expect(
          mergeTranscript('15 Taka riekshavara Uh cate',
              '15 Taka riekshavara Uh cate Uh categ Uh category trans'),
          '15 Taka riekshavara cate categ category trans');
      expect(
          mergeTranscript(
              'rickshaw category trans', 'rickshaw category transportation'),
          'rickshaw category transportation');
      expect(cleanTranscript('uh lunch uh category food'),
          'lunch category food');
    });
    test('empty / noise input does not crash', () {
      final r = p('');
      expect(r.amount, isNull);
      expect(r.description, '');
    });
  });
}
