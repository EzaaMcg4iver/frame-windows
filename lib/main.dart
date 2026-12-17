// ignore_for_file: deprecated_member_use
// ConkFrame v0.4.2 Flutter Windows — layout no.4 Split Inspector,
// logo no.3 Crop Scissors. Mono hitam/putih, tema gelap inversi.
// ffmpeg.exe wajib sebelahan ConkFrame.exe (installer yang masang).
// v0.4.2: fix-all audit 2026-12-17, updater dicabut sementara.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const kVersion = '0.4.2';
const kVersionCode = 6;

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

class T {
  final bool dark;
  const T(this.dark);
  Color get bg => dark ? const Color(0xFF0A0A0A) : Colors.white;
  Color get barBorder => dark ? const Color(0xFF262626) : const Color(0xFFE5E5E5);
  Color get tabs => dark ? const Color(0xFF1C1C1C) : const Color(0xFFEEEEEE);
  Color get tabText => dark ? const Color(0xFFAAAAAA) : const Color(0xFF666666);
  Color get activeBg => dark ? Colors.white : const Color(0xFF111111);
  Color get activeText => dark ? Colors.black : Colors.white;
  Color get text => dark ? const Color(0xFFF2F2F2) : const Color(0xFF111111);
  Color get muted => dark ? const Color(0xFFAAAAAA) : const Color(0xFF777777);
  Color get btn => dark ? const Color(0xFF1C1C1C) : const Color(0xFFF2F2F2);
  Color get btnBorder => dark ? const Color(0xFF2C2C2C) : const Color(0xFFDDDDDD);
  Color get chip => dark ? const Color(0xFF1E1E1E) : const Color(0xFFEEEEEE);
  Color get chipText => dark ? const Color(0xFFCCCCCC) : const Color(0xFF333333);
  Color get dock => dark ? const Color(0xFF141414) : const Color(0xFFF6F6F6);
  Color get track => dark ? const Color(0xFF333333) : const Color(0xFFDDDDDD);
  Color get fill => dark ? Colors.white : const Color(0xFF111111);
  Color get emptyBg => dark ? const Color(0xFF161616) : const Color(0xFFF6F6F6);
  Color get topbar => dark ? const Color(0xFF101010) : const Color(0xFFFAFAFA);
  Color get inspector => dark ? const Color(0xFF141414) : const Color(0xFFF6F6F6);
  Color get iconBtn => dark ? const Color(0xFF222222) : const Color(0xFFF0F0F0);
  Color get timeBox => dark ? const Color(0xFF1C1C1C) : const Color(0xFFEEEEEE);
  Color get divider => dark ? const Color(0xFF262626) : const Color(0xFFE5E5E5);
  Color get lab => dark ? const Color(0xFF999999) : const Color(0xFF666666);
  Color get warn => const Color(0xFFD97706);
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
  static const _videoExts = ['mp4', 'mov', 'mkv', 'webm', 'avi', 'm4v'];

  bool dark = false;
  int menu = 0;
  String? file;
  String fileName = '';
  int videoW = 0, videoH = 0, rotation = 0;
  double fps = 0;
  double duration = 0, pos = 0;
  double batchStart = 0, batchEnd = 0, interval = 0.1;
  double cutStart = 0, cutEnd = 0;
  bool formatPng = true, cutFast = false, busy = false, playing = false;
  double quality = 95;
  String outDir = '';
  String status = 'Siap. Buka video MP4 dulu bang.';
  Uint8List? previewBytes;
  double? progress;
  Timer? _playTimer, _previewDebounce, _prefsDebounce;
  int _previewGen = 0, _loadGen = 0;
  bool _previewBusy = false, _previewPending = false;
  Process? _activeProc;
  bool _cancelled = false;
  final _focusNode = FocusNode();

  T get t => T(dark);
  bool get hasFile => file != null;
  int get dispW => (rotation == 90 || rotation == 270) ? videoH : videoW;
  int get dispH => (rotation == 90 || rotation == 270) ? videoW : videoH;
  double get aspect => dispW > 0 && dispH > 0 ? dispW / dispH : 16 / 9;
  String get fileMeta => hasFile
      ? '$dispW×$dispH${fps > 0 ? ' • ${fmtDur(fps)} fps' : ''} • ${fmtDur(duration)} dtk'
      : '';
  // Interval efektif: ora lebih kecil dari jarak antar frame asli (anti duplikat).
  double get effInterval =>
      fps > 0 ? math.max(interval, 1 / fps) : interval;
  int get batchEst => effInterval > 0 && batchEnd > batchStart
      ? ((batchEnd - batchStart) / effInterval).floor() + 1
      : 0;
  String get batchLabel =>
      '${fmtTime(batchStart)} – ${fmtTime(batchEnd)}  •  estimasi ±$batchEst frame';
  String get _stem =>
      fileName.contains('.') ? fileName.substring(0, fileName.lastIndexOf('.')) : fileName;
  int get _q => (31 - (quality - 50) / 50 * 29).round().clamp(2, 31);

  String get _ffmpeg {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    for (final name in ['ffmpeg.exe', 'ffmpeg']) {
      final p = '$exeDir${Platform.pathSeparator}$name';
      if (File(p).existsSync()) return p;
    }
    return Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';
  }

  Directory get _prefsDir {
    final appdata = Platform.environment['APPDATA'];
    if (appdata != null) return Directory('$appdata\\ConkFrame');
    return Directory('${Platform.environment['HOME']}/.config/conkframe');
  }

  File get _prefsFile => File('${_prefsDir.path}${Platform.pathSeparator}settings.json');
  File get _themeFile => File('${_prefsDir.path}${Platform.pathSeparator}theme.txt');

  @override
  void initState() {
    super.initState();
    final profile = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? '.';
    outDir = '$profile${Platform.pathSeparator}Pictures${Platform.pathSeparator}ConkFrame';
    _loadPrefs();
    _cleanupTempPreviews();
    _dropChannel.setMethodCallHandler((call) async {
      if (call.method == 'droppedFile' && call.arguments is String && !busy) {
        _loadPath(call.arguments as String);
      }
    });
  }

  @override
  void dispose() {
    _playTimer?.cancel();
    _previewDebounce?.cancel();
    _prefsDebounce?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  // ---------- prefs ----------
  void _loadPrefs() {
    try {
      final m = jsonDecode(_prefsFile.readAsStringSync()) as Map<String, dynamic>;
      dark = m['dark'] == true;
      formatPng = m['formatPng'] != false;
      quality = ((m['quality'] as num?)?.toDouble() ?? 95).clamp(50, 100).toDouble();
      interval = (m['interval'] as num?)?.toDouble() ?? 0.1;
      cutFast = m['cutFast'] == true;
      final od = m['outDir']?.toString() ?? '';
      if (od.isNotEmpty) outDir = od;
    } catch (_) {
      try {
        dark = _themeFile.readAsStringSync().trim() == 'gelap';
      } catch (_) {
        dark = false;
      }
    }
  }

  void _savePrefs() {
    _prefsDebounce?.cancel();
    _prefsDebounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        await _prefsDir.create(recursive: true);
        await _prefsFile.writeAsString(jsonEncode({
          'dark': dark,
          'formatPng': formatPng,
          'quality': quality,
          'interval': interval,
          'cutFast': cutFast,
          'outDir': outDir,
        }));
      } catch (e) {
        _setStatus('Setting gagal kesimpen: $e');
      }
    });
  }

  void _cleanupTempPreviews() {
    try {
      for (final f in Directory.systemTemp.listSync()) {
        final name = f.path.split(Platform.pathSeparator).last;
        if (name.startsWith('conkframe-preview-') && name.endsWith('.jpg')) {
          try { f.deleteSync(); } catch (_) {}
        }
      }
    } catch (_) {}
  }

  void _setStatus(String s) {
    if (mounted) setState(() => status = s);
  }

  String _friendlyError(Object e) {
    final s = e.toString().trim();
    if (s.contains('Dibatalkan')) return 'Dibatalkan.';
    final lines = s.split('\n').where((l) => l.trim().isNotEmpty).toList();
    var last = lines.isEmpty ? s : lines.last.trim();
    if (last.length > 180) last = '${last.substring(0, 180)}…';
    return last;
  }

  // ---------- ffmpeg ----------
  Future<ProcessResult> _runFfmpeg(List<String> args) async {
    try {
      return await Process.run(_ffmpeg, args);
    } catch (e) {
      throw 'ffmpeg ga ketemu / gagal jalan. Taruh ffmpeg.exe di folder yang sama dengan ConkFrame.exe.';
    }
  }

  Future<void> _ffmpegOk(List<String> args) async {
    final r = await _runFfmpeg(args);
    if (r.exitCode != 0) throw _friendlyError(r.stderr as String);
  }

  // Jalanin ffmpeg dgn progress (parse time=) + bisa dibatalin.
  Future<void> _ffmpegProgress(List<String> args, double totalSec, String label) async {
    _cancelled = false;
    Process proc;
    try {
      proc = await Process.start(_ffmpeg, args);
    } catch (_) {
      throw 'ffmpeg ga ketemu / gagal jalan. Taruh ffmpeg.exe di folder yang sama dengan ConkFrame.exe.';
    }
    _activeProc = proc;
    if (mounted) setState(() => progress = 0);
    final tail = <String>[];
    final timeRe = RegExp(r'time=(\d+):(\d+):([\d.]+)');
    final sub = proc.stderr.transform(utf8.decoder).listen((chunk) {
      for (final line in chunk.split(RegExp(r'[\r\n]'))) {
        if (line.trim().isEmpty) continue;
        tail.add(line.trim());
        if (tail.length > 8) tail.removeAt(0);
        final m = timeRe.firstMatch(line);
        if (m != null && totalSec > 0 && mounted) {
          final sec = int.parse(m.group(1)!) * 3600 +
              int.parse(m.group(2)!) * 60 +
              double.parse(m.group(3)!);
          setState(() {
            progress = (sec / totalSec).clamp(0, 1);
            status = '$label ${(progress! * 100).round()}%';
          });
        }
      }
    });
    final code = await proc.exitCode;
    await sub.cancel();
    _activeProc = null;
    if (mounted) setState(() => progress = null);
    if (_cancelled) throw 'Dibatalkan';
    if (code != 0) throw _friendlyError(tail.join('\n'));
  }

  void _cancelActive() {
    _cancelled = true;
    _activeProc?.kill(ProcessSignal.sigterm);
    _setStatus('Membatalkan…');
  }

  String? get _transpose {
    switch (rotation) {
      case 90: return 'transpose=1';
      case 270: return 'transpose=2';
      case 180: return 'hflip,vflip';
      default: return null;
    }
  }

  // ---------- picker PowerShell ----------
  Future<String?> _pick(bool folder) async {
    if (!Platform.isWindows) return null;
    final init = folder ? outDir : (file != null ? File(file!).parent.path : outDir);
    final script = folder
        ? r'''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
$owner = New-Object System.Windows.Forms.Form
$owner.TopMost = $true; $owner.ShowInTaskbar = $false
$owner.WindowState = 'Minimized'; $owner.Show(); $owner.Hide()
$d = New-Object System.Windows.Forms.FolderBrowserDialog
$d.Description = 'Folder Simpan'
if ($env:CF_INIT -and (Test-Path $env:CF_INIT)) { $d.SelectedPath = $env:CF_INIT }
if ($d.ShowDialog($owner) -eq 'OK') { [Console]::Out.Write($d.SelectedPath) } else { [Console]::Out.Write('__CANCEL__') }
'''
        : r'''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
$owner = New-Object System.Windows.Forms.Form
$owner.TopMost = $true; $owner.ShowInTaskbar = $false
$owner.WindowState = 'Minimized'; $owner.Show(); $owner.Hide()
$d = New-Object System.Windows.Forms.OpenFileDialog
$d.Title = 'Buka Video'
$d.Filter = 'Video|*.mp4;*.mov;*.mkv;*.webm;*.avi;*.m4v|Semua file|*.*'
if ($env:CF_INIT -and (Test-Path $env:CF_INIT)) { $d.InitialDirectory = $env:CF_INIT }
if ($d.ShowDialog($owner) -eq 'OK') { [Console]::Out.Write($d.FileName) } else { [Console]::Out.Write('__CANCEL__') }
''';
    try {
      final r = await Process.run(
        'powershell.exe',
        ['-NoProfile', '-STA', '-WindowStyle', 'Hidden', '-Command', script],
        environment: {'CF_INIT': init},
      ).timeout(const Duration(minutes: 5));
      if (r.exitCode != 0) {
        _setStatus('Dialog ${folder ? 'folder' : 'file'} gagal dibuka.');
        return null;
      }
      final out = (r.stdout as String).trim();
      return (out.isEmpty || out == '__CANCEL__') ? null : out;
    } on TimeoutException {
      _setStatus('Dialog kelamaan, dibatalin.');
      return null;
    }
  }

  Future<void> _openFile() async {
    if (busy) return;
    final picked = await _pick(false);
    if (picked != null) _loadPath(picked);
  }

  Future<void> _changeFolder() async {
    if (busy) return;
    final picked = await _pick(true);
    if (picked != null) {
      setState(() => outDir = picked);
      _savePrefs();
      _setStatus('Folder simpan diganti.');
    }
  }

  Future<void> _loadPath(String path) async {
    final ext = path.split('.').last.toLowerCase();
    if (!_videoExts.contains(ext)) {
      _setStatus('File itu bukan video MP4/MOV/MKV/WEBM/AVI/M4V bang.');
      return;
    }
    final gen = ++_loadGen;
    _playTimer?.cancel();
    setState(() {
      busy = true;
      playing = false;
      status = 'Membaca video…';
    });
    try {
      final r = await _runFfmpeg(['-hide_banner', '-i', path]);
      if (gen != _loadGen || !mounted) return;
      final text = r.stderr as String;
      var dur = 0.0;
      var w = 0, h = 0, rot = 0;
      var fpsV = 0.0;
      for (final line in text.split('\n')) {
        final di = line.indexOf('Duration:');
        if (di >= 0 && dur <= 0) {
          final raw = line.substring(di + 9).split(',').first.trim();
          final part = raw.split(':');
          if (part.length == 3) {
            dur = (double.tryParse(part[0].trim()) ?? 0) * 3600 +
                (double.tryParse(part[1].trim()) ?? 0) * 60 +
                (double.tryParse(part[2].trim()) ?? 0);
          }
        }
        final rotM = RegExp(r'rotate\s*:\s*(-?\d+)').firstMatch(line);
        if (rotM != null) rot = ((int.parse(rotM.group(1)!) % 360) + 360) % 360;
        if (line.contains('Video:') && !line.contains('attached pic')) {
          var lw = 0, lh = 0;
          for (final tok in line.split(RegExp(r'[,\s]'))) {
            final m = RegExp(r'^(\d+)x(\d+)$').firstMatch(tok.trim());
            if (m != null) {
              final ww = int.parse(m.group(1)!), hh = int.parse(m.group(2)!);
              if (ww >= 16 && hh >= 16 && ww * hh > lw * lh) { lw = ww; lh = hh; }
            }
          }
          if (lw * lh > w * h) {
            w = lw; h = lh;
            final fm = RegExp(r'([\d.]+)\s*fps').firstMatch(line);
            fpsV = fm != null ? (double.tryParse(fm.group(1)!) ?? 0) : 0;
          }
        }
      }
      if (dur <= 0) {
        throw 'Durasi video ga kebaca (N/A). Coba file MP4 lain bang.';
      }
      if (w <= 0 || h <= 0) throw 'Stream video ga ketemu di file itu.';
      setState(() {
        file = path;
        fileName = path.split(Platform.pathSeparator).last;
        videoW = w; videoH = h; rotation = rot; fps = fpsV;
        duration = dur;
        pos = 0;
        batchStart = 0; batchEnd = dur;
        cutStart = 0; cutEnd = dur;
        previewBytes = null;
        playing = false;
        busy = false;
        status = 'Video kebuka. Geser slider, presisi 0,1 detik.';
      });
      _requestPreview(immediate: true);
    } catch (e) {
      if (gen == _loadGen && mounted) {
        setState(() { busy = false; status = 'Gagal: ${_friendlyError(e)}'; });
      }
    }
  }

  // ---------- preview ----------
  void _requestPreview({bool immediate = false}) {
    if (file == null) return;
    _previewDebounce?.cancel();
    if (immediate || playing) {
      _fetchPreview();
    } else {
      _previewDebounce = Timer(const Duration(milliseconds: 220), _fetchPreview);
    }
  }

  Future<void> _fetchPreview() async {
    final f = file;
    if (f == null) return;
    if (_previewBusy) { _previewPending = true; return; }
    _previewBusy = true;
    final gen = ++_previewGen;
    final at = math.min(pos, math.max(0.0, duration - 0.05));
    final tmp = '${Directory.systemTemp.path}${Platform.pathSeparator}conkframe-preview-$gen.jpg';
    try {
      final vf = [
        if (_transpose != null) _transpose!,
        "scale='min(1280,iw)':-2",
      ].join(',');
      await _ffmpegOk([
        '-hide_banner', '-loglevel', 'error',
        '-ss', at.toStringAsFixed(3), '-i', f,
        '-frames:v', '1', '-vf', vf, '-q:v', '3', '-y', tmp,
      ]);
      final bytes = await File(tmp).readAsBytes();
      if (gen == _previewGen && mounted) setState(() => previewBytes = bytes);
    } catch (_) {
    } finally {
      try { await File(tmp).delete(); } catch (_) {}
      _previewBusy = false;
      if (_previewPending) {
        _previewPending = false;
        _fetchPreview();
      }
    }
  }

  void _seek(double v, {bool fromPlay = false}) {
    setState(() => pos = ((v * 10).round() / 10).clamp(0.0, math.max(0.0, duration)).toDouble());
    _requestPreview(immediate: fromPlay);
  }

  void _togglePlay() {
    if (!hasFile || busy) return;
    setState(() => playing = !playing);
    _playTimer?.cancel();
    if (playing) {
      if (pos >= duration - 0.05) pos = 0;
      _playTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (pos + 0.1 >= duration) {
          _playTimer?.cancel();
          setState(() => playing = false);
          _seek(duration, fromPlay: true);
        } else {
          _seek(pos + 0.1, fromPlay: true);
        }
      });
    }
  }

  void _stopPlay() {
    _playTimer?.cancel();
    if (playing && mounted) setState(() => playing = false);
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

  String _stamp(double v) => fmtTime(v).replaceAll(':', '-').replaceAll('.', '_');

  Future<void> _saveFrame() async {
    final f = file;
    if (f == null || busy) return;
    _stopPlay();
    final ext = formatPng ? 'png' : 'jpg';
    final at = math.min(pos, math.max(0.0, duration - 0.05));
    await Directory(outDir).create(recursive: true);
    final out = _uniquePath(outDir, '$_stem-frame-${_stamp(at)}', ext);
    setState(() { busy = true; status = 'Menyimpan frame ${ext.toUpperCase()}…'; });
    try {
      await _ffmpegOk([
        '-hide_banner', '-loglevel', 'error',
        '-ss', at.toStringAsFixed(3), '-i', f, '-frames:v', '1',
        if (_transpose != null) ...['-vf', _transpose!],
        if (!formatPng) ...['-q:v', '$_q'],
        '-y', out,
      ]);
      _setStatus('Frame kesimpan: $out');
    } catch (e) {
      _setStatus('Gagal simpan frame: ${_friendlyError(e)}');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _saveBatch() async {
    final f = file;
    if (f == null || busy) return;
    if (batchEnd <= batchStart) { _setStatus('Rentang batch kosong.'); return; }
    final count = batchEst;
    if (count > 5000) {
      _setStatus('Kebanyakan: $count frame. Naikin interval / pendekin rentang.');
      return;
    }
    _stopPlay();
    final ext = formatPng ? 'png' : 'jpg';
    final base = '$_stem-frames-${_stamp(batchStart)}-tiap${fmtDur(interval).replaceAll(',', '_')}dtk';
    var folder = '$outDir${Platform.pathSeparator}$base';
    var n = 2;
    while (Directory(folder).existsSync()) {
      folder = '$outDir${Platform.pathSeparator}$base ($n)';
      n++;
    }
    await Directory(folder).create(recursive: true);
    setState(() { busy = true; status = 'Mengambil ±$count frame… 0%'; });
    try {
      final vf = [
        if (_transpose != null) _transpose!,
        'fps=${(1 / effInterval).toStringAsFixed(6)}:round=near',
      ].join(',');
      await _ffmpegProgress([
        '-hide_banner', '-loglevel', 'error', '-stats',
        '-ss', batchStart.toStringAsFixed(3), '-to', batchEnd.toStringAsFixed(3),
        '-i', f, '-vf', vf,
        if (!formatPng) ...['-q:v', '$_q'],
        '-y', '$folder${Platform.pathSeparator}frame-%04d.$ext',
      ], batchEnd - batchStart, 'Mengambil ±$count frame…');
      _setStatus('Batch kesimpan di: $folder');
    } catch (e) {
      if (_cancelled) {
        try { await Directory(folder).delete(recursive: true); } catch (_) {}
        _setStatus('Batch dibatalkan, folder parsial dihapus.');
      } else {
        _setStatus('Gagal batch: ${_friendlyError(e)}');
      }
    } finally {
      if (mounted) setState(() { busy = false; progress = null; });
    }
  }

  Future<void> _doCut() async {
    final f = file;
    if (f == null || busy) return;
    if (cutEnd <= cutStart) {
      _setStatus('Rentang potong kosong. Set Mulai & Selesai dulu.');
      return;
    }
    _stopPlay();
    await Directory(outDir).create(recursive: true);
    final out = _uniquePath(outDir, '$_stem-potong-${_stamp(cutStart)}-${_stamp(cutEnd)}', 'mp4');
    setState(() {
      busy = true;
      status = cutFast ? 'Memotong (cepat)… 0%' : 'Memotong akurat (re-encode)… 0%';
    });
    List<String> args(bool subs) => [
          '-hide_banner', '-loglevel', 'error', '-stats',
          '-ss', cutStart.toStringAsFixed(3), '-to', cutEnd.toStringAsFixed(3),
          '-i', f,
          if (cutFast) ...[
            '-map', '0', '-c', 'copy',
            '-avoid_negative_ts', 'make_zero', '-movflags', '+faststart',
          ] else ...[
            '-map', '0:v:0', '-map', '0:a?',
            if (subs) ...['-map', '0:s?'],
            if (_transpose != null) ...['-vf', _transpose!],
            '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18',
            '-pix_fmt', 'yuv420p',
            '-c:a', 'aac', '-b:a', '192k',
            if (subs) ...['-c:s', 'mov_text'],
            '-movflags', '+faststart',
          ],
          '-y', out,
        ];
    try {
      try {
        await _ffmpegProgress(args(true), cutEnd - cutStart,
            cutFast ? 'Memotong (cepat)…' : 'Memotong akurat…');
      } catch (e) {
        if (_cancelled || cutFast) rethrow;
        // Subtitle gambar/aneh bisa bikin gagal: ulang tanpa subtitle.
        await _ffmpegProgress(args(false), cutEnd - cutStart, 'Memotong akurat…');
      }
      _setStatus('Video kepotong: $out');
    } catch (e) {
      if (_cancelled) {
        try { await File(out).delete(); } catch (_) {}
        _setStatus('Potong dibatalkan, file parsial dihapus.');
      } else {
        _setStatus('Gagal potong: ${_friendlyError(e)}');
      }
    } finally {
      if (mounted) setState(() { busy = false; progress = null; });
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
              Icon(icon, size: 15,
                  color: !enabled ? const Color(0xFF888888) : (primary ? t.activeText : t.text)),
              const SizedBox(width: 6),
              Flexible(
                child: Text(label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
                        color: !enabled ? const Color(0xFF888888) : (primary ? t.activeText : t.text))),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _chip(String label, bool active, VoidCallback? onTap, {IconData? icon}) {
    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: SizedBox(
        height: 34,
        child: Material(
          color: active ? t.activeBg : t.chip,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                if (icon != null) ...[
                  Icon(icon, size: 13, color: active ? t.activeText : t.chipText),
                  const SizedBox(width: 5),
                ],
                Text(label,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
                        color: active ? t.activeText : t.chipText)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniTab(String label, IconData icon, int idx) {
    final active = menu == idx;
    return Expanded(
      child: Semantics(
        button: true, selected: active, label: label,
        child: Material(
          color: active ? t.activeBg : Colors.transparent,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: busy ? null : () => setState(() => menu = idx),
            child: SizedBox(
              height: 30,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 15, color: active ? t.activeText : t.tabText),
                const SizedBox(width: 5),
                Text(label,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                        color: active ? t.activeText : t.tabText)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _circleBtn(IconData icon, VoidCallback? onTap, String tip) {
    return Tooltip(
      message: tip,
      child: Material(
        color: t.iconBtn,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 34, height: 34,
              child: Icon(icon, size: 18, color: onTap == null ? t.muted : t.text)),
        ),
      ),
    );
  }

  Widget _lab(String s) => Text(s,
      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800,
          letterSpacing: 1.2, color: t.lab));

  SliderThemeData get _sliderTheme => SliderThemeData(
        trackHeight: 5,
        activeTrackColor: t.fill,
        inactiveTrackColor: t.track,
        disabledActiveTrackColor: t.track,
        disabledInactiveTrackColor: t.track,
        disabledThumbColor: t.muted,
        thumbColor: t.fill,
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
      );

  Widget _progressBar() {
    if (progress == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress, minHeight: 6,
              backgroundColor: t.track, color: t.fill,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text('${(progress! * 100).round()}%',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: t.muted)),
        const SizedBox(width: 8),
        _pillBtn('Batal', Icons.close, _cancelActive, small: true, width: 84),
      ]),
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final k = event.logicalKey;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (ctrl && k == LogicalKeyboardKey.keyO) { _openFile(); return KeyEventResult.handled; }
    if (busy) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.space) { _togglePlay(); return KeyEventResult.handled; }
    if (k == LogicalKeyboardKey.arrowLeft) {
      _stopPlay(); _seek(pos - (shift ? 1 : 0.1)); return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowRight) {
      _stopPlay(); _seek(pos + (shift ? 1 : 0.1)); return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyS && hasFile) { _saveFrame(); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: t.bg,
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // ================= TOPBAR =================
          Container(
            width: double.infinity,
            height: 56,
            decoration: BoxDecoration(
                color: t.topbar,
                border: Border(bottom: BorderSide(color: t.barBorder))),
            padding: const EdgeInsets.fromLTRB(14, 11, 16, 11),
            child: Row(children: [
              Image.asset(
                  dark ? 'assets/conkframe-logo-white.png' : 'assets/conkframe-logo-black.png',
                  width: 28, height: 28),
              const SizedBox(width: 7),
              Text('ConkFrame',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: t.text)),
              const SizedBox(width: 10),
              Container(width: 1, height: 20, color: t.divider),
              const SizedBox(width: 10),
              Expanded(
                child: Tooltip(
                  message: hasFile ? '$fileName • $fileMeta' : 'Video ke foto',
                  child: Text(
                      hasFile ? '$fileName  •  $dispW×$dispH' : 'Video ke foto',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: t.muted)),
                ),
              ),
              const SizedBox(width: 8),
              Row(mainAxisSize: MainAxisSize.min, children: [
                _circleBtn(dark ? Icons.light_mode : Icons.dark_mode,
                    busy
                        ? null
                        : () {
                            setState(() => dark = !dark);
                            _savePrefs();
                          },
                    dark ? 'Mode Terang' : 'Mode Gelap'),
                const SizedBox(width: 8),
                _pillBtn('Buka MP4', Icons.file_upload_outlined,
                    busy ? null : _openFile, primary: true, width: 112),
              ]),
            ]),
          ),

          // ================= SPLIT =================
          Expanded(
            child: LayoutBuilder(builder: (context, c) {
              final inspectorW = (c.maxWidth * 0.27).clamp(260.0, 300.0);
              return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(child: _previewArea()),
                      const SizedBox(height: 11),
                      Row(children: [
                        SizedBox(width: 52,
                            child: Text(fmtTime(pos),
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: t.muted))),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: SliderTheme(
                              data: _sliderTheme,
                              child: Slider(
                                min: 0,
                                max: math.max(duration, 0.1),
                                value: pos.clamp(0.0, math.max(duration, 0.1)).toDouble(),
                                onChanged: hasFile && !busy
                                    ? (v) { _stopPlay(); _seek(v); }
                                    : null,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: 52,
                            child: Text(fmtTime(duration), textAlign: TextAlign.right,
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: t.muted))),
                      ]),
                      const SizedBox(height: 11),
                      Row(children: [
                        Expanded(
                          child: Tooltip(
                            message: status,
                            child: Text('${busy ? '⏳ ' : '● '}$status',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11, color: t.muted)),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Tooltip(
                          message: 'Buka folder simpan: $outDir',
                          child: InkWell(
                            onTap: () async {
                              await Directory(outDir).create(recursive: true);
                              if (Platform.isWindows) {
                                Process.start('explorer.exe', [outDir]);
                              }
                            },
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Text('·  ', style: TextStyle(fontSize: 11, color: t.muted)),
                              Icon(Icons.folder_outlined, size: 14, color: t.muted),
                              const SizedBox(width: 6),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 240),
                                child: Text(outDir,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 11, color: t.muted)),
                              ),
                            ]),
                          ),
                        ),
                      ]),
                    ]),
                  ),
                ),

                Container(
                  width: inspectorW,
                  margin: const EdgeInsets.fromLTRB(0, 14, 14, 14),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                  decoration: BoxDecoration(
                    color: t.inspector,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Container(
                      height: 36,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                          color: t.tabs, borderRadius: BorderRadius.circular(18)),
                      child: Row(children: [
                        _miniTab('Frame', Icons.center_focus_weak, 0),
                        const SizedBox(width: 2),
                        _miniTab('Potong', Icons.content_cut, 1),
                      ]),
                    ),
                    const SizedBox(height: 10),
                    Expanded(child: menu == 0 ? _frameInspector() : _cutInspector()),
                  ]),
                ),
              ]);
            }),
          ),
        ]),
      ),
    );
  }

  Widget _previewArea() {
    return GestureDetector(
      onTap: hasFile || busy ? null : _openFile,
      child: LayoutBuilder(builder: (context, c) {
        double w = c.maxWidth, h = w / aspect;
        if (h > c.maxHeight) { h = c.maxHeight; w = h * aspect; }
        return Center(
          child: Container(
            width: w, height: h,
            decoration: BoxDecoration(
              color: t.emptyBg,
              borderRadius: BorderRadius.circular(14),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(fit: StackFit.expand, children: [
              if (previewBytes != null)
                Image.memory(previewBytes!, fit: BoxFit.cover, gaplessPlayback: true)
              else
                Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Image.asset(
                        dark ? 'assets/conkframe-logo-white.png' : 'assets/conkframe-logo-black.png',
                        width: 72, height: 72),
                    const SizedBox(height: 8),
                    Text(hasFile ? 'Memuat preview…' : 'Belum ada video',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: t.text)),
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
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                    decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.65),
                        borderRadius: BorderRadius.circular(16)),
                    child: Text('${fmtTime(pos)} / ${fmtTime(duration)}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                  ),
                ),
              if (hasFile)
                Positioned(
                  right: 12, bottom: 12,
                  child: Tooltip(
                    message: playing ? 'Pause (Space)' : 'Play (Space)',
                    child: Semantics(
                      button: true, label: playing ? 'Pause' : 'Play',
                      child: Material(
                        color: Colors.white,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: busy ? null : _togglePlay,
                          child: SizedBox(
                            width: 34, height: 34,
                            child: Icon(playing ? Icons.pause : Icons.play_arrow,
                                size: 18, color: const Color(0xFF111111)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        );
      }),
    );
  }

  Widget _folderSection() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _lab('FOLDER SIMPAN'),
      const SizedBox(height: 7),
      Tooltip(
        message: outDir,
        child: Text(outDir,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: t.muted)),
      ),
      const SizedBox(height: 7),
      _pillBtn('Ganti Folder', Icons.folder_outlined,
          busy ? null : _changeFolder, small: true),
    ]);
  }

  Widget _infoSection() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _lab('INFO VIDEO'),
      const SizedBox(height: 7),
      Text(hasFile ? '$fileName\n$fileMeta' : 'Belum ada video kebuka.',
          style: TextStyle(fontSize: 11, color: t.muted, height: 1.5)),
    ]);
  }

  Widget _rangeRow(String label, double value, VoidCallback? onSet) {
    return Row(children: [
      Expanded(child: _timeBox(value)),
      const SizedBox(width: 7),
      _pillBtn('Set Posisi', Icons.gps_fixed, onSet, small: true, width: 104),
    ]);
  }

  Widget _frameInspector() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _lab('FORMAT'),
            const SizedBox(height: 7),
            Row(children: [
              Expanded(child: _chip('PNG', formatPng,
                  busy ? null : () { setState(() => formatPng = true); _savePrefs(); })),
              const SizedBox(width: 7),
              Expanded(child: _chip('JPG', !formatPng,
                  busy ? null : () { setState(() => formatPng = false); _savePrefs(); })),
            ]),
            const SizedBox(height: 10),
            Opacity(
              opacity: formatPng ? 0.4 : 1,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _lab('KUALITAS JPG · ${quality.round()}%'),
                SliderTheme(
                  data: _sliderTheme,
                  child: Slider(
                    min: 50, max: 100, value: quality,
                    onChanged: formatPng || busy
                        ? null
                        : (v) { setState(() => quality = v); _savePrefs(); },
                  ),
                ),
              ]),
            ),
            _pillBtn('Simpan Frame', Icons.image_outlined,
                hasFile && !busy ? _saveFrame : null, primary: true),
            const SizedBox(height: 10),
            Container(height: 1, color: t.divider),
            const SizedBox(height: 10),
            _lab('BATCH TIAP (DTK)'),
            const SizedBox(height: 7),
            Row(children: [
              for (final (i, v) in [0.1, 0.5, 1.0, 2.0, 5.0].indexed) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: _chip(fmtDur(v), interval == v,
                      busy ? null : () { setState(() => interval = v); _savePrefs(); }),
                ),
              ],
            ]),
            const SizedBox(height: 10),
            _lab('RENTANG BATCH'),
            const SizedBox(height: 7),
            _rangeRow('Mulai', batchStart,
                hasFile && !busy
                    ? () => setState(() {
                          batchStart = pos;
                          if (batchEnd < batchStart) batchEnd = batchStart;
                        })
                    : null),
            const SizedBox(height: 7),
            _rangeRow('Selesai', batchEnd,
                hasFile && !busy
                    ? () => setState(() {
                          batchEnd = pos;
                          if (batchStart > batchEnd) batchStart = batchEnd;
                        })
                    : null),
            const SizedBox(height: 7),
            Text(batchLabel, style: TextStyle(fontSize: 11, color: t.muted)),
            if (batchEst > 1000)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('⚠ $batchEst frame itu banyak bang, prosesnya lama.',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: t.warn)),
              ),
            const SizedBox(height: 10),
            Container(height: 1, color: t.divider),
            const SizedBox(height: 10),
            _folderSection(),
            const SizedBox(height: 10),
            _infoSection(),
          ]),
        ),
      ),
      _progressBar(),
      const SizedBox(height: 10),
      _pillBtn('Ambil Batch', Icons.layers_outlined,
          hasFile && !busy ? _saveBatch : null),
    ]);
  }

  Widget _timeBox(double v) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(color: t.timeBox, borderRadius: BorderRadius.circular(10)),
      child: Text(fmtTime(v),
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: t.text)),
    );
  }

  Widget _cutInspector() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _lab('TITIK MULAI'),
            const SizedBox(height: 7),
            _rangeRow('Mulai', cutStart,
                hasFile && !busy
                    ? () => setState(() {
                          cutStart = pos;
                          if (cutEnd < cutStart) cutEnd = cutStart;
                        })
                    : null),
            const SizedBox(height: 10),
            _lab('TITIK SELESAI'),
            const SizedBox(height: 7),
            _rangeRow('Selesai', cutEnd,
                hasFile && !busy
                    ? () => setState(() {
                          cutEnd = pos;
                          if (cutStart > cutEnd) cutStart = cutEnd;
                        })
                    : null),
            const SizedBox(height: 7),
            Text('Durasi ${fmtDur(cutEnd - cutStart)} dtk',
                style: TextStyle(fontSize: 11, color: t.muted)),
            const SizedBox(height: 10),
            _lab('MODE'),
            const SizedBox(height: 7),
            Row(children: [
              Expanded(child: _chip('Cepat', cutFast,
                  busy ? null : () { setState(() => cutFast = true); _savePrefs(); },
                  icon: Icons.bolt)),
              const SizedBox(width: 7),
              Expanded(child: _chip('Akurat', !cutFast,
                  busy ? null : () { setState(() => cutFast = false); _savePrefs(); },
                  icon: Icons.gps_fixed)),
            ]),
            const SizedBox(height: 7),
            Text(
                cutFast
                    ? 'Cepat: tanpa re-encode, ikut keyframe'
                    : 'Akurat: re-encode, presisi 0,1 detik',
                style: TextStyle(fontSize: 11, color: t.muted)),
            const SizedBox(height: 10),
            Container(height: 1, color: t.divider),
            const SizedBox(height: 10),
            _folderSection(),
            const SizedBox(height: 10),
            _infoSection(),
          ]),
        ),
      ),
      _progressBar(),
      const SizedBox(height: 10),
      _pillBtn('Potong Video', Icons.content_cut,
          hasFile && !busy ? _doCut : null, primary: true),
    ]);
  }
}
