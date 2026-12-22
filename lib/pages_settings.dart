import 'dart:io';
import 'icons.dart';
import 'json_backup.dart';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'currencies.dart';
import 'models.dart';
import 'pages_accounts.dart';
import 'pages_budgets.dart';
import 'state.dart';
import 'voice_entry.dart';
import 'widgets.dart';

class SettingsPage extends StatelessWidget {
  final AppState state; const SettingsPage(this.state, {super.key});
  @override Widget build(BuildContext context) =>
      AnimatedBuilder(animation: state, builder: (context, _) => _build(context));
  Widget _build(BuildContext context) {
    final u = state.user;
    // Leading icon in navy circle, periwinkle glyph (item 12).
    // SVG names render via IconAvatar; Material icons get the same circle.
    Widget lead(Object icon) => icon is String
        ? IconAvatar(icon, size: 40)
        : Container(width: 40, height: 40,
            decoration: BoxDecoration(shape: BoxShape.circle,
                color: xDark(context) ? XColors.iconCircle : const Color(0xFFDCE6FF)),
            child: Center(child: Icon(icon as IconData, size: 21,
                color: xDark(context) ? XColors.periwinkle : XColors.onPeriwinkle)));
    Widget row(String title, Object icon, {String? subtitle, required VoidCallback onTap}) =>
      InkWell(onTap: onTap, child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 11, 14, 11),
        child: Row(children: [
          lead(icon),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 18)),
            if (subtitle != null) ...[
              const SizedBox(height: 3),
              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: xMuted(context))),
            ],
          ])),
          Icon(Icons.chevron_right, color: xNavInactive(context), size: 23),
        ])));
    return Scaffold(body: SafeArea(child: Column(children: [
      const TabHeading('Settings'),
      Expanded(child: ListView(children: [
      // Serial order by title length, small to big (Shawon Dec 14
      // 6:05 AM); Backup & restore forced last regardless.
      row('Fonts', Icons.font_download_outlined,
          subtitle: '${XFonts.headingName} headings, ${XFonts.baseName} body',
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const FontsPage()))),
      row('Currency', 'coins', onTap: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => SetupPage(state, editOnly: true)))),
      row('Features', Icons.toggle_on_outlined,
          subtitle: 'Turn optional features on or off',
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => FeaturesPage(state)))),
      row('App theme', Icons.dark_mode_outlined,
          subtitle: (u?.theme ?? 'system') == 'dark' ? 'Dark'
              : (u?.theme == 'light' ? 'Light' : 'System'),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => SelectThemePage(state)))),
      row('Default account', Icons.star_border, subtitle: state.defaultAccount?.name ?? 'None',
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => DefaultAccountPage(state)))),
      row('Manage accounts', 'wallet', onTap: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => ManageAccountsPage(state)))),
      row('Manage categories', 'other', onTap: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => ManageCategoriesPage(state)))),
      row('Quick description chips', 'tag', subtitle: state.chips.join(', '),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => ChipsSettingsPage(state)))),
      row('Voice API', Icons.mic_outlined,
          subtitle: voiceProfilesSummary(state),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => VoiceApiPage(state)))),
      row('Backup & restore', 'cloud-change', onTap: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => BackupRestorePage(state)))),
      ])),
    ])));
  }
}

/// Features page (v1.0.4): on/off switch for each optional feature
/// Shawon picked. Default ON; turning one off hides/disables it.
class FeaturesPage extends StatelessWidget {
  final AppState state; const FeaturesPage(this.state, {super.key});
  @override Widget build(BuildContext context) {
    Widget tile(Object icon, String title, String subtitle,
        bool value, String key, {Future<void> Function(bool)? onChanged}) =>
      SwitchListTile(
        secondary: icon is String
            ? IconAvatar(icon, size: 40)
            : Container(width: 40, height: 40,
                decoration: BoxDecoration(shape: BoxShape.circle,
                    color: xDark(context)
                        ? XColors.iconCircle : const Color(0xFFDCE6FF)),
                child: Center(child: Icon(icon as IconData, size: 21,
                    color: xDark(context)
                        ? XColors.periwinkle : XColors.onPeriwinkle))),
        title: Text(title, style: const TextStyle(fontSize: 16)),
        subtitle: Text(subtitle,
            style: TextStyle(fontSize: 12.5, color: xMuted(context))),
        value: value,
        activeThumbColor: xDark(context) ? XColors.onPeriwinkle : Colors.white,
        activeTrackColor: xAccent(context),
        onChanged: (v) => (onChanged ?? (b) => state.setFeature(key, b))(v),
      );
    return Scaffold(
      appBar: AppBar(title: const Text('Features')),
      body: AnimatedBuilder(animation: state, builder: (context, _) =>
        ListView(padding: const EdgeInsets.fromLTRB(8, 8, 8, 24), children: [
          Padding(padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
            child: Text('Optional extras. Turn any of them off and it '
                'disappears from the app.',
                style: TextStyle(color: xMuted(context), height: 1.4))),
          tile(Icons.visibility_outlined, 'Hide balances',
              'Eye toggle beside Total balance',
              state.featHideBalances, 'feat_hide_balances'),
          if (voiceEnabled)
            tile(Icons.mic_outlined, 'Voice entry',
                'Mic button on Home and widget: AI voice entry, '
                'then check and save',
                state.featVoiceEntry, 'feat_voice_entry'),
          tile(Icons.delete_outline, 'Delete confirmation',
              'Ask before deleting a transaction. Off deletes '
              'immediately (account/category warnings always show)',
              state.featDeleteConfirmation, 'feat_delete_confirmation'),
          tile(Icons.cloud_upload_outlined, 'Auto backup',
              'Daily at 11:55 PM on this device, nothing auto-deleted',
              state.featAutoBackup, 'feat_auto_backup',
              onChanged: state.setAutoBackup),
        ])),
    );
  }
}

class DefaultAccountPage extends StatelessWidget {
  final AppState state; const DefaultAccountPage(this.state, {super.key});
  @override Widget build(BuildContext context) {
    Widget row(String title, String? subtitle, String icon, int? id) =>
      InkWell(onTap: () async {
          await state.setDefaultAccount(id);
          if (context.mounted) Navigator.pop(context);
        }, child: Padding(padding: const EdgeInsets.fromLTRB(18, 11, 18, 11),
          child: Row(children: [
            IconAvatar(icon, size: 38),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15.5)),
              if (subtitle != null)
                Text(subtitle, style: TextStyle(fontSize: 12, color: xMuted(context))),
            ])),
            _RadioDot(selected: state.defaultAccountId == id),
          ])));
    return Scaffold(
      appBar: AppBar(title: const Text('Default account')),
      body: ListView(children: [
        Padding(padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
          child: Text('Pre-selected on the Add Transaction screen. You can still change it for any single entry.',
              style: TextStyle(color: xMuted(context), height: 1.4))),
        row('None', null, 'other', null),
        for (final a in state.accounts) row(a.name, a.type, a.icon, a.id),
      ]));
  }
}

class ChipsSettingsPage extends StatefulWidget {
  final AppState state; const ChipsSettingsPage(this.state, {super.key});
  @override State<ChipsSettingsPage> createState() => _ChipsState();
}
class _ChipsState extends State<ChipsSettingsPage> {
  late List<DescriptionChip> chips;
  final addC = TextEditingController();
  Category? newCategory;
  @override void initState() {
    super.initState();
    chips = List.of(widget.state.descriptionChips);
  }
  Future<void> persist() async {
    await widget.state.setDescriptionChips(List.of(chips));
    setState(() {});
  }

  /// Category picker for a chip: None + every category (both types,
  /// since a chip sets the transaction type from its category).
  /// Returns (picked, category) — picked=false means dismissed.
  Future<(bool, Category?)> pickCategory(Category? current) async {
    final state = widget.state;
    final result = await showModalBottomSheet<(bool, Category?)>(
      context: context, showDragHandle: true, isScrollControlled: true,
      builder: (sheetContext) => SafeArea(child: ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.85),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(padding: EdgeInsets.fromLTRB(18, 4, 18, 10),
            child: Align(alignment: Alignment.centerLeft,
              child: Text('Chip category',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500)))),
          Flexible(child: ListView(shrinkWrap: true, children: [
            ListTile(
              leading: const IconAvatar('other', size: 40),
              title: const Text('None'),
              subtitle: const Text('Description only'),
              trailing: current == null ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(sheetContext, (true, null))),
            for (final type in const ['expense', 'income']) ...[
              Padding(padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
                child: Text(type == 'expense' ? 'Expense' : 'Income',
                    style: TextStyle(color: xMuted(sheetContext),
                        fontSize: 13, fontWeight: FontWeight.w600))),
              for (final c in state.categories.where((c) => c.type == type))
                ListTile(
                  leading: IconAvatar(c.icon, size: 40),
                  title: Text(c.name),
                  trailing: current?.id == c.id
                      ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(sheetContext, (true, c))),
            ],
            const SizedBox(height: 12),
          ])),
        ]))));
    return result ?? (false, null);
  }

  @override Widget build(BuildContext context) {
    final state = widget.state;
    return Scaffold(
    appBar: AppBar(title: const Text('Quick description chips')),
    body: Column(children: [
      const Padding(padding: EdgeInsets.all(16),
        child: Text('One tap on a chip fills the Description and its category when adding a transaction. Tap a chip here to change its category. Drag to reorder.')),
      Expanded(child: ReorderableListView.builder(itemCount: chips.length,
        onReorder: (o, n) async { setState(() { if (n > o) n--; chips.insert(n, chips.removeAt(o)); }); await persist(); },
        itemBuilder: (_, i) {
          final cat = state.categoryForChip(chips[i]);
          return ListTile(key: ValueKey('${chips[i].label}-$i'),
            leading: const Icon(Icons.bolt), title: Text(chips[i].label),
            subtitle: Text(cat == null
                ? 'No category'
                : '${cat.name} · ${cat.type == 'income' ? 'Income' : 'Expense'}'),
            onTap: () async {
              final (picked, c) = await pickCategory(cat);
              if (!picked) return;
              setState(() => chips[i] = chips[i].withCategory(c?.id));
              await persist();
            },
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(icon: const XIcon('trash', size: 24), onPressed: () async { setState(() => chips.removeAt(i)); await persist(); }),
              const Icon(Icons.drag_handle),
            ]));
        })),
      Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Align(alignment: Alignment.centerLeft,
          child: ActionChip(
            avatar: const Icon(Icons.category_outlined, size: 18),
            label: Text(newCategory == null
                ? 'Category: None (optional)'
                : 'Category: ${newCategory!.name}'),
            onPressed: () async {
              final (picked, c) = await pickCategory(newCategory);
              if (picked) setState(() => newCategory = c);
            }))),
      Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), child: Row(children: [
        Expanded(child: TextField(controller: addC,
          decoration: const InputDecoration(labelText: 'New chip', border: OutlineInputBorder()))),
        const SizedBox(width: 12),
        FilledButton(onPressed: () async {
          final v = addC.text.trim(); if (v.isEmpty) return;
          setState(() {
            chips.add(DescriptionChip(v, newCategory?.id));
            addC.clear(); newCategory = null;
          });
          await persist();
        }, child: const Text('Add')),
      ])),
    ]));
  }
}

class SelectThemePage extends StatelessWidget {
  final AppState state; const SelectThemePage(this.state, {super.key});
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Select app theme')),
    body: ListView(children: [
      for (final t in [('light', 'Light', Icons.light_mode_outlined),
          ('dark', 'Dark', Icons.dark_mode_outlined),
          ('system', 'System', Icons.phone_android_outlined)])
        InkWell(onTap: () async {
          final u = state.user; if (u == null) return;
          u.theme = t.$1;
          await state.saveUser(u);
          if (context.mounted) Navigator.pop(context);
        }, child: Padding(padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
          child: Row(children: [
            Icon(t.$3, color: xAccent(context), size: 23),
            const SizedBox(width: 16),
            Expanded(child: Text(t.$2, style: const TextStyle(fontSize: 17))),
            _RadioDot(selected: (state.user?.theme ?? 'system') == t.$1),
          ]))),
    ]));
}

/// Filled circle when selected, outline circle otherwise (Shawon's
/// improvement on the original's plain theme list).
class _RadioDot extends StatelessWidget {
  final bool selected; const _RadioDot({required this.selected});
  @override Widget build(BuildContext context) => Container(
    width: 24, height: 24,
    decoration: BoxDecoration(shape: BoxShape.circle,
      color: selected ? xPrimaryFill(context) : Colors.transparent,
      border: Border.all(
          color: selected ? xAccent(context) : xNavInactive(context), width: 2)),
    child: selected ? Center(child: Icon(Icons.check, size: 15, color: xOnPrimaryFill(context))) : null);
}

class BackupRestorePage extends StatefulWidget {
  final AppState state; const BackupRestorePage(this.state, {super.key});
  @override State<BackupRestorePage> createState() => _BackupState();
}
class _BackupState extends State<BackupRestorePage> {
  bool busy = false;
  Future<File> _dbFile() async {
    final dir = await AppState.dbDir();
    return File('${dir.path}/xpense-db.isar');
  }
  Future<void> backup() async {
    setState(() => busy = true);
    try {
      final src = await _dbFile();
      final ext = await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory();
      final backupDir = Directory('${ext.path}/backup');
      if (!await backupDir.exists()) await backupDir.create(recursive: true);
      const months = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
      final now = DateTime.now();
      final stamp = '${now.day.toString().padLeft(2, '0')}_${months[now.month - 1]}_${now.year}';
      final dest = File('${backupDir.path}/xpense-backup-$stamp.isar');
      await src.copy(dest.path);
      final u = widget.state.user;
      if (u != null) { u.lastBackup = DateTime.now();
        await widget.state.saveUser(u); }
      if (mounted) {
        await Share.shareXFiles([XFile(dest.path)], text: 'Monei backup');
      }
    } catch (e) { if (mounted) snack(context, 'Backup failed: $e'); }
    if (mounted) setState(() => busy = false);
  }
  Future<void> restore() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.any);
    if (result == null || result.files.single.path == null) return;
    final path = result.files.single.path!;
    if (!path.toLowerCase().endsWith('.isar')) {
      if (mounted) snack(context, 'Invalid file. Please choose the file with .isar extension');
      return;
    }
    if (!mounted) return;
    if (!await confirmDialog(context, 'Restore data',
        'This will replace all current data with the backup file.')) return;
    setState(() => busy = true);
    try {
      final dest = await _dbFile();
      await widget.state.isar!.close();
      await File(path).copy(dest.path);
      // reopen in place (equivalent to original restart flow)
      widget.state.isar = null;
      await widget.state.init();
      if (mounted) snack(context, 'Data restored from backup file. Please restart the app to load the data.');
    } catch (e) { if (mounted) snack(context, 'Restore failed: $e'); }
    if (mounted) setState(() => busy = false);
  }

  Future<void> backupJson() async {
    setState(() => busy = true);
    try {
      final s = widget.state;
      final text = JsonBackup.encodeToString(
        accounts: s.accounts, categories: s.categories,
        transactions: s.transactions, transfers: s.transfers,
        budgets: s.budgets, user: s.user);
      final ext = await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory();
      final dir = Directory('${ext.path}/backup');
      if (!await dir.exists()) await dir.create(recursive: true);
      const months = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
      final now = DateTime.now();
      final stamp = '${now.day.toString().padLeft(2, '0')}_${months[now.month - 1]}_${now.year}';
      final dest = File('${dir.path}/monei-backup-$stamp.json');
      await dest.writeAsString(text);
      if (mounted) await Share.shareXFiles([XFile(dest.path)], text: 'Monei JSON backup');
    } catch (e) { if (mounted) snack(context, 'JSON backup failed: $e'); }
    if (mounted) setState(() => busy = false);
  }
  Future<void> restoreJson() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.any);
    if (result == null || result.files.single.path == null) return;
    final path = result.files.single.path!;
    if (!path.toLowerCase().endsWith('.json')) {
      if (mounted) snack(context, 'Invalid file. Please choose the file with .json extension');
      return;
    }
    String text;
    try {
      text = await File(path).readAsString();
      JsonBackup.decodeAndValidate(text); // reject corrupt files untouched
    } catch (e) {
      if (mounted) snack(context, 'Invalid JSON backup: $e');
      return;
    }
    if (!mounted) return;
    if (!await confirmDialog(context, 'Restore JSON backup',
        'This will replace all current data with the JSON backup file.')) return;
    setState(() => busy = true);
    try {
      JsonBackup.importInto(widget.state.isar!, text);
      await widget.state.init();
      if (mounted) snack(context, 'Data restored from JSON backup.');
    } catch (e) { if (mounted) snack(context, 'JSON restore failed: $e'); }
    if (mounted) setState(() => busy = false);
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Backup & restore')),
    body: ListView(padding: const EdgeInsets.fromLTRB(18, 14, 18, 24), children: [
      Text('Save a backup file of your data (accounts, transactions, budgets and categories) to your device. You can restore the data when you reinstall Monei.',
          style: TextStyle(fontSize: 15, height: 1.45, color: xMuted(context))),
      const SizedBox(height: 21),
      FormButton(busy ? 'Please wait' : 'Create backup', busy ? null : backup),
      const SizedBox(height: 10),
      FormButton('Restore from backup', busy ? null : restore),
      const SizedBox(height: 18),
      const Text('JSON backup (full data, readable file)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      const SizedBox(height: 10),
      FormButton(busy ? 'Please wait' : 'Create JSON backup', busy ? null : backupJson),
      const SizedBox(height: 10),
      FormButton('Restore from JSON backup', busy ? null : restoreJson),
      if (widget.state.user?.lastBackup != null)
        Padding(padding: const EdgeInsets.only(top: 18),
          child: Text('Last backup: ${dateLabel(widget.state.user!.lastBackup!)} ${timeLabel(widget.state.user!.lastBackup!)}',
              style: TextStyle(color: xMuted(context)))),
      Padding(padding: const EdgeInsets.only(top: 18),
        child: Text(
          widget.state.featAutoBackup
              ? (widget.state.lastAutoBackup == null
                  ? 'Auto backup: on, daily at 11:55 PM (kept in '
                      'Android/data/com.shawon.xpense/files/Monei backups)'
                  : 'Last auto backup: ${dateLabel(widget.state.lastAutoBackup!)} '
                      '${timeLabel(widget.state.lastAutoBackup!)}')
              : 'Auto backup: off (turn it on in Settings, Features)',
          style: TextStyle(color: xMuted(context), height: 1.4))),
    ]));
}

class OnboardingPage extends StatefulWidget {
  final AppState state; const OnboardingPage(this.state, {super.key});
  @override State<OnboardingPage> createState() => _OnboardingState();
}
class _OnboardingState extends State<OnboardingPage> {
  final controller = PageController(); int page = 0;
  static const pages = [
    (Icons.analytics, 'Analyse your finance with beautiful, simple and easy to understand interface'),
    (Icons.pie_chart, 'Know exactly where you are spending your money'),
    (Icons.spa, 'Make your spending stress-free'),
  ];
  @override Widget build(BuildContext context) => Scaffold(
    body: SafeArea(child: Column(children: [
      Expanded(child: PageView.builder(controller: controller,
        onPageChanged: (i) => setState(() => page = i), itemCount: pages.length,
        itemBuilder: (_, i) => Padding(padding: const EdgeInsets.all(32), child: Column(
          mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(pages[i].$1, size: 120, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 24),
            Text(pages[i].$2, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
          ])))),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (int i = 0; i < pages.length; i++)
          Container(width: 10, height: 10, margin: const EdgeInsets.all(4),
            decoration: BoxDecoration(shape: BoxShape.circle,
              color: i == page ? Theme.of(context).colorScheme.primary : Colors.grey)),
      ]),
      Padding(padding: const EdgeInsets.all(24), child: Row(children: [
        TextButton(onPressed: () => Navigator.pushReplacement(context,
          MaterialPageRoute(builder: (_) => SetupPage(widget.state))), child: const Text('Skip')),
        const Spacer(),
        FilledButton(onPressed: () {
          if (page < pages.length - 1) { controller.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.ease); }
          else { Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => SetupPage(widget.state))); }
        }, child: Text(page < pages.length - 1 ? 'Next' : 'Get started')),
      ])),
    ])));
}

class SetupPage extends StatefulWidget {
  final AppState state; final bool editOnly;
  const SetupPage(this.state, {super.key, this.editOnly = false});
  @override State<SetupPage> createState() => _SetupState();
}
class _SetupState extends State<SetupPage> {
  Currency? selected; String q = '';
  @override void initState() { super.initState();
    final cur = widget.state.user?.currency?.code;
    selected = allCurrencies().where((c) => c.code == cur).firstOrNull ??
        allCurrencies().where((c) => c.code == 'BDT').firstOrNull; }
  @override Widget build(BuildContext context) {
    final list = allCurrencies().where((c) =>
      c.name.toLowerCase().contains(q.toLowerCase()) || c.code.toLowerCase().contains(q.toLowerCase())).toList();
    return Scaffold(
      appBar: widget.editOnly ? AppBar(title: const Text('Select currency')) : null,
      body: SafeArea(child: Column(children: [
        if (!widget.editOnly) Padding(padding: EdgeInsets.fromLTRB(18, 16, 18, 4),
          child: Align(alignment: Alignment.centerLeft,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Lets set things up', style: TextStyle(fontFamily: XFonts.heading, fontFamilyFallback: [XFonts.base], fontSize: 21, fontWeight: FontWeight.w500)),
              const SizedBox(height: 6),
              Text('Setup currency and accounts to proceed further',
                  style: TextStyle(color: xMuted(context))),
            ]))),
        Padding(padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: TextField(
            style: const TextStyle(fontSize: 15.5),
            decoration: InputDecoration(
              hintText: 'Search currency',
              hintStyle: TextStyle(color: xMuted(context), fontSize: 15.5),
              prefixIcon: const Icon(Icons.search),
              contentPadding: const EdgeInsets.symmetric(vertical: 16),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: xDark(context) ? XColors.inputBorder : const Color(0xFFB9C4DC))),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: xAccent(context), width: 1.4))),
            onChanged: (v) => setState(() => q = v))),
        Expanded(child: ListView.builder(itemCount: list.length, itemBuilder: (_, i) {
          final c = list[i];
          final sel = selected?.code == c.code;
          return InkWell(onTap: () => setState(() => selected = c),
            child: Padding(padding: const EdgeInsets.fromLTRB(18, 11, 18, 11),
              child: Row(children: [
                Text(currencyFlags[c.code] ?? '', style: const TextStyle(fontSize: 26)),
                const SizedBox(width: 18),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  // Selected code stays primary/black in light theme
                  // like the unselected codes (Shawon v1.0.7 item 5);
                  // selection shows via the bolder weight. Dark theme
                  // keeps the periwinkle accent.
                  Text(c.code, style: TextStyle(fontSize: 16,
                      fontWeight: sel ? FontWeight.w600 : FontWeight.w500,
                      color: sel && xDark(context) ? xAccent(context) : null)),
                  const SizedBox(height: 2),
                  Text(c.name, style: TextStyle(fontSize: 13, color: xMuted(context))),
                ])),
                Text(c.symbol.trim(), style: const TextStyle(fontSize: 16)),
              ])));
        })),
        Padding(padding: const EdgeInsets.fromLTRB(18, 8, 18, 18), child: FormButton(
          widget.editOnly ? 'Save' : 'Done', () async {
            if (selected == null) return;
            if (widget.editOnly) {
              final u = widget.state.user; if (u == null) return;
              // Preserve imported BDT embedded values if re-selecting BDT
              if (selected!.code == 'BDT' && u.currency?.code == 'BDT') {
                selected = u.currency;
              }
              u.currency = selected;
              await widget.state.saveUser(u);
              if (mounted) Navigator.pop(context);
            } else {
              await widget.state.seedIfEmpty(selected!, 'en', 'US');
              if (widget.state.accounts.isEmpty) {
                await widget.state.saveAccount(Account()
                  ..name = 'Cash'..type = 'Cash'..icon = 'cash'..position = 0..creationDate = DateTime.now());
              }
              if (mounted) Navigator.popUntil(context, (r) => r.isFirst);
            }
          })),
      ])));
  }
}

/// Fonts page (v1.0.14): import a TTF/OTF for headings and/or
/// body text, or reset each slot to its bundled default
/// (Audiowide headings, Google Sans body).
class FontsPage extends StatelessWidget {
  const FontsPage({super.key});
  @override Widget build(BuildContext context) =>
    AnimatedBuilder(animation: XFonts.rev, builder: (context, _) {
      Widget slot(String title, String current, String def, bool heading,
          TextStyle preview) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text('Current: $current', style: TextStyle(color: xMuted(context))),
          const SizedBox(height: 8),
          Text(heading ? 'Statistics  Accounts  Settings' : 'Food  Rickshaw  Tuition  1,10,000',
              style: preview),
          const SizedBox(height: 10),
          Row(children: [
            FilledButton(onPressed: () async {
                final err = await XFonts.importFont(heading);
                if (err != null && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
                }
              }, child: const Text('Import TTF / OTF')),
            const SizedBox(width: 10),
            OutlinedButton(onPressed: current == def ? null : () => XFonts.reset(heading),
                child: Text('Reset to $def')),
          ]),
        ]));
      return Scaffold(
        appBar: AppBar(title: const Text('Fonts')),
        body: ListView(children: [
          Padding(padding: EdgeInsets.fromLTRB(18, 12, 18, 0),
            child: Text('Pick your own font files. An imported font has one '
                'weight, used for every weight. Numbers always use the body font.',
                style: TextStyle(color: xMuted(context), height: 1.4))),
          slot('Heading font', XFonts.headingName, 'Audiowide', true,
              TextStyle(fontFamily: XFonts.heading, fontFamilyFallback: [XFonts.base], fontSize: 19)),
          const Divider(height: 32),
          slot('Body font', XFonts.baseName, 'Google Sans', false,
              TextStyle(fontFamily: XFonts.base, fontSize: 17)),
        ]),
      );
    });
}
