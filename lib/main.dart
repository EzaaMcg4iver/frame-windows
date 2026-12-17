// ignore_for_file: deprecated_member_use
// ConkFrame v0.4.0 Flutter Windows — layout no.5 Dark Filmstrip,
// logo no.3 Crop Scissors (preview 2026-12-17, pilihan user).
// Topbar brand+tab pill, preview gede, filmstrip 10 thumbnail asli,
// timeline, dock kontrol. Mono hitam/putih, tema terang inversi.
// ffmpeg.exe wajib sebelahan ConkFrame.exe (installer yang masang).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const kVersion = '0.4.0';
const kVersionCode = 4;
const kManifestUrl = 'https://conk-ecosystem.vercel.app/conkframe/version.json';

void main() => runApp(const ConkFrameApp());

class ConkFrameApp extends StatelessWidget {
  const ConkFrameApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ConkFrame',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Inter', useMaterial3: true),
      home: const HomePage(),
    );
  }
}

// Token warna preview no.5 (dark) + inversi mono (terang).
class T {
  final bool dark;
  const T(this.dark);
  Color get bg => dark ? const Color(0xFF0A0A0A) : Colors.white;
  Color get barBorder => dark ? const Color(0xFF222222) : const Color(0xFFE5E5E5);
  Color get tabs => dark ? const Color(0xFF1C1C1C) : const Color(0xFFEEEEEE);
  Color get tabText => dark ? const Color(0xFF999999) : const Color(0xFF666666);
  Color get activeBg => dark ? Colors.white : const Color(0xFF111111);
  Color get activeText => dark ? Colors.black : Colors.white;
  Color get text => dark ? const Color(0xFFF2F2F2) : const Color(0xFF111111);
  Color get muted => const Color(0xFF888888);
  Color get btn => dark ? const Color(0xFF1C1C1C) : const Color(0xFFF2F2F2);
  Color get btnBorder => dark ? const Color(0xFF2C2C2C) : const Color(0xFFDDDDDD);
  Color get chip => dark ? const Color(0xFF1E1E1E) : const Color(0xFFEEEEEE);
  Color get chipText => dark ? const Color(0xFFCCCCCC) : const Color(0xFF333333);
  Color get dock => dark ? const Color(0xFF141414) : const Color(0xFFF6F6F6);
  Color get dockBorder => dark ? const Color(0xFF242424) : const Color(0xFFE5E5E5);
  Color get track => dark ? const Color(0xFF333333) : const Color(0xFFDDDDDD);
  Color get fill => dark ? Colors.white : const Color(0xFF111111);
  Color get emptyBg => dark ? const Color(0xFF111111) : const Color(0xFFF6F6F6);
}

String fmtTime(double t) {
  t = math.max(0, t);
  final m = (t / 60).floor();
  final s = t - m * 60;
  return '${m.toString().padLeft(2, '0')}:${s.toStringAsFixed(1).padLeft(4, '0')}';
}

String fmtDur(double t) => math.max(0, t).toStringAsFixed(1).replaceAll('.', ',');

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const _dropChannel = MethodChannel('conkframe/drop');

  bool dark = true;
  int menu = 0; // 0 Ambil Frame, 1 Potong Video
  String? file;
  String fileName = '';
  String fileMeta = '';
  double duration = 0, pos = 0;
  double batchStart = 0, batchEnd = 0, interval = 0.1;
  double cutStart = 0, cutEnd = 0;
  bool formatPng = true, cutFast = false, busy = false, playing = false;
  double quality = 95;
  String outDir = '';
  String status = 'Siap. Buka video MP4 dulu bang.';
  Uint8List? previewBytes;
  List<Uint8List> strip = const [];
  Timer? _playTimer, _previewDebounce;
  int _previewGen = 0, _stripGen = 0;

  T get t => T(dark);
  bool get hasFile => file != null;
  double get frac => duration > 0 ? (pos / duration).clamp(0, 1) : 0;
  int get stripActive => duration > 0 ? math.min(9, (frac * 10).floor()) : -1;
  int get batchEst => interval > 0 && batchEnd > batchStart
      ? ((batchEnd - batchStart) / interval).floor() + 1
      : 0;
  String get batchLabel => 'Full video  •  estimasi ±$batchEst frame';
  String get cutLabel =>
      'Mulai ${fmtTime(cutStart)}  •  Selesai ${fmtTime(cutEnd)}  •  durasi ${fmtDur(cutEnd - cutStart)} dtk';

  String get _ffmpeg {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    for (final name in ['ffmpeg.exe', 'ffmpeg']) {
      final p = '$exeDir${Platform.pathSeparator}$name';
      if (File(p).existsSync()) return p;
    }
    return Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';
  }

  File get _themeFile {
    final appdata = Platform.environment['APPDATA'];
    if (appdata != null) return File('$appdata\\ConkFrame\\theme.txt');
    return File('${Platform.environment['HOME']}/.config/conkframe/theme.txt');
  }

  @override
  void initState() {
    super.initState();
    final profile = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? '.';
    outDir = '$profile${Platform.pathSeparator}Pictures${Platform.pathSeparator}ConkFrame';
    try {
      dark = _themeFile.readAsStringSync().trim() != 'terang';
    } catch (_) {
      dark = true; // default Dark Filmstrip no.5
    }
    _dropChannel.setMethodCallHandler((call) async {
      if (call.method == 'droppedFile' && call.arguments is String) {
        _loadPath(call.arguments as String);
      }
    });
    // Cek update diam-diam pas buka; dialog cuma kalau ada yang lebih baru.
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkUpdate(silent: true));
  }

  @override
  void dispose() {
    _playTimer?.cancel();
    _previewDebounce?.cancel();
    super.dispose();
  }

  void _setStatus(String s) {
    if (mounted) setState(() => status = s);
  }

  Future<ProcessResult> _runFfmpeg(List<String> args) async {
    try {
      return await Process.run(_ffmpeg, args);
    } catch (e) {
      throw 'ffmpeg ga ketemu / gagal jalan ($e). Taruh ffmpeg.exe di folder yang sama dengan ConkFrame.exe.';
    }
  }

  Future<void> _ffmpegOk(List<String> args) async {
    final r = await _runFfmpeg(args);
    if (r.exitCode != 0) {
      final lines = (r.stderr as String).trim().split('\n');
      throw lines.length <= 3 ? lines.join(' ') : lines.sublist(lines.length - 3).join(' ');
    }
  }

  // ---------- buka video ----------
  Future<String?> _pickFile() async {
    if (!Platform.isWindows) return null;
    const script = r'''
Add-Type -AssemblyName System.Windows.Forms
$d = New-Object System.Windows.Forms.OpenFileDialog
$d.Title = 'Buka Video'
$d.Filter = 'Video|*.mp4;*.mov;*.mkv;*.webm;*.avi;*.m4v|Semua file|*.*'
if ($d.ShowDialog() -eq 'OK') { [Console]::Out.Write($d.FileName) }
''';
    final r = await Process.run('powershell.exe',
        ['-NoProfile', '-STA', '-WindowStyle', 'Hidden', '-Command', script]);
    final out = (r.stdout as String).trim();
    return out.isEmpty ? null : out;
  }

  Future<String?> _pickFolder() async {
    if (!Platform.isWindows) return null;
    const script = r'''
Add-Type -AssemblyName System.Windows.Forms
$d = New-Object System.Windows.Forms.FolderBrowserDialog
$d.Description = 'Folder Simpan'
if ($d.ShowDialog() -eq 'OK') { [Console]::Out.Write($d.SelectedPath) }
''';
    final r = await Process.run('powershell.exe',
        ['-NoProfile', '-STA', '-WindowStyle', 'Hidden', '-Command', script]);
    final out = (r.stdout as String).trim();
    return out.isEmpty ? null : out;
  }

  Future<void> _openFile() async {
    final picked = await _pickFile();
    if (picked != null) _loadPath(picked);
  }

  Future<void> _loadPath(String path) async {
    final ext = path.split('.').last.toLowerCase();
    if (!['mp4', 'mov', 'mkv', 'webm', 'avi', 'm4v'].contains(ext)) {
      _setStatus('File itu bukan video MP4/MOV/MKV/WEBM/AVI/M4V bang.');
      return;
    }
    setState(() {
      busy = true;
      status = 'Membaca video…';
    });
    try {
      final r = await _runFfmpeg(['-hide_banner', '-i', path]);
      final text = r.stderr as String;
      var dur = 0.0;
      var w = 0, h = 0;
      for (final line in text.split('\n')) {
        final di = line.indexOf('Duration:');
        if (di >= 0) {
          final part = line.substring(di + 9).split(',').first.trim().split(':');
          if (part.length == 3) {
            dur = (double.tryParse(part[0].trim()) ?? 0) * 3600 +
                (double.tryParse(part[1].trim()) ?? 0) * 60 +
                (double.tryParse(part[2].trim()) ?? 0);
          }
        }
        if (line.contains('Video:')) {
          for (final tok in line.split(RegExp(r'[,\s]'))) {
            final m = RegExp(r'^(\d+)x(\d+)$').firstMatch(tok.trim());
            if (m != null) {
              final ww = int.parse(m.group(1)!), hh = int.parse(m.group(2)!);
              if (ww >= 16 && hh >= 16) {
                w = ww;
                h = hh;
              }
            }
          }
        }
      }
      if (dur <= 0) throw 'Durasi video ga kebaca. File-nya beneran video MP4?';
      if (!mounted) return;
      setState(() {
        file = path;
        fileName = path.split(Platform.pathSeparator).last;
        fileMeta = '$w×$h  •  ${fmtDur(dur)} dtk';
        duration = dur;
        pos = 0;
        batchStart = 0;
        batchEnd = dur;
        cutStart = 0;
        cutEnd = dur;
        previewBytes = null;
        strip = const [];
        playing = false;
        busy = false;
        status = 'Video kebuka. Geser slider, presisi 0,1 detik.';
      });
      _requestPreview();
      _requestStrip(path, dur);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          status = 'Gagal: $e';
        });
      }
    }
  }

  // ---------- preview + filmstrip ----------
  void _requestPreview() {
    final f = file;
    if (f == null) return;
    final gen = ++_previewGen;
    final at = pos;
    _previewDebounce?.cancel();
    _previewDebounce = Timer(const Duration(milliseconds: 220), () async {
      if (gen != _previewGen) return;
      final tmp = '${Directory.systemTemp.path}${Platform.pathSeparator}conkframe-preview-$gen.jpg';
      try {
        await _ffmpegOk([
          '-hide_banner', '-loglevel', 'error',
          '-ss', at.toStringAsFixed(3), '-i', f,
          '-frames:v', '1', '-vf', 'scale=960:-2', '-q:v', '3', '-y', tmp,
        ]);
        final bytes = await File(tmp).readAsBytes();
        if (gen == _previewGen && mounted) setState(() => previewBytes = bytes);
      } catch (_) {}
    });
  }

  Future<void> _requestStrip(String f, double dur) async {
    final gen = ++_stripGen;
    final imgs = <Uint8List>[];
    for (var i = 0; i < 10; i++) {
      if (gen != _stripGen) return;
      final at = dur * (i + 0.5) / 10;
      final tmp = '${Directory.systemTemp.path}${Platform.pathSeparator}conkframe-strip-$gen-$i.jpg';
      try {
        await _ffmpegOk([
          '-hide_banner', '-loglevel', 'error',
          '-ss', at.toStringAsFixed(3), '-i', f,
          '-frames:v', '1', '-vf', 'scale=320:-2', '-q:v', '4', '-y', tmp,
        ]);
        imgs.add(await File(tmp).readAsBytes());
      } catch (_) {
        return;
      }
    }
    if (gen == _stripGen && mounted && imgs.length == 10) {
      setState(() => strip = imgs);
    }
  }

  void _seek(double v) {
    setState(() => pos = ((v * 10).round() / 10).clamp(0, math.max(0, duration)));
    _requestPreview();
  }

  void _togglePlay() {
    if (!hasFile) return;
    setState(() => playing = !playing);
    _playTimer?.cancel();
    if (playing) {
      _playTimer = Timer.periodic(const Duration(milliseconds: 120), (_) {
        if (pos + 0.1 >= duration) {
          _playTimer?.cancel();
          setState(() => playing = false);
          _seek(duration);
        } else {
          _seek(pos + 0.1);
        }
      });
    }
  }

  // ---------- extractor / cutter ----------
  String _uniquePath(String dir, String stem, String ext) {
    var p = '$dir${Platform.pathSeparator}$stem.$ext';
    var n = 2;
    while (File(p).existsSync()) {
      p = '$dir${Platform.pathSeparator}$stem ($n).$ext';
      n++;
    }
    return p;
  }

  String get _stem =>
      fileName.contains('.') ? fileName.substring(0, fileName.lastIndexOf('.')) : fileName;
  int get _q => (17 - (quality - 50) / 50 * 15).round().clamp(2, 15);

  Future<void> _saveFrame() async {
    final f = file;
    if (f == null) return;
    final ext = formatPng ? 'png' : 'jpg';
    await Directory(outDir).create(recursive: true);
    final out = _uniquePath(outDir,
        '$_stem-frame-${fmtTime(pos).replaceAll(':', '-').replaceAll('.', '_')}', ext);
    setState(() {
      busy = true;
      status = 'Menyimpan frame ${ext.toUpperCase()}…';
    });
    try {
      await _ffmpegOk([
        '-hide_banner', '-loglevel', 'error',
        '-ss', pos.toStringAsFixed(3), '-i', f, '-frames:v', '1',
        if (!formatPng) ...['-q:v', '$_q'],
        '-y', out,
      ]);
      _setStatus('Frame kesimpan: $out');
    } catch (e) {
      _setStatus('Gagal simpan frame: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _saveBatch() async {
    final f = file;
    if (f == null) return;
    if (batchEnd <= batchStart) {
      _setStatus('Rentang batch kosong.');
      return;
    }
    final count = batchEst;
    if (count > 5000) {
      _setStatus('Kebanyakan: $count frame. Naikin interval / pendekin rentang.');
      return;
    }
    final ext = formatPng ? 'png' : 'jpg';
    final base =
        '$_stem-frames-${fmtTime(batchStart).replaceAll(':', '-').replaceAll('.', '_')}-tiap${fmtDur(interval).replaceAll(',', '_')}dtk';
    var folder = '$outDir${Platform.pathSeparator}$base';
    var n = 2;
    while (Directory(folder).existsSync()) {
      folder = '$outDir${Platform.pathSeparator}$base ($n)';
      n++;
    }
    await Directory(folder).create(recursive: true);
    setState(() {
      busy = true;
      status = 'Mengambil ±$count frame, tiap ${fmtDur(interval)} dtk…';
    });
    try {
      await _ffmpegOk([
        '-hide_banner', '-loglevel', 'error',
        '-ss', batchStart.toStringAsFixed(3), '-to', batchEnd.toStringAsFixed(3),
        '-i', f, '-vf', 'fps=${(1 / interval).toStringAsFixed(6)}',
        if (!formatPng) ...['-q:v', '$_q'],
        '-y', '$folder${Platform.pathSeparator}frame-%04d.$ext',
      ]);
      _setStatus('Batch kesimpan di: $folder');
    } catch (e) {
      _setStatus('Gagal batch: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _doCut() async {
    final f = file;
    if (f == null) return;
    if (cutEnd <= cutStart) {
      _setStatus('Rentang potong kosong. Set Mulai & Selesai dulu.');
      return;
    }
    await Directory(outDir).create(recursive: true);
    final out = _uniquePath(
        outDir,
        '$_stem-potong-${fmtTime(cutStart).replaceAll(':', '-').replaceAll('.', '_')}-${fmtTime(cutEnd).replaceAll(':', '-').replaceAll('.', '_')}',
        'mp4');
    setState(() {
      busy = true;
      status = cutFast
          ? 'Memotong (cepat, tanpa re-encode)…'
          : 'Memotong akurat (re-encode, bisa agak lama)…';
    });
    try {
      await _ffmpegOk([
        '-hide_banner', '-loglevel', 'error',
        '-ss', cutStart.toStringAsFixed(3), '-to', cutEnd.toStringAsFixed(3),
        '-i', f,
        if (cutFast) ...['-c', 'copy', '-avoid_negative_ts', 'make_zero']
        else ...[
          '-c:v', 'libx264', '-preset', 'medium', '-crf', '18',
          '-c:a', 'aac', '-b:a', '192k', '-movflags', '+faststart',
        ],
        '-y', out,
      ]);
      _setStatus('Video kepotong: $out');
    } catch (e) {
      _setStatus('Gagal potong: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // ---------- updater ----------
  Future<void> _checkUpdate({bool silent = false}) async {
    try {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final req = await client.getUrl(Uri.parse(kManifestUrl));
      final res = await req.close();
      if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
      final body = await res.transform(utf8.decoder).join();
      client.close();
      final m = jsonDecode(body) as Map<String, dynamic>;
      final code = (m['versionCode'] as num?)?.toInt() ?? 0;
      final version = m['version']?.toString() ?? '';
      final url = m['installerUrl']?.toString() ?? m['apkUrl']?.toString() ?? '';
      final notes = m['notes']?.toString() ?? '';
      if (!mounted) return;
      if (code > kVersionCode) {
        _showUpdateDialog(version, url, notes);
      } else if (!silent) {
        _setStatus('Udah paling baru bang (v$kVersion).');
      }
    } catch (e) {
      if (!silent) _setStatus('Gagal cek update: $e');
    }
  }

  void _showUpdateDialog(String version, String url, String notes) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: t.dock,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Update ConkFrame v$version',
            style: TextStyle(color: t.text, fontWeight: FontWeight.w800, fontSize: 17)),
        content: Text(
          notes.isEmpty
              ? 'Versi baru v$version tersedia (sekarang v$kVersion). Download & install sekarang?'
              : '$notes\n\nDownload & install sekarang?',
          style: TextStyle(color: t.muted, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Nanti', style: TextStyle(color: t.muted)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: t.activeBg, foregroundColor: t.activeText),
            onPressed: url.isEmpty
                ? null
                : () {
                    Navigator.pop(ctx);
                    _downloadUpdate(url, version);
                  },
            child: const Text('Download & install'),
          ),
        ],
      ),
    );
  }

  Future<void> _downloadUpdate(String url, String version) async {
    setState(() {
      busy = true;
      status = 'Download update v$version… 0%';
    });
    try {
      final client = HttpClient();
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close();
      if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
      final total = res.contentLength;
      final out = File(
          '${Directory.systemTemp.path}${Platform.pathSeparator}ConkFrame-Setup-v$version.exe');
      final sink = out.openWrite();
      var got = 0;
      await for (final chunk in res) {
        got += chunk.length;
        sink.add(chunk);
        if (total > 0 && mounted) {
          _setStatus('Download update v$version… ${(got / total * 100).round()}%');
        }
      }
      await sink.close();
      client.close();
      _setStatus('Update ke-download, installer dibuka. ConkFrame ditutup ya bang.');
      await Process.start(out.path, [], mode: ProcessStartMode.detached);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      exit(0);
    } catch (e) {
      _setStatus('Gagal download update: $e');
      if (mounted) setState(() => busy = false);
    }
  }

  // ---------- UI pieces ----------
  Widget _pillBtn(String label, IconData icon, VoidCallback? onTap,
      {bool primary = false, bool small = false, double? width}) {
    final enabled = onTap != null;
    return SizedBox(
      width: width,
      height: small ? 32 : 36,
      child: Material(
        color: !enabled
            ? (dark ? const Color(0xFF2B2B2B) : const Color(0xFFE7E7E7))
            : (primary ? t.activeBg : t.btn),
        shape: StadiumBorder(
            side: primary ? BorderSide.none : BorderSide(color: t.btnBorder)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon,
                  size: 15,
                  color: !enabled
                      ? const Color(0xFF777777)
                      : (primary ? t.activeText : t.text)),
              const SizedBox(width: 6),
              Text(label,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: !enabled
                          ? const Color(0xFF777777)
                          : (primary ? t.activeText : t.text))),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _chip(String label, bool active, VoidCallback onTap,
      {IconData? icon, bool small = false, double? width}) {
    return SizedBox(
      width: width,
      height: small ? 30 : 34,
      child: Material(
        color: active ? t.activeBg : t.chip,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: small ? 10 : 13),
            child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              if (icon != null) ...[
                Icon(icon, size: 13, color: active ? t.activeText : t.chipText),
                const SizedBox(width: 5),
              ],
              Text(label,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: active ? t.activeText : t.chipText)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _tab(String label, IconData icon, int idx) {
    final active = menu == idx;
    return Expanded(
      child: Material(
        color: active ? t.activeBg : Colors.transparent,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => setState(() => menu = idx),
          child: SizedBox(
            height: 34,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 16, color: active ? t.activeText : t.tabText),
              const SizedBox(width: 5),
              Text(label,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: active ? t.activeText : t.tabText)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _circleBtn(IconData icon, VoidCallback onTap, String tip) {
    return Tooltip(
      message: tip,
      child: Material(
        color: t.btn,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
              width: 34, height: 34, child: Icon(icon, size: 18, color: t.text)),
        ),
      ),
    );
  }

  SliderThemeData get _sliderTheme => SliderThemeData(
        trackHeight: 5,
        activeTrackColor: t.fill,
        inactiveTrackColor: t.track,
        thumbColor: t.fill,
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: t.bg,
      body: Column(children: [
        // ================= TOPBAR no.5 =================
        Container(
          height: 58,
          decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: t.barBorder))),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(children: [
            Image.asset(
                dark ? 'assets/conkframe-logo-white.png' : 'assets/conkframe-logo-black.png',
                width: 30, height: 30),
            const SizedBox(width: 7),
            Text('ConkFrame',
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w800, color: t.text)),
            const SizedBox(width: 10),
            Container(
              width: 292,
              height: 36,
              padding: const EdgeInsets.all(4),
              decoration:
                  BoxDecoration(color: t.tabs, borderRadius: BorderRadius.circular(18)),
              child: Row(children: [
                _tab('Ambil Frame', Icons.center_focus_weak, 0),
                const SizedBox(width: 4),
                _tab('Potong Video', Icons.content_cut, 1),
              ]),
            ),
            const Spacer(),
            if (hasFile)
              Flexible(
                child: Text('$fileName  •  $fileMeta',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: t.muted)),
              ),
            const SizedBox(width: 10),
            _circleBtn(Icons.system_update_alt, () => _checkUpdate(), 'Cek update'),
            const SizedBox(width: 10),
            _circleBtn(dark ? Icons.light_mode : Icons.dark_mode, () {
              setState(() => dark = !dark);
              try {
                _themeFile.parent.createSync(recursive: true);
                _themeFile.writeAsStringSync(dark ? 'gelap' : 'terang');
              } catch (_) {}
            }, dark ? 'Mode Terang' : 'Mode Gelap'),
            const SizedBox(width: 10),
            _pillBtn('Buka MP4', Icons.file_upload_outlined, _openFile,
                primary: true, width: 118),
          ]),
        ),

        // ================= MAIN =================
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // Preview gede
              Expanded(
                child: GestureDetector(
                  onTap: hasFile ? null : _openFile,
                  child: Container(
                    decoration: BoxDecoration(
                      color: previewBytes != null ? Colors.black : t.emptyBg,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(fit: StackFit.expand, children: [
                      if (previewBytes != null)
                        Image.memory(previewBytes!, fit: BoxFit.contain, gaplessPlayback: true)
                      else
                        Center(
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            Image.asset(
                                dark
                                    ? 'assets/conkframe-logo-white.png'
                                    : 'assets/conkframe-logo-black.png',
                                width: 72, height: 72),
                            const SizedBox(height: 8),
                            Text(hasFile ? 'Memuat preview…' : 'Belum ada video',
                                style: TextStyle(
                                    fontSize: 17, fontWeight: FontWeight.w800, color: t.text)),
                            const SizedBox(height: 8),
                            Text(
                                hasFile
                                    ? 'Sebentar bang, frame lagi diambil'
                                    : 'Klik area ini buat pilih video\natau drag & drop file ke sini',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 12, color: t.muted)),
                          ]),
                        ),
                      if (hasFile)
                        Positioned(
                          left: 12, bottom: 12,
                          child: Container(
                            width: 172, height: 32,
                            decoration: BoxDecoration(
                                color: Colors.black.withOpacity(0.65),
                                borderRadius: BorderRadius.circular(16)),
                            alignment: Alignment.center,
                            child: Text('${fmtTime(pos)} / ${fmtTime(duration)}',
                                style: const TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                          ),
                        ),
                      if (hasFile)
                        Positioned(
                          right: 12, bottom: 12,
                          child: Material(
                            color: Colors.white,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: _togglePlay,
                              child: SizedBox(
                                width: 34, height: 34,
                                child: Icon(playing ? Icons.pause : Icons.play_arrow,
                                    size: 18, color: const Color(0xFF111111)),
                              ),
                            ),
                          ),
                        ),
                    ]),
                  ),
                ),
              ),
              const SizedBox(height: 11),

              // Filmstrip
              SizedBox(
                height: 32,
                child: LayoutBuilder(builder: (context, c) {
                  return GestureDetector(
                    onTapDown: hasFile
                        ? (d) => _seek((d.localPosition.dx / c.maxWidth).clamp(0, 1) * duration)
                        : null,
                    child: Stack(clipBehavior: Clip.none, children: [
                      Row(children: [
                        for (var i = 0; i < 10; i++) ...[
                          if (i > 0) const SizedBox(width: 5),
                          Expanded(
                            child: Opacity(
                              opacity: strip.length == 10
                                  ? (i == stripActive ? 1 : 0.55)
                                  : 0.35,
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(6),
                                  border: i == stripActive && strip.length == 10
                                      ? Border.all(color: t.fill, width: 2)
                                      : null,
                                  gradient: strip.length == 10
                                      ? null
                                      : const LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [Color(0xFF9DB3C8), Color(0xFF6D7F63)]),
                                  image: strip.length == 10
                                      ? DecorationImage(
                                          image: MemoryImage(strip[i]), fit: BoxFit.cover)
                                      : null,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ]),
                      if (hasFile)
                        Positioned(
                          left: frac * (c.maxWidth - 3),
                          top: -3, bottom: -3,
                          child: Container(
                            width: 3,
                            decoration: BoxDecoration(
                                color: t.fill, borderRadius: BorderRadius.circular(2)),
                          ),
                        ),
                    ]),
                  );
                }),
              ),
              const SizedBox(height: 11),

              // Timeline
              Row(children: [
                Text(fmtTime(pos),
                    style: TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w700, color: t.muted)),
                Expanded(
                  child: SliderTheme(
                    data: _sliderTheme,
                    child: Slider(
                      min: 0,
                      max: math.max(duration, 0.1),
                      value: pos.clamp(0, math.max(duration, 0.1)),
                      onChanged: hasFile
                          ? (v) {
                              if (playing) _togglePlay();
                              _seek(v);
                            }
                          : null,
                    ),
                  ),
                ),
                Text(fmtTime(duration),
                    style: TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w700, color: t.muted)),
              ]),
              const SizedBox(height: 11),

              // Dock kontrol
              Container(
                decoration: BoxDecoration(
                  color: t.dock,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: t.dockBorder),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                child: menu == 0 ? _frameDock() : _cutDock(),
              ),
              const SizedBox(height: 11),

              // Status + folder
              Row(children: [
                Expanded(
                  child: Text('${busy ? '⏳ ' : '● '}$status',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: t.muted)),
                ),
                InkWell(
                  onTap: () async {
                    final picked = await _pickFolder();
                    if (picked != null) {
                      setState(() => outDir = picked);
                      _setStatus('Folder simpan diganti.');
                    }
                  },
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.folder_outlined, size: 14, color: t.muted),
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: Text(outDir,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: t.muted)),
                    ),
                  ]),
                ),
              ]),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _frameDock() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        _chip('PNG', formatPng, () => setState(() => formatPng = true), width: 64),
        const SizedBox(width: 7),
        _chip('JPG', !formatPng, () => setState(() => formatPng = false), width: 64),
        const SizedBox(width: 7),
        if (formatPng)
          Text('Kualitas ${quality.round()}%',
              style: TextStyle(fontSize: 11, color: t.muted))
        else
          SizedBox(
            width: 210,
            child: Row(children: [
              Text('Kualitas ${quality.round()}%',
                  style: TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w700, color: t.muted)),
              Expanded(
                child: SliderTheme(
                  data: _sliderTheme,
                  child: Slider(
                    min: 50, max: 100, value: quality,
                    onChanged: (v) => setState(() => quality = v),
                  ),
                ),
              ),
            ]),
          ),
        const Spacer(),
        _pillBtn('Simpan Frame', Icons.image_outlined,
            hasFile && !busy ? _saveFrame : null, primary: true, width: 152),
      ]),
      const SizedBox(height: 9),
      Row(children: [
        Text('Batch tiap',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: t.muted)),
        const SizedBox(width: 7),
        _chip('0,1', interval == 0.1, () => setState(() => interval = 0.1),
            small: true, width: 52),
        const SizedBox(width: 7),
        _chip('0,5', interval == 0.5, () => setState(() => interval = 0.5),
            small: true, width: 52),
        const SizedBox(width: 7),
        _chip('1', interval == 1, () => setState(() => interval = 1),
            small: true, width: 44),
        const SizedBox(width: 7),
        _chip('2', interval == 2, () => setState(() => interval = 2),
            small: true, width: 44),
        const SizedBox(width: 7),
        _chip('5 dtk', interval == 5, () => setState(() => interval = 5),
            small: true, width: 64),
        const Spacer(),
        _pillBtn('Ambil Batch', Icons.layers_outlined,
            hasFile && !busy ? _saveBatch : null, width: 140),
      ]),
      const SizedBox(height: 9),
      Text('$batchLabel  •  $outDir',
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11, color: t.muted)),
    ]);
  }

  Widget _cutDock() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Text(cutLabel,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.text)),
        ),
        _chip('Cepat', cutFast, () => setState(() => cutFast = true),
            icon: Icons.bolt, width: 92),
        const SizedBox(width: 7),
        _chip('Akurat', !cutFast, () => setState(() => cutFast = false),
            icon: Icons.gps_fixed, width: 98),
        const SizedBox(width: 7),
        _pillBtn('Potong Video', Icons.content_cut,
            hasFile && !busy ? _doCut : null, primary: true, width: 156),
      ]),
      const SizedBox(height: 9),
      Row(children: [
        _pillBtn('Set Mulai dari Posisi', Icons.gps_fixed,
            hasFile
                ? () => setState(() {
                      cutStart = pos;
                      if (cutEnd < cutStart) cutEnd = cutStart;
                    })
                : null,
            small: true, width: 190),
        const SizedBox(width: 7),
        _pillBtn('Set Selesai dari Posisi', Icons.gps_fixed,
            hasFile
                ? () => setState(() {
                      cutEnd = pos;
                      if (cutStart > cutEnd) cutStart = cutEnd;
                    })
                : null,
            small: true, width: 202),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
              cutFast
                  ? 'Cepat: tanpa re-encode, ikut keyframe'
                  : 'Akurat: re-encode, presisi 0,1 detik',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: t.muted)),
        ),
      ]),
    ]);
  }
}
