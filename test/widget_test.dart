import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frame/core.dart';
import 'package:frame/main.dart';

void main() {
  group('core', () {
    test('fmtTime jam', () {
      expect(fmtTime(0), '00:00.0');
      expect(fmtTime(65.25), '01:05.3');
      expect(fmtTime(5400), '1:30:00.0');
    });
    test('batch estimate off-by-one + fps cap', () {
      expect(effInterval(0.1, 8, true), 0.125);
      expect(batchEstimate(30.9, effInterval(0.1, 8, true)), 248);
      expect(batchEstimate(30.9, effInterval(0.1, 8, false)), 309);
      expect(batchEstimate(2, 0.1), 20);
      expect(batchEstimate(0, 0.1), 0);
      expect(batchEstimate(0.04, 5), 1);
    });
    test('batch mode interpolasi filter + estimasi', () {
      // 8fps sumber, interval 0,1: unik 248, interpolasi 310 frame asli.
      expect(effIntervalMode(0.1, 8, 'unik'), 0.125);
      expect(effIntervalMode(0.1, 8, 'interpolasi'), 0.1);
      expect(batchEstimate(30.93, effIntervalMode(0.1, 8, 'interpolasi')), 310);
      final f = batchModeFilter('interpolasi', 0.1, 8);
      expect(f, contains('minterpolate=fps=10.000000'));
      expect(f, contains('mi_mode=mci'));
      expect(f, contains('mc_mode=aobmc'));
      expect(f, contains('me_mode=bidir'));
      expect(f, contains('vsbmc=1'));
      expect(f, contains('eof_action=pass'));
      // Target di bawah fps sumber: ora perlu sintesis.
      expect(batchModeFilter('interpolasi', 0.5, 30),
          'fps=2.000000:round=near:eof_action=pass');
      expect(batchModeFilter('unik', 0.1, 8),
          'fps=8.000000:round=near:eof_action=pass');
      expect(batchModeFilter('interval', 0.1, 8),
          'fps=10.000000:round=near:eof_action=pass');
      // Prefs: migrasi legacy + mode baru kesimpen.
      expect(parsePrefs({'batchUnique': false}, 'x').batchMode, 'interval');
      expect(parsePrefs({'batchMode': 'interpolasi'}, 'x').batchMode,
          'interpolasi');
      expect(parsePrefs({'batchMode': 'ngawur'}, 'x').batchMode, 'unik');
      final pj = prefsToJson(Prefs()..batchMode = 'interpolasi');
      expect(pj['batchMode'], 'interpolasi');
      expect(pj['batchUnique'], isFalse);
    });
    test('quality mapping sane', () {
      expect(qualityToQ(100), 2);
      expect(qualityToQ(95), 3);
      expect(qualityToQ(50), 16);
    });
    test('sanitize stem', () {
      expect(sanitizeStem('liburan%04d'), 'liburan_04d');
      expect(sanitizeStem('a/b:c*d'), 'a_b_c_d');
      expect(sanitizeStem('x' * 200).length, 80);
      expect(sanitizeStem(''), 'video');
    });
    test('probe anchor anti poisoning + start offset', () {
      const text = '''
Input #0, matroska, from 'x.mkv':
  Metadata:
    title           : 1920x1080 60 fps Duration: 09:09:09
  Duration: 00:00:07.00, start: 5.000000, bitrate: 1000 kb/s
  Stream #0:0: Video: h264, yuv420p, 640x360 [SAR 1:1 DAR 16:9], 30 fps, 30 tbr
  Stream #0:1: Audio: aac, 48000 Hz, stereo
''';
      final info = parseProbe(text)!;
      expect(info.duration, 2.0);
      expect(info.startOffset, 5.0);
      expect(info.width, 640);
      expect(info.fps, 30);
      expect(info.hasAudio, isTrue);
    });
    test('probe format ffmpeg asli [0x1](und) + title poisoning', () {
      // Sample asli ffmpeg -hide_banner -i (indent + id bracket sebelum bahasa).
      const text = '''
Input #0, mov,mp4,m4a,3gp,3g2,mj2, from 'VID-20261007-WA0060.mp4':
  Metadata:
    title           : Duration: 09:09:09 Stream #0:9: Video: 1920x1080
  Duration: 00:00:30.90, start: 0.000000, bitrate: 27 kb/s
  Stream #0:0[0x1](und): Video: h264 (High) (avc1 / 0x31637661), yuv420p(progressive), 192x144 [SAR 1:1 DAR 4:3], 22 kb/s, 8 fps, 8 tbr, 16384 tbn (default)
    Metadata:
      handler_name    : VideoHandler
  Stream #0:1[0x2](und): Audio: aac (LC) (mp4a / 0x6134706D), 48000 Hz, stereo, fltp, 128 kb/s (default)
''';
      final info = parseProbe(text)!;
      expect(info.duration, closeTo(30.9, 0.01));
      expect(info.streamIndex, 0);
      expect(info.width, 192);
      expect(info.height, 144);
      expect(info.fps, 8);
      expect(info.hasAudio, isTrue);
    });
    test('probe cover + rotasi + SAR', () {
      const text = '''
  Duration: 00:00:10.00, start: 0.000000, bitrate: 1000 kb/s
  Stream #0:0: Video: mjpeg, yuvj420p, 500x500, 90k tbr (attached pic)
  Stream #0:1: Video: h264, yuv420p, 720x480 [SAR 32:27 DAR 16:9], 25 fps
    Side data:
      displaymatrix: rotation of -90 degrees
''';
      final info = parseProbe(text)!;
      expect(info.streamIndex, 1);
      expect(info.rotation, 270);
      expect(info.dispW, 480);
      expect(info.dispH, 853);
    });
    test('probe HDR + audio-only ditolak', () {
      const hdr = '''
  Duration: 00:00:05.00, start: 0.000000
  Stream #0:0: Video: hevc, yuv420p10le, 1920x1080, 24 fps (bt2020nc/bt2020/smpte2084)
''';
      expect(parseProbe(hdr)!.isHdr, isTrue);
      const audioOnly = '''
  Duration: 00:03:00.00, start: 0.000000
  Stream #0:0: Audio: mp3, 44100 Hz, stereo
''';
      expect(parseProbe(audioOnly), isNull);
    });
    test('probe longgar: Duration N/A, disposition, offset bogus', () {
      const na = '''
Input #0, matroska,webm, from 'x.mkv':
  Duration: N/A, start: 0.000000, bitrate: N/A
  Stream #0:0(und) (default): Video: h264 (High), yuv420p, 1280x720, 30 fps
''';
      final info = parseProbe(na)!;
      expect(info.duration, 0); // caller estimasi via decode null
      expect(info.width, 1280);
      expect(info.withDuration(12.5).duration, 12.5);
      const bogus = '''
  Duration: 00:00:05.00, start: 99.000000, bitrate: 100 kb/s
  Stream #0:0[0x1](und): Video: h264, yuv420p, 640x360, 30 fps
''';
      expect(parseProbe(bogus)!.duration, 5.0);
      const alt = '''
  Duration: 30.92 s, bitrate: 27 kb/s
  Stream #0:0: Video: h264, yuv420p, 192x144, 8 fps
''';
      expect(parseProbe(alt)!.duration, closeTo(30.92, 0.01));
    });
    test('probe CRLF Windows: stderr log user VID-20261007-WA0060', () {
      // Exact stderr dari diagnostik.log user, line ending CRLF.
      const crlf = "Input #0, mov,mp4,m4a,3gp,3g2,mj2, from "
          "'C:\\Users\\User\\Videos\\VID-20261007-WA0060.mp4':\r\n"
          "  Metadata:\r\n"
          "    major_brand     : isom\r\n"
          "  Duration: 00:00:30.93, start: 0.000000, bitrate: 67 kb/s\r\n"
          "  Stream #0:0[0x1](eng): Video: h264 (High) (avc1 / 0x31637661), "
          "yuv420p(progressive), 192x144 [SAR 1:1 DAR 4:3], 33 kb/s, "
          "8 fps, 8 tbr, 90k tbn (default)\r\n"
          "  Stream #0:1[0x2](eng): Audio: aac (HE-AACv2) "
          "(mp4a / 0x6134706D), 44100 Hz, stereo, fltp, 32 kb/s (default)\r\n"
          "At least one output file must be specified\r\n";
      final info = parseProbe(crlf)!;
      expect(info.duration, closeTo(30.93, 0.01));
      expect(info.width, 192);
      expect(info.height, 144);
      expect(info.fps, 8);
      expect(info.hasAudio, isTrue);
      expect(parseDuration(crlf), closeTo(30.93, 0.01));
    });
    test('prefs per-field fallback', () {
      final p = parsePrefs(
          {'quality': '95', 'interval': 999, 'dark': true, 'gpuMode': 'x'},
          r'C:\out');
      expect(p.dark, isTrue);
      expect(p.themeMode, 'gelap'); // migrasi legacy dark
      expect(parsePrefs({'themeMode': 'sistem'}, 'x').themeMode, 'sistem');
      expect(parsePrefs({'themeMode': 'x'}, 'x').themeMode, 'terang');
      expect(p.quality, 95);
      expect(p.interval, 0.1);
      expect(p.gpuMode, 'auto');
      expect(p.outDir, r'C:\out');
      final p2 = parsePrefs({'interval': 0.5, 'batchUnique': false}, 'x');
      expect(p2.interval, 0.5);
      expect(p2.batchUnique, isFalse);
    });
    test('crop ratio + pixels', () {
      final r = cropForRatio(4 / 5, 1920, 1080);
      final px = cropPixels(r, 1920, 1080);
      expect(px.w / px.h, closeTo(4 / 5, 0.01));
      expect(px.x + px.w, lessThanOrEqualTo(1920));
      expect(px.y + px.h, lessThanOrEqualTo(1080));
      final sq = cropPixels(cropForRatio(1, 800, 600), 800, 600);
      expect(sq.w, sq.h);
      final clamped =
          cropPixels(const CropRect(0.95, 0.95, 0.5, 0.5), 100, 100);
      expect(clamped.x + clamped.w, lessThanOrEqualTo(100));
      expect(clamped.w, greaterThanOrEqualTo(2));
    });
    test('history parse tahan rusak', () {
      final h = parseHistory([
        {
          'ts': 1,
          'kind': 'Convert',
          'input': 'a.mp4',
          'output': 'o',
          'status': 'selesai'
        },
        {'rusak': true},
        'bukan map',
        {'ts': 2, 'kind': 'Cut Video', 'input': 'b.mp4'},
      ]);
      expect(h.length, 2);
      expect(h.first.kind, 'Convert');
      expect(h.last.status, 'selesai');
      expect(parseHistory('x'), isEmpty);
    });
  });

  testWidgets('sidebar 7 page + navigasi', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const FrameApp());
    expect(find.text('Frame'), findsOneWidget);
    expect(find.byTooltip('Collapse sidebar'), findsOneWidget);
    expect(find.byTooltip('Dark mode'), findsOneWidget);
    expect(find.text('Open Video'), findsNothing);
    expect(find.text('Exports, last 14 days'), findsOneWidget);
    for (final label in [
      'Home',
      'Convert MP4 → PNG',
      'Cut Video',
      'Crop Image',
      'Queue',
      'History',
      'Settings'
    ]) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    await tester.tap(find.text('Convert MP4 → PNG').first);
    await tester.pump();
    expect(find.text('Convert MP4 to PNG'), findsOneWidget);
    expect(find.text('Save Frame'), findsOneWidget);
    expect(find.text('Extract Batch'), findsOneWidget);
    expect(find.byTooltip('Unique frames'), findsOneWidget);
    expect(find.text('0.1'), findsOneWidget);
    expect(find.text('Format'), findsOneWidget);
    await tester.tap(find.text('Crop Image').first);
    await tester.pump();
    expect(find.text('Open Image'), findsOneWidget);
    expect(find.text('4:5'), findsOneWidget);
    await tester.tap(find.text('Settings').first);
    await tester.pump();
    expect(find.text('Theme, folder, performance, diagnostics.'), findsOneWidget);
    expect(find.textContaining('Light'), findsWidgets);
    expect(find.text('System'), findsOneWidget);
    expect(find.text('Clear'), findsOneWidget);
  });

  testWidgets('text scaling 200%', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(2)),
      child: FrameApp(),
    ));
    await tester.pump();
    expect(find.text('Frame'), findsOneWidget);
  });

  test('uniqueCandidateName suffix sebelum ekstensi', () {
    expect(uniqueCandidateName('frames-unik', 1), 'frames-unik');
    expect(uniqueCandidateName('frames-unik', 2), 'frames-unik (2)');
    expect(uniqueCandidateName('video-potong.mp4', 3), 'video-potong (3).mp4');
  });

  test('renameToUnique folder final sudah ada -> geser (2), lama utuh',
      () async {
    final tmp = await Directory.systemTemp.createTemp('frame-test');
    addTearDown(() => tmp.delete(recursive: true));
    // Folder final hasil batch sebelumnya sudah ada + isinya.
    final existing = Directory('${tmp.path}/VID-frames-unik')..createSync();
    File('${existing.path}/frame-0001.png').writeAsStringSync('lama');
    // Partial batch baru.
    final partial = Directory('${tmp.path}/VID-frames-unik.partial')
      ..createSync();
    File('${partial.path}/frame-0001.png').writeAsStringSync('baru');
    File('${partial.path}/frame-0002.png').writeAsStringSync('baru2');
    final out = await renameToUnique(partial.path, tmp.path, 'VID-frames-unik',
        isDir: true, sep: Platform.pathSeparator);
    final sep = Platform.pathSeparator;
    expect(out, '${tmp.path}${sep}VID-frames-unik (2)');
    expect(File('$out${sep}frame-0002.png').readAsStringSync(), 'baru2');
    expect(File('${existing.path}/frame-0001.png').readAsStringSync(), 'lama');
    expect(partial.existsSync(), isFalse);
  });

  test('renameToUnique file final sudah ada -> geser (2)', () async {
    final tmp = await Directory.systemTemp.createTemp('frame-test');
    addTearDown(() => tmp.delete(recursive: true));
    File('${tmp.path}/video-potong.mp4').writeAsStringSync('lama');
    final partial = File('${tmp.path}/video-potong.partial.mp4')
      ..writeAsStringSync('baru');
    final out = await renameToUnique(partial.path, tmp.path, 'video-potong.mp4',
        sep: Platform.pathSeparator);
    expect(out, '${tmp.path}${Platform.pathSeparator}video-potong (2).mp4');
    expect(File(out).readAsStringSync(), 'baru');
    expect(File('${tmp.path}/video-potong.mp4').readAsStringSync(), 'lama');
  });
}
