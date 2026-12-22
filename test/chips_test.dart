import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:monei/models.dart';
import 'package:monei/state.dart';

Category cat(int id, String name, String type) =>
    Category()
      ..id = id
      ..name = name
      ..type = type;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppState> stateWith(Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues(prefs);
    final state = AppState();
    state.prefs = await SharedPreferences.getInstance();
    state.categories = [
      cat(1, 'Food', 'expense'),
      cat(2, 'Transportation', 'expense'),
      cat(3, 'Tuition', 'income'),
      cat(4, 'Groceries', 'expense'),
    ];
    return state;
  }

  test('legacy chips auto-match categories (Shawon 4:04 PM)', () async {
    final state = await stateWith({
      'descriptionChips': ['Food', 'Rickshaw', 'Tuition', 'Mystery'],
    });
    final chips = state.descriptionChips;
    expect(chips.map((c) => c.label), ['Food', 'Rickshaw', 'Tuition', 'Mystery']);
    expect(state.categoryForChip(chips[0])?.name, 'Food'); // exact name
    expect(state.categoryForChip(chips[1])?.name, 'Transportation'); // inference
    expect(state.categoryForChip(chips[2])?.name, 'Tuition');
    expect(state.categoryForChip(chips[2])?.type, 'income');
    expect(state.categoryForChip(chips[3]), isNull); // unmatched stays none
  });

  test('default chips auto-match too', () async {
    final state = await stateWith({});
    expect(state.chips, ['Food', 'Rickshaw', 'Groceries']);
    expect(
        state.descriptionChips.map((c) => state.categoryForChip(c)?.name),
        ['Food', 'Transportation', 'Groceries']);
  });

  test('explicit category and explicit None persist (V2 wins)', () async {
    final state = await stateWith({
      'descriptionChips': ['Food', 'Rickshaw'],
    });
    await state.setDescriptionChips(const [
      DescriptionChip('Food', null), // user cleared it: must stay None
      DescriptionChip('Rickshaw', 1), // user overrode to Food
      DescriptionChip('Tea', 1),
    ]);
    final chips = state.descriptionChips;
    expect(chips[0].categoryId, isNull);
    expect(state.categoryForChip(chips[0]), isNull);
    expect(state.categoryForChip(chips[1])?.name, 'Food');
    expect(state.categoryForChip(chips[2])?.name, 'Food');
    // Legacy label list still written for downgrade compatibility.
    expect(state.prefs!.getStringList('descriptionChips'),
        ['Food', 'Rickshaw', 'Tea']);
  });

  test('deleted category clears gracefully', () async {
    final state = await stateWith({});
    await state.setDescriptionChips(const [DescriptionChip('Tea', 1)]);
    expect(state.categoryForChip(state.descriptionChips.single)?.name, 'Food');
    state.categories.removeWhere((c) => c.id == 1); // category deleted
    expect(state.categoryForChip(state.descriptionChips.single), isNull);
    expect(state.descriptionChips.single.label, 'Tea'); // chip itself kept
  });

  test('setChips preserves known categories by label', () async {
    final state = await stateWith({});
    await state.setDescriptionChips(const [DescriptionChip('Tea', 1)]);
    await state.setChips(['Tea', 'Bus']);
    expect(state.descriptionChips[0].categoryId, 1);
    expect(state.descriptionChips[1].categoryId, isNull);
  });
}
