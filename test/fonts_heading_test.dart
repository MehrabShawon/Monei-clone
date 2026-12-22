import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:monei/widgets.dart';

Future<void> loadFont(String family, String path) async {
  final bytes = await File(path).readAsBytes();
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.view(bytes.buffer)));
  await loader.load();
}

double textWidth(String text, String family) {
  final p = TextPainter(
    text: TextSpan(text: text,
        style: TextStyle(fontFamily: family, fontSize: 25,
            fontWeight: FontWeight.w500)),
    textDirection: TextDirection.ltr,
  )..layout();
  return p.width;
}

void main() {
  testWidgets('tab headings identical inset/size, Audiowide 25', (t) async {
    final tops = <Offset>[];
    for (final title in ['Statistics', 'Accounts', 'Settings']) {
      await t.pumpWidget(MaterialApp(home: Scaffold(
          body: SafeArea(child: Column(children: [TabHeading(title)])))));
      final f = find.text(title);
      tops.add(t.getTopLeft(f));
      final style = t.widget<Text>(f).style!;
      expect(style.fontFamily, XFonts.heading);
      expect(style.fontSize, 25);
    }
    expect(tops[0], tops[1]);
    expect(tops[1], tops[2]);
    expect(XFonts.base, 'GoogleSans');
    expect(XFonts.heading, 'Audiowide');
  });

  // v1.0.16 regression: bundled heading font was WOFF2, unparseable
  // by Flutter/Android, so headings silently fell back to Google
  // Sans while the style string still said Audiowide. Prove the
  // shipped font file actually shapes glyphs: Audiowide is much
  // wider than Google Sans at the same size.
  test('bundled Audiowide TTF really shapes heading glyphs', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadFont('Audiowide', 'assets/fonts/Audiowide.ttf');
    await loadFont('GoogleSans', 'assets/fonts/GoogleSans-Medium.ttf');
    for (final title in ['Statistics', 'Accounts', 'Settings']) {
      final aw = textWidth(title, 'Audiowide');
      final gs = textWidth(title, 'GoogleSans');
      // ignore: avoid_print
      print('$title Audiowide=${aw.toStringAsFixed(1)} '
          'GoogleSans=${gs.toStringAsFixed(1)}');
      expect(aw, greaterThan(gs * 1.15),
          reason: '$title must render in Audiowide, not fallback');
    }
  });

  testWidgets('heading golden (Audiowide glyphs)', (t) async {
    await t.runAsync(() async {
      await loadFont('Audiowide', 'assets/fonts/Audiowide.ttf');
      await loadFont('GoogleSans', 'assets/fonts/GoogleSans-Medium.ttf');
    });
    await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'GoogleSans'),
      home: const Scaffold(backgroundColor: Colors.black,
        body: SafeArea(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TabHeading('Statistics'),
            TabHeading('Accounts'),
            TabHeading('Settings'),
            Padding(padding: EdgeInsets.fromLTRB(18, 10, 8, 6),
              child: Text('Total balance',
                  style: TextStyle(fontFamily: 'Audiowide',
                      fontFamilyFallback: ['GoogleSans'],
                      fontSize: 15.5, color: Colors.white))),
          ])))));
    await expectLater(find.byType(Scaffold),
        matchesGoldenFile('goldens/heading_audiowide.png'));
  });
}
