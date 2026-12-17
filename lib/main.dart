// ignore_for_file: deprecated_member_use
// ConkFrame v0.4.3 Flutter Windows — layout no.4 Split Inspector,
// logo no.3 Crop Scissors. Mono hitam/putih, tema gelap inversi.
// ffmpeg.exe wajib sebelahan ConkFrame.exe (installer yang masang).
// v0.4.3: fix-all audit round 2+3 + optimalisasi Advan Workpro,
// updater tetap dicabut, pipeline installer-only (ora portable).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';

const kVersion = '0.4.3';

void main(List<String> args) {
  WidgetsFlutterBinding.ensureInitialized();
  // Cap image cache: play stepping churn bytes unik terus (Advan iGPU).
  PaintingBinding.instance.imageCache.maximumSizeBytes = 32 << 20;
  PaintingBinding.instance.imageCache.maximumSize = 120;
  String? initial;
  for (final a in args) {
    if (!a.startsWith('-') && File(a).existsSync()) {
      initial = a;
      break;
    }
  }
  runApp(ConkFrameApp(initialFile: initial));
}

class ConkFrameApp extends StatelessWidget {
  final String? initialFile;
  const ConkFrameApp({super.key, this.initialFile});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ConkFrame',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        fontFamily: 'Inter',
        useMaterial3: true,
        colorScheme: const ColorScheme.light(
          primary: Color(0xFF111111),
          secondary: Color(0xFF111111),
          surface: Colors.white,
        ),
      ),
      home: HomePage(initialFile: initialFile),
    );
  }
}

class T {
  final bool dark;
  const T(this.dark);
  Color get bg => dark ? const Color(0xFF0A0A0A) : Colors.white;
  Color get barBorder =>
      dark ? const Color(0xFF262626) : const Color(0xFFD9D9D9);
  Color get tabs => dark ? const Color(0xFF1C1C1C) : const Color(0xFFEEEEEE);
  Color get tabText => dark ? const Color(0xFFAAAAAA) : const Color(0xFF595959);
  Color get activeBg => dark ? Colors.white : const Color(0xFF111111);
  Color get activeText => dark ? Colors.black : Colors.white;
  Color get text => dark ? const Color(0xFFF2F2F2) : const Color(0xFF111111);
  Color get muted => dark ? const Color(0xFFAAAAAA) : const Color(0xFF595959);
  Color get btn => dark ? const Color(0xFF1C1C1C) : const Color(0xFFF2F2F2);
  Color get btnBorder =>
      dark ? const Color(0xFF2C2C2C) : const Color(0xFFCCCCCC);
  Color get chip => dark ? const Color(0xFF1E1E1E) : const Color(0xFFEEEEEE);
  Color get chipText =>
      dark ? const Color(0xFFCCCCCC) : const Color(0xFF333333);
  Color get track => dark ? const Color(0xFF333333) : const Color(0xFFD9D9D9);
  Color get fill => dark ? Colors.white : const Color(0xFF111111);
  Color get emptyBg => dark ? const Color(0xFF161616) : const Color(0xFFF6F6F6);
  Color get topbar => dark ? const Color(0xFF101010) : const Color(0xFFFAFAFA);
  Color get inspector =>
      dark ? const Color(0xFF141414) : const Color(0xFFF6F6F6);
  Color get iconBtn => dark ? const Color(0xFF222222) : const Color(0xFFF0F0F0);
  Color get timeBox => dark ? const Color(0xFF1C1C1C) : const Color(0xFFEEEEEE);
  Color get divider => dark ? const Color(0xFF262626) : const Color(0xFFD9D9D9);
  Color get lab => dark ? const Color(0xFF999999) : const Color(0xFF595959);
  Color get warn => dark ? const Color(0xFFF59E0B) : const Color(0xFFB45309);
}

class HomePage extends StatefulWidget {
  final String? initialFile;
  const HomePage({super.key, this.initialFile});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  static const _dropChannel = MethodChannel('conkframe/drop');
  static const _windowChannel = MethodChannel('conkframe/window');
  static const _videoExts = [
    'mp4',
    'mov',
    'mkv',
    'webm',
    'avi',
    'm4v',
    'ts',
    'm2ts',
    'wmv',
    'flv',
    'mpg',
    'mpeg'
  ];

  Prefs p = Prefs();
  int menu = 0;
  String? file;
  String fileName = '';
  ProbeInfo? probe;
  double pos = 0;
  double batchStart = 0, batchEnd = 0;
  double cutStart = 0, cutEnd = 0;
  bool busy = false, playing = false, picking = false;
  String status = 'Siap. Buka video dulu bang.';
  Uint8List? previewBytes;
  Timer? _playTimer, _previewDebounce, _prefsDebounce, _cancelTimer;
  int _previewGen = 0, _loadGen = 0;
  bool _previewBusy = false, _previewPending = false;
  Process? _activeProc, _previewProc;
  bool _cancelled = false;
  final _focusNode = FocusNode();
  final posN = ValueNotifier<double>(0);
  final progressN = ValueNotifier<double?>(null);
  DateTime _lastProgressUi = DateTime.fromMillisecondsSinceEpoch(0);

  String? _ffmpegCache;
  bool ffmpegMissing = false;
  bool qsvDecode = false, qsvEncode = false;
  final _previewCache = <String, Uint8List>{};
  final _probeCache = <String, ProbeInfo>{};
  final _rand = math.Random();

  T get t => T(p.dark);
  bool get hasFile => file != null && probe != null;
  double get duration => probe?.duration ?? 0;
  double get fps => probe?.fps ?? 0;
  double get eff => effInterval(p.interval, fps, p.batchUnique);
  int get batchEst => batchEstimate(batchEnd - batchStart, eff);
  String get fileMeta => hasFile
      ? '${probe!.dispW}×${probe!.dispH}${fps > 0 ? ' • ${fmtDur(fps)} fps' : ''} • ${fmtDur(duration)} dtk'
      : '';
  String get _stem => sanitizeStem(fileName.contains('.')
      ? fileName.substring(0, fileName.lastIndexOf('.'))
      : fileName);
  bool get gpuUsable => p.gpuMode == 'on' || (p.gpuMode == 'auto' && qsvDecode);
  List<String> get _hwArgs =>
      gpuUsable && Platform.isWindows ? ['-hwaccel', 'qsv'] : const [];

  String get _ffmpeg {
    if (_ffmpegCache != null) return _ffmpegCache!;
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    for (final name in ['ffmpeg.exe', 'ffmpeg']) {
      final path = '$exeDir${Platform.pathSeparator}$name';
      if (File(path).existsSync()) return _ffmpegCache = path;
    }
    ffmpegMissing = true;
    return _ffmpegCache =
        '$exeDir${Platform.pathSeparator}ffmpeg.exe'; // absolut, ora PATH/cwd
  }

  String get _powershell {
    final root = Platform.environment['SystemRoot'] ?? r'C:\Windows';
    return '$root\\System32\\WindowsPowerShell\\v1.0\\powershell.exe';
  }

  String get _explorer {
    final root = Platform.environment['SystemRoot'] ?? r'C:\Windows';
    return '$root\\explorer.exe';
  }

  Directory get _prefsDir {
    final appdata = Platform.environment['APPDATA'];
    if (appdata != null) return Directory('$appdata\\ConkFrame');
    return Directory('${Platform.environment['HOME']}/.config/conkframe');
  }

  File get _prefsFile =>
      File('${_prefsDir.path}${Platform.pathSeparator}settings.json');

  String _long(String path) {
    if (Platform.isWindows && path.length > 240 && !path.startsWith(r'\\?\')) {
      return '\\\\?\\$path';
    }
    return path;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final profile = Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        '.';
    final defaultOut =
        '$profile${Platform.pathSeparator}Pictures${Platform.pathSeparator}ConkFrame';
    p = Prefs()..outDir = defaultOut;
    _loadPrefs(defaultOut);
    _dropChannel.setMethodCallHandler((call) async {
      if (call.method != 'droppedFiles') return;
      final paths = (call.arguments as List?)?.cast<String>() ?? const [];
      if (busy || picking) {
        _setStatus('Lagi proses bang, drop-nya ora diterima dulu.');
        return;
      }
      for (final path in paths) {
        if (_videoExts.contains(path.split('.').last.toLowerCase())) {
          _loadPath(path);
          return;
        }
      }
      _setStatus('File yang di-drop bukan video yang didukung bang.');
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _syncTitlebar();
      unawaited(_startupChecks());
      unawaited(_cleanupTempPreviews());
      final init = widget.initialFile;
      if (init != null) _loadPath(init);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _stopPlay(); // minimized: ora usah stepping, hemat baterai
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _playTimer?.cancel();
    _previewDebounce?.cancel();
    _cancelTimer?.cancel();
    _flushPrefs();
    _activeProc?.kill(ProcessSignal.sigkill);
    _previewProc?.kill(ProcessSignal.sigkill);
    _focusNode.dispose();
    posN.dispose();
    progressN.dispose();
    super.dispose();
  }

  void _syncTitlebar() {
    _windowChannel.invokeMethod('setDark', p.dark).catchError((_) => null);
  }

  Future<void> _startupChecks() async {
    final ff = _ffmpeg;
    if (!File(ff).existsSync()) {
      if (mounted) {
        setState(() => status =
            'ffmpeg.exe ga ketemu sebelahan ConkFrame.exe bang. Install ulang yak.');
      }
      return;
    }
    try {
      final hw = await _runRaw(['-hide_banner', '-hwaccels'],
          timeout: const Duration(seconds: 10));
      final enc = await _runRaw(['-hide_banner', '-encoders'],
          timeout: const Duration(seconds: 10));
      if (!mounted) return;
      setState(() {
        qsvDecode = hw.stderr.contains('qsv') || hw.stdout.contains('qsv');
        qsvEncode = enc.stdout.contains('h264_qsv');
      });
    } catch (_) {
      // ffmpeg korup: status pas operasi pertama aja.
    }
  }

  // ---------- prefs ----------
  void _loadPrefs(String defaultOut) {
    try {
      final f = _prefsFile;
      if (f.existsSync() && f.lengthSync() < 65536) {
        p = parsePrefs(jsonDecode(f.readAsStringSync()), defaultOut);
        return;
      }
    } catch (_) {}
    // Fallback lama theme.txt
    try {
      final theme = File('${_prefsDir.path}${Platform.pathSeparator}theme.txt')
          .readAsStringSync()
          .trim();
      p.dark = theme == 'gelap';
    } catch (_) {}
  }

  void _savePrefs() {
    _prefsDebounce?.cancel();
    _prefsDebounce = Timer(const Duration(milliseconds: 300), _flushPrefs);
  }

  void _flushPrefs() {
    _prefsDebounce?.cancel();
    () async {
      try {
        await _prefsDir.create(recursive: true);
        final tmp = File('${_prefsFile.path}.tmp-$pid');
        await tmp.writeAsString(jsonEncode(prefsToJson(p)), flush: true);
        await tmp.rename(_prefsFile.path); // atomik
      } catch (e) {
        _setStatus('Setting gagal kesimpen: $e');
      }
    }();
  }

  Future<void> _cleanupTempPreviews() async {
    try {
      await for (final f in Directory.systemTemp.list()) {
        final name = f.path.split(Platform.pathSeparator).last;
        // Cuma temp instance lama yang umurnya >1 jam, ora ganggu instance lain.
        if (name.startsWith('conkframe-preview-') && name.endsWith('.jpg')) {
          try {
            final st = await f.stat();
            if (DateTime.now().difference(st.modified).inHours >= 1) {
              await f.delete();
            }
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  void _setStatus(String s) {
    if (mounted) setState(() => status = s);
  }

  void _setPos(double v) {
    pos = v.clamp(0.0, math.max(0.0, duration)).toDouble();
    posN.value = pos;
  }

  String _friendlyError(Object e) {
    final s = e.toString().trim();
    if (s.contains('Dibatalkan')) return 'Dibatalkan.';
    final lines = s
        .split('\n')
        .map((l) => l.trim())
        .where((l) =>
            l.isNotEmpty &&
            !l.startsWith('frame=') &&
            !l.contains('speed=') &&
            !l.startsWith('size='))
        .toList();
    var last = lines.isEmpty ? s : lines.last;
    if (last.length > 180) last = '${last.substring(0, 180)}…';
    return last;
  }

  // ---------- ffmpeg primitives ----------
  Future<({int code, String stdout, String stderr})> _runRaw(List<String> args,
      {Duration timeout = const Duration(seconds: 60),
      void Function(Process)? onProc}) async {
    Process proc;
    try {
      proc = await Process.start(_ffmpeg, args);
    } catch (_) {
      throw 'ffmpeg ga ketemu / gagal jalan. Taruh ffmpeg.exe di folder yang sama dengan ConkFrame.exe.';
    }
    onProc?.call(proc);
    final outF = proc.stdout.transform(utf8.decoder).join();
    final errF =
        proc.stderr.transform(const Utf8Decoder(allowMalformed: true)).join();
    int code;
    try {
      code = await proc.exitCode.timeout(timeout);
    } on TimeoutException {
      proc.kill(ProcessSignal.sigkill);
      throw 'ffmpeg kelamaan (timeout ${timeout.inSeconds} dtk), dibatalin.';
    }
    return (code: code, stdout: await outF, stderr: await errF);
  }

  Future<void> _ffmpegOk(List<String> Function(bool hw) build,
      {Duration timeout = const Duration(seconds: 60)}) async {
    var r = await _runRaw(build(gpuUsable), timeout: timeout);
    if (r.code != 0 && gpuUsable && !_cancelled) {
      r = await _runRaw(build(false), timeout: timeout); // fallback CPU
    }
    if (r.code != 0) throw _friendlyError(r.stderr);
  }

  Future<void> _ffmpegProgress(
      List<String> Function(bool hw) build, double totalSec, String label,
      {bool allowHwFallback = true}) async {
    var hw = gpuUsable;
    while (true) {
      try {
        await _ffmpegProgressOnce(build(hw), totalSec, label);
        return;
      } catch (e) {
        if (hw && allowHwFallback && !_cancelled) {
          hw = false;
          _setStatus('$label (GPU gagal, ulang pake CPU…)');
          continue;
        }
        rethrow;
      }
    }
  }

  Future<void> _ffmpegProgressOnce(
      List<String> args, double totalSec, String label) async {
    Process proc;
    try {
      proc = await Process.start(_ffmpeg, args);
    } catch (_) {
      throw 'ffmpeg ga ketemu / gagal jalan. Taruh ffmpeg.exe di folder yang sama dengan ConkFrame.exe.';
    }
    _activeProc = proc;
    progressN.value = 0;
    final tail = <String>[];
    var carry = '';
    final timeRe = RegExp(r'time=(\d+):(\d+):([\d.]+)');
    final sub = proc.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen((chunk) {
      carry += chunk;
      final parts = carry.split(RegExp(r'[\r\n]'));
      carry = parts.removeLast();
      for (final line in parts) {
        final l = line.trim();
        if (l.isEmpty) continue;
        tail.add(l);
        if (tail.length > 8) tail.removeAt(0);
        final m = timeRe.firstMatch(l);
        if (m != null && totalSec > 0) {
          final sec = int.parse(m.group(1)!) * 3600 +
              int.parse(m.group(2)!) * 60 +
              double.parse(m.group(3)!);
          final now = DateTime.now();
          if (now.difference(_lastProgressUi).inMilliseconds >= 250) {
            _lastProgressUi = now;
            progressN.value = (sec / totalSec).clamp(0, 1);
            if (mounted) {
              setState(
                  () => status = '$label ${(progressN.value! * 100).round()}%');
            }
          }
        }
      }
    });
    final code = await proc.exitCode;
    await sub.cancel();
    _cancelTimer?.cancel();
    if (identical(_activeProc, proc)) _activeProc = null;
    progressN.value = null;
    if (_cancelled) throw 'Dibatalkan';
    if (code != 0) throw _friendlyError(tail.join('\n'));
  }

  void _cancelActive() {
    if (_activeProc == null) return;
    _cancelled = true;
    _setStatus('Membatalkan…');
    _activeProc!.kill(ProcessSignal.sigterm);
    _cancelTimer?.cancel();
    _cancelTimer = Timer(const Duration(seconds: 2), () {
      _activeProc?.kill(ProcessSignal.sigkill); // eskalasi
    });
  }

  // ---------- validasi output ----------
  Future<void> _validateFile(String path, String what) async {
    final f = File(_long(path));
    if (!await f.exists() || await f.length() <= 0) {
      throw '$what gagal: file hasil kosong / ora kebentuk.';
    }
  }

  Future<void> _validateCut(String path, double expectedSec) async {
    await _validateFile(path, 'Potong');
    final r = await _runRaw(['-hide_banner', '-i', _long(path)],
        timeout: const Duration(seconds: 30));
    final info = parseProbe(r.stderr);
    if (info == null) throw 'Potong gagal: hasil ora ada stream video valid.';
    if (info.duration < math.min(0.2, expectedSec * 0.5)) {
      throw 'Potong gagal: durasi hasil ${fmtDur(info.duration)} dtk, kependekan.';
    }
  }

  Future<bool> _deleteQuiet(String path, {bool dir = false}) async {
    try {
      if (dir) {
        await Directory(_long(path)).delete(recursive: true);
      } else {
        await File(_long(path)).delete();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  // Klaim path eksklusif (anti TOCTOU / merge antar instance).
  String _claimFile(String dir, String stem, String ext) {
    for (var n = 1; n < 10000; n++) {
      final name = n == 1 ? '$stem.$ext' : '$stem ($n).$ext';
      final path = '$dir${Platform.pathSeparator}$name';
      try {
        File(_long(path)).createSync(exclusive: true);
        return path;
      } on FileSystemException {
        continue;
      }
    }
    throw 'Ora bisa bikin nama file unik di $dir';
  }

  String _claimDir(String dir, String base) {
    for (var n = 1; n < 10000; n++) {
      final name = n == 1 ? base : '$base ($n)';
      final path = '$dir${Platform.pathSeparator}$name';
      try {
        Directory(_long(path)).createSync(); // non-recursive = eksklusif
        return path;
      } on FileSystemException {
        continue;
      }
    }
    throw 'Ora bisa bikin folder unik di $dir';
  }

  String _stamp(double v) =>
      fmtTime(v).replaceAll(':', '-').replaceAll('.', '_');

  Future<void> _ensureOutDir(String dir) async {
    try {
      await Directory(_long(dir)).create(recursive: true);
    } catch (e) {
      throw 'Folder simpan ora bisa dibuat: $dir ($e)';
    }
    final type = FileSystemEntity.typeSync(_long(dir));
    if (type != FileSystemEntityType.directory) {
      throw 'Folder simpan bukan folder: $dir';
    }
  }

  Future<int?> _freeBytes(String dir) async {
    if (!Platform.isWindows || dir.length < 2 || dir[1] != ':') return null;
    try {
      final proc = await Process.start(_powershell, [
        '-NoProfile',
        '-Command',
        r"[Console]::Out.Write([System.IO.DriveInfo]::new($env:CF_DRIVE).AvailableFreeSpace)"
      ], environment: {
        'CF_DRIVE': dir.substring(0, 2)
      });
      final out = await proc.stdout
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 10));
      await proc.exitCode;
      return int.tryParse(out.trim());
    } catch (_) {
      return null;
    }
  }

  // ---------- picker PowerShell ----------
  Future<String?> _pick(bool folder) async {
    if (!Platform.isWindows || picking || busy) return null;
    setState(() => picking = true);
    final init =
        folder ? p.outDir : (file != null ? File(file!).parent.path : p.outDir);
    final script = folder
        ? r'''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
$owner = New-Object System.Windows.Forms.Form
$owner.TopMost = $true; $owner.ShowInTaskbar = $false
$owner.WindowState = 'Minimized'; $owner.Show(); $owner.Hide()
$d = New-Object System.Windows.Forms.FolderBrowserDialog
$d.Description = 'Folder Simpan'
if ($env:CF_INIT -and (Test-Path -LiteralPath $env:CF_INIT)) { $d.SelectedPath = $env:CF_INIT }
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
$d.Filter = 'Video|*.mp4;*.mov;*.mkv;*.webm;*.avi;*.m4v;*.ts;*.m2ts;*.wmv;*.flv;*.mpg;*.mpeg|Semua file|*.*'
if ($env:CF_INIT -and (Test-Path -LiteralPath $env:CF_INIT)) { $d.InitialDirectory = $env:CF_INIT }
if ($d.ShowDialog($owner) -eq 'OK') { [Console]::Out.Write($d.FileName) } else { [Console]::Out.Write('__CANCEL__') }
''';
    Process? proc;
    try {
      proc = await Process.start(
        _powershell,
        ['-NoProfile', '-STA', '-WindowStyle', 'Hidden', '-Command', script],
        environment: {'CF_INIT': init},
      );
      final outF = proc.stdout.transform(utf8.decoder).join();
      final code = await proc.exitCode.timeout(const Duration(minutes: 5));
      final out = (await outF).trim();
      if (code != 0) {
        _setStatus('Dialog ${folder ? 'folder' : 'file'} gagal dibuka.');
        return null;
      }
      return (out.isEmpty || out == '__CANCEL__') ? null : out;
    } on TimeoutException {
      proc?.kill(ProcessSignal.sigkill); // ora ninggalin dialog yatim
      _setStatus('Dialog kelamaan, dibatalin.');
      return null;
    } catch (e) {
      _setStatus('Dialog gagal: ${_friendlyError(e)}');
      return null;
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> _openFile() async {
    if (busy || picking) return;
    final picked = await _pick(false);
    if (picked != null && !busy && mounted) _loadPath(picked);
  }

  Future<void> _changeFolder() async {
    if (busy || picking) return;
    final picked = await _pick(true);
    if (picked != null && !busy && mounted) {
      setState(() => p.outDir = picked);
      _savePrefs();
      _setStatus('Folder simpan diganti.');
    }
  }

  Future<void> _loadPath(String path) async {
    if (busy || picking) {
      _setStatus('Lagi proses bang, tunggu bentar yak.');
      return;
    }
    final ext = path.split('.').last.toLowerCase();
    if (!_videoExts.contains(ext)) {
      _setStatus('File itu bukan video yang didukung bang.');
      return;
    }
    if (!File(_long(path)).existsSync()) {
      _setStatus('File ora ketemu: $path');
      return;
    }
    final gen = ++_loadGen;
    _previewGen++;
    _playTimer?.cancel();
    setState(() {
      busy = true;
      playing = false;
      status = 'Membaca video…';
    });
    try {
      final st = File(_long(path)).statSync();
      final cacheKey = '$path|${st.size}|${st.modified.millisecondsSinceEpoch}';
      var info = _probeCache[cacheKey];
      if (info == null) {
        final r = await _runRaw(['-hide_banner', '-i', _long(path)],
            timeout: const Duration(seconds: 30));
        info = parseProbe(r.stderr);
        if (info == null) {
          throw 'Durasi/stream video ga kebaca. Coba file video lain bang.';
        }
        if (_probeCache.length > 20) _probeCache.clear();
        _probeCache[cacheKey] = info;
      }
      if (gen != _loadGen || !mounted) return;
      _previewCache.clear();
      PaintingBinding.instance.imageCache.clear();
      setState(() {
        file = path;
        fileName = path.split(Platform.pathSeparator).last;
        probe = info;
        batchStart = 0;
        batchEnd = info!.duration;
        cutStart = 0;
        cutEnd = info.duration;
        previewBytes = null;
        playing = false;
        busy = false;
        status = 'Video kebuka. Geser slider, presisi 0,1 detik.';
      });
      _setPos(0);
      _requestPreview(immediate: true);
    } catch (e) {
      if (gen == _loadGen && mounted) {
        setState(() {
          busy = false;
          status = 'Gagal: ${_friendlyError(e)}';
        });
      }
    }
  }

  // ---------- preview ----------
  List<String> _previewFilter() {
    final pr = probe!;
    return [
      if (pr.sar != 1) "scale=trunc(iw*${pr.sar}/2)*2:ih,setsar=1",
      if (pr.isHdr)
        'zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,'
            'tonemap=tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv,format=yuv420p',
      "scale='min(960,iw)':'min(960,ih)':force_original_aspect_ratio=decrease",
      'scale=trunc(iw/2)*2:trunc(ih/2)*2',
    ];
  }

  void _requestPreview({bool immediate = false}) {
    if (file == null) return;
    _previewDebounce?.cancel();
    if (immediate || playing) {
      _fetchPreview();
    } else {
      _previewDebounce =
          Timer(const Duration(milliseconds: 180), _fetchPreview);
    }
  }

  Future<void> _fetchPreview() async {
    final f = file;
    final pr = probe;
    if (f == null || pr == null) return;
    if (_previewBusy) {
      _previewPending = true;
      return;
    }
    final at = math.min(pos, math.max(0.0, duration - 0.05));
    final key = '$f|${at.toStringAsFixed(1)}';
    final cached = _previewCache.remove(key);
    if (cached != null) {
      _previewCache[key] = cached; // LRU touch
      if (mounted) setState(() => previewBytes = cached);
      if (playing) _prefetchPreview(at + 0.1);
      return;
    }
    _previewBusy = true;
    final gen = ++_previewGen;
    final loadGen = _loadGen;
    final tmp =
        '${Directory.systemTemp.path}${Platform.pathSeparator}conkframe-preview-$pid-$gen-${_rand.nextInt(1 << 30)}.jpg';
    try {
      List<String> build(bool hw) => [
            '-hide_banner',
            '-loglevel',
            'error',
            if (hw) ..._hwArgs,
            '-threads',
            '2',
            '-ss',
            (at + pr.startOffset).toStringAsFixed(3),
            '-i',
            _long(f),
            '-map',
            '0:${pr.streamIndex}',
            '-frames:v',
            '1',
            '-vf',
            _previewFilter().join(','),
            '-q:v',
            '5',
            '-y',
            tmp,
          ];
      try {
        await _ffmpegOk(build, timeout: const Duration(seconds: 20));
      } catch (_) {
        if (!pr.isHdr) rethrow;
        // zscale ora ada di build ffmpeg ini: ulang tanpa tonemap.
        await _ffmpegOk(
            (hw) => [
                  '-hide_banner',
                  '-loglevel',
                  'error',
                  if (hw) ..._hwArgs,
                  '-threads',
                  '2',
                  '-ss',
                  (at + pr.startOffset).toStringAsFixed(3),
                  '-i',
                  _long(f),
                  '-map',
                  '0:${pr.streamIndex}',
                  '-frames:v',
                  '1',
                  '-vf',
                  "scale='min(960,iw)':'min(960,ih)':force_original_aspect_ratio=decrease",
                  '-q:v',
                  '5',
                  '-y',
                  tmp,
                ],
            timeout: const Duration(seconds: 20));
      }
      final bytes = await File(tmp).readAsBytes();
      if (bytes.isEmpty) throw 'preview kosong';
      _previewCache[key] = bytes;
      while (_previewCache.length > 60) {
        _previewCache.remove(_previewCache.keys.first);
      }
      if (gen == _previewGen && loadGen == _loadGen && mounted) {
        setState(() => previewBytes = bytes);
      }
      if (playing) _prefetchPreview(at + 0.1);
    } catch (e) {
      if (gen == _previewGen && loadGen == _loadGen && mounted && !playing) {
        _setStatus('Preview gagal di ${fmtTime(at)}: ${_friendlyError(e)}');
      }
    } finally {
      try {
        await File(tmp).delete();
      } catch (_) {}
      _previewBusy = false;
      if (_previewPending) {
        _previewPending = false;
        _fetchPreview();
      }
    }
  }

  void _prefetchPreview(double at) {
    if (at >= duration || _previewBusy) return;
    final key = '$file|${at.toStringAsFixed(1)}';
    if (_previewCache.containsKey(key)) return;
    // Prefetch frame berikutnya pas play biar tick berikutnya instan.
    Future.delayed(const Duration(milliseconds: 30), () {
      if (playing && !_previewBusy && mounted) {
        final saved = pos;
        _setPos(at);
        _fetchPreview().then((_) {
          if (playing && mounted && pos == at) _setPos(saved + 0.1);
        });
      }
    });
  }

  void _seek(double v, {bool fromPlay = false}) {
    _setPos(((v * 10).round() / 10).clamp(0.0, math.max(0.0, duration)));
    _requestPreview(immediate: fromPlay);
  }

  DateTime? _playStartWall;
  double _playStartPos = 0;

  void _togglePlay() {
    if (!hasFile || busy || picking) return;
    _playTimer?.cancel();
    if (playing) {
      setState(() => playing = false);
      return;
    }
    if (pos >= duration - 0.05) _setPos(0);
    setState(() => playing = true);
    _playStartWall = DateTime.now();
    _playStartPos = pos;
    _requestPreview(immediate: true);
    _playTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      // Posisi dari jam dinding, ora drift ngikutin timer.
      final elapsed =
          DateTime.now().difference(_playStartWall!).inMilliseconds / 1000;
      final target = _playStartPos + elapsed;
      if (target >= duration) {
        _playTimer?.cancel();
        if (mounted) setState(() => playing = false);
        _seek(duration, fromPlay: true);
      } else {
        _seek(target, fromPlay: true);
      }
    });
  }

  void _stopPlay() {
    _playTimer?.cancel();
    if (playing && mounted) setState(() => playing = false);
  }

  // ---------- extractor / cutter ----------
  List<String> _imageFilter({required bool png}) {
    final pr = probe!;
    return [
      if (pr.sar != 1) "scale=trunc(iw*${pr.sar}/2)*2:ih,setsar=1",
      if (pr.isHdr && !png)
        'zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,'
            'tonemap=tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv,format=yuv420p',
      if (pr.isHdr && png)
        'zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,'
            'tonemap=tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv,format=rgb24',
    ];
  }

  Future<void> _saveFrame() async {
    final f = file;
    final pr = probe;
    if (f == null || pr == null || busy || picking) return;
    _stopPlay();
    // Snapshot parameter + kunci busy sinkron sebelum await apa pun.
    final snapPng = p.formatPng, snapQ = qualityToQ(p.quality);
    final snapOut = p.outDir, snapStem = _stem;
    final at = math.min(pos, math.max(0.0, duration - 0.05));
    setState(() {
      busy = true;
      status = 'Menyimpan frame ${snapPng ? 'PNG' : 'JPG'}…';
    });
    String? partial, out;
    try {
      await _ensureOutDir(snapOut);
      final ext = snapPng ? 'png' : 'jpg';
      out = _claimFile(snapOut, '$snapStem-frame-${_stamp(at)}', ext);
      partial = '$out.partial.$ext';
      List<String> build(bool hw) => [
            '-hide_banner',
            '-loglevel',
            'error',
            if (pr.codec == 'vp9' && snapPng) ...['-c:v', 'libvpx-vp9'],
            if (hw) ..._hwArgs,
            '-threads',
            '6',
            '-ss',
            (at + pr.startOffset).toStringAsFixed(3),
            '-i',
            _long(f),
            '-map',
            '0:${pr.streamIndex}',
            '-frames:v',
            '1',
            if (_imageFilter(png: snapPng).isNotEmpty) ...[
              '-vf',
              _imageFilter(png: snapPng).join(',')
            ],
            if (snapPng && p.pngFast) ...['-compression_level', '1'],
            if (!snapPng) ...['-q:v', '$snapQ'],
            '-y',
            _long(partial!),
          ];
      try {
        await _ffmpegOk(build, timeout: const Duration(seconds: 60));
      } catch (_) {
        if (!pr.isHdr) rethrow;
        await _ffmpegOk(
            (hw) => [
                  '-hide_banner',
                  '-loglevel',
                  'error',
                  if (hw) ..._hwArgs,
                  '-ss',
                  (at + pr.startOffset).toStringAsFixed(3),
                  '-i',
                  _long(f),
                  '-map',
                  '0:${pr.streamIndex}',
                  '-frames:v',
                  '1',
                  if (!snapPng) ...['-q:v', '$snapQ'],
                  '-y',
                  _long(partial!),
                ],
            timeout: const Duration(seconds: 60));
      }
      await _validateFile(partial, 'Simpan frame');
      await File(_long(partial)).rename(_long(out));
      _setStatus('Frame kesimpan: $out');
    } catch (e) {
      var note = '';
      if (partial != null && !await _deleteQuiet(partial)) {
        note = ' File parsial gagal dihapus: $partial';
      }
      if (out != null) await _deleteQuiet(out);
      _setStatus('Gagal simpan frame: ${_friendlyError(e)}$note');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  double get _batchEstBytes {
    final pr = probe;
    if (pr == null) return 0;
    final px = pr.dispW * pr.dispH;
    final per = p.formatPng ? px * (p.pngFast ? 1.4 : 1.1) : px * 0.25;
    return per * batchEst;
  }

  String _fmtBytes(double b) {
    if (b >= 1 << 30) return '${fmtNum(b / (1 << 30), 1)} GB';
    if (b >= 1 << 20) return '${fmtNum(b / (1 << 20), 0)} MB';
    return '${fmtNum(b / 1024, 0)} KB';
  }

  Future<void> _saveBatch() async {
    final f = file;
    final pr = probe;
    if (f == null || pr == null || busy || picking) return;
    if (batchEnd <= batchStart) {
      _setStatus('Rentang batch kosong.');
      return;
    }
    final count = batchEst;
    if (count > 5000) {
      _setStatus(
          'Kebanyakan: $count frame. Naikin interval / pendekin rentang.');
      return;
    }
    _stopPlay();
    final snapPng = p.formatPng, snapQ = qualityToQ(p.quality);
    final snapOut = p.outDir, snapStem = _stem;
    final snapStart = batchStart, snapEnd = batchEnd;
    final snapEff = eff, snapUnique = p.batchUnique;
    final snapEstBytes = _batchEstBytes;
    setState(() {
      busy = true;
      status = 'Mengambil ±$count frame… 0%';
    });
    _cancelled = false;
    String? partialDir, finalDir;
    try {
      await _ensureOutDir(snapOut);
      final free = await _freeBytes(snapOut);
      if (free != null && snapEstBytes > free * 0.95) {
        throw 'Ruang disk ora cukup: estimasi ${_fmtBytes(snapEstBytes)}, '
            'sisa ${_fmtBytes(free.toDouble())}.';
      }
      final ext = snapPng ? 'png' : 'jpg';
      final modeTag = snapUnique ? 'unik' : 'interval';
      final base =
          '$snapStem-frames-${_stamp(snapStart)}-tiap${fmtDur(snapEff).replaceAll(',', '_')}dtk-$modeTag';
      finalDir = _claimDir(snapOut, base);
      partialDir = '$finalDir.partial';
      await Directory(_long(partialDir)).create();
      final vf = [
        ..._imageFilter(png: snapPng),
        'fps=${(1 / snapEff).toStringAsFixed(6)}:round=near:eof_action=pass',
      ].join(',');
      List<String> build(bool hw) => [
            '-hide_banner',
            '-loglevel',
            'error',
            '-stats',
            if (pr.codec == 'vp9' && snapPng) ...['-c:v', 'libvpx-vp9'],
            if (hw) ..._hwArgs,
            '-threads',
            '6',
            '-ss',
            (snapStart + pr.startOffset).toStringAsFixed(3),
            '-t',
            (snapEnd - snapStart).toStringAsFixed(3),
            '-i',
            _long(f),
            '-map',
            '0:${pr.streamIndex}',
            '-vf',
            vf,
            if (snapPng && p.pngFast) ...['-compression_level', '1'],
            if (!snapPng) ...['-q:v', '$snapQ'],
            '-y',
            _long('$partialDir${Platform.pathSeparator}frame-%04d.$ext'),
          ];
      try {
        await _ffmpegProgress(
            build, snapEnd - snapStart, 'Mengambil ±$count frame…');
      } catch (_) {
        if (!pr.isHdr || _cancelled) rethrow;
        final vf2 =
            'fps=${(1 / snapEff).toStringAsFixed(6)}:round=near:eof_action=pass';
        await _ffmpegProgress(
            (hw) => [
                  '-hide_banner',
                  '-loglevel',
                  'error',
                  '-stats',
                  if (hw) ..._hwArgs,
                  '-threads',
                  '6',
                  '-ss',
                  (snapStart + pr.startOffset).toStringAsFixed(3),
                  '-t',
                  (snapEnd - snapStart).toStringAsFixed(3),
                  '-i',
                  _long(f),
                  '-map',
                  '0:${pr.streamIndex}',
                  '-vf',
                  vf2,
                  if (!snapPng) ...['-q:v', '$snapQ'],
                  '-y',
                  _long('$partialDir${Platform.pathSeparator}frame-%04d.$ext'),
                ],
            snapEnd - snapStart,
            'Mengambil ±$count frame…');
      }
      final files = Directory(_long(partialDir))
          .listSync()
          .whereType<File>()
          .where((x) => x.lengthSync() > 0)
          .length;
      if (files == 0) {
        throw 'Batch gagal: 0 frame kebentuk (rentang/interval ora kena frame).';
      }
      await Directory(_long(partialDir)).rename(_long(finalDir));
      _setStatus('Batch kesimpan $files frame di: $finalDir');
    } catch (e) {
      var note = '';
      if (partialDir != null && !await _deleteQuiet(partialDir, dir: true)) {
        note = ' Folder parsial gagal dihapus: $partialDir';
      }
      if (finalDir != null) await _deleteQuiet(finalDir, dir: true);
      _setStatus(_cancelled
          ? 'Batch dibatalkan, folder parsial dihapus.$note'
          : 'Gagal batch: ${_friendlyError(e)}$note');
    } finally {
      if (mounted) {
        setState(() => busy = false);
        progressN.value = null;
      }
    }
  }

  Future<void> _doCut() async {
    final f = file;
    final pr = probe;
    if (f == null || pr == null || busy || picking) return;
    if (cutEnd <= cutStart) {
      _setStatus('Rentang potong kosong. Set Mulai & Selesai dulu.');
      return;
    }
    _stopPlay();
    final snapFast = p.cutFast, snapOut = p.outDir, snapStem = _stem;
    final snapStart = cutStart, snapEnd = cutEnd;
    final snapGpu = p.cutGpu && qsvEncode && gpuUsable;
    setState(() {
      busy = true;
      status =
          snapFast ? 'Memotong (cepat)… 0%' : 'Memotong akurat (re-encode)… 0%';
    });
    _cancelled = false;
    String? partial, out;
    try {
      await _ensureOutDir(snapOut);
      out = _claimFile(snapOut,
          '$snapStem-potong-${_stamp(snapStart)}-${_stamp(snapEnd)}', 'mp4');
      partial = '$out.partial.mp4';
      List<String> args(
              {required bool subs, required bool gpu, required bool hw}) =>
          [
            '-hide_banner',
            '-loglevel',
            'error',
            '-stats',
            if (hw) ..._hwArgs,
            '-threads',
            '6',
            '-ss',
            (snapStart + pr.startOffset).toStringAsFixed(3),
            '-t',
            (snapEnd - snapStart).toStringAsFixed(3),
            '-i',
            _long(f),
            if (snapFast) ...[
              '-map',
              '0:${pr.streamIndex}',
              if (pr.hasAudio) ...['-map', '0:a?'],
              '-c',
              'copy',
              '-avoid_negative_ts',
              'make_zero',
              '-movflags',
              '+faststart',
            ] else ...[
              '-map',
              '0:${pr.streamIndex}',
              '-map',
              '0:a?',
              if (subs && pr.hasSubtitle) ...['-map', '0:s?'],
              '-vf',
              [
                if (pr.sar != 1) "scale=trunc(iw*${pr.sar}/2)*2:ih,setsar=1",
                if (pr.isHdr)
                  'zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,'
                      'tonemap=tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv',
                'scale=trunc(iw/2)*2:trunc(ih/2)*2',
                'format=yuv420p',
                'fps=${fps > 0 ? fps : 30}',
              ].join(','),
              if (gpu) ...[
                '-c:v',
                'h264_qsv',
                '-global_quality',
                '19',
                '-look_ahead',
                '1',
              ] else ...[
                '-c:v',
                'libx264',
                '-preset',
                'veryfast',
                '-crf',
                '18',
              ],
              '-pix_fmt',
              'yuv420p',
              '-c:a',
              'aac',
              '-b:a',
              '192k',
              if (subs && pr.hasSubtitle) ...['-c:s', 'mov_text'],
              '-movflags',
              '+faststart',
            ],
            '-y',
            _long(partial!),
          ];
      final label = snapFast ? 'Memotong (cepat)…' : 'Memotong akurat…';
      try {
        await _ffmpegProgress((hw) => args(subs: true, gpu: snapGpu, hw: hw),
            snapEnd - snapStart, label,
            allowHwFallback: false);
      } catch (e) {
        if (_cancelled) rethrow;
        final msg = e.toString().toLowerCase();
        if (snapGpu) {
          _setStatus('GPU gagal, ulang pake CPU…');
          await _ffmpegProgress((hw) => args(subs: true, gpu: false, hw: false),
              snapEnd - snapStart, label,
              allowHwFallback: false);
        } else if (!snapFast &&
            pr.hasSubtitle &&
            (msg.contains('subtitle') || msg.contains('mov_text'))) {
          await _ffmpegProgress((hw) => args(subs: false, gpu: false, hw: hw),
              snapEnd - snapStart, label);
        } else if (snapFast) {
          // Copy gagal (codec/subtitle aneh): retry video aja.
          await _ffmpegProgress(
              (hw) => [
                    '-hide_banner',
                    '-loglevel',
                    'error',
                    '-stats',
                    '-ss',
                    (snapStart + pr.startOffset).toStringAsFixed(3),
                    '-t',
                    (snapEnd - snapStart).toStringAsFixed(3),
                    '-i',
                    _long(f),
                    '-map',
                    '0:${pr.streamIndex}',
                    '-c',
                    'copy',
                    '-avoid_negative_ts',
                    'make_zero',
                    '-movflags',
                    '+faststart',
                    '-y',
                    _long(partial!),
                  ],
              snapEnd - snapStart,
              label,
              allowHwFallback: false);
        } else {
          rethrow;
        }
      }
      await _validateCut(partial, snapEnd - snapStart);
      await File(_long(partial)).rename(_long(out));
      _setStatus('Video kepotong: $out');
    } catch (e) {
      var note = '';
      if (partial != null && !await _deleteQuiet(partial)) {
        note = ' File parsial gagal dihapus: $partial';
      }
      if (out != null) await _deleteQuiet(out);
      _setStatus(_cancelled
          ? 'Potong dibatalkan, file parsial dihapus.$note'
          : 'Gagal potong: ${_friendlyError(e)}$note');
    } finally {
      if (mounted) {
        setState(() => busy = false);
        progressN.value = null;
      }
    }
  }

  // ---------- UI pieces ----------
  Widget _pillBtn(String label, IconData icon, VoidCallback? onTap,
      {bool primary = false, bool small = false, double? width}) {
    final enabled = onTap != null;
    final fg =
        !enabled ? const Color(0xFF888888) : (primary ? t.activeText : t.text);
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: ExcludeSemantics(
        child: Focus(
          canRequestFocus: false,
          child: SizedBox(
            width: width,
            height: small ? 34 : 38,
            child: Material(
              color: !enabled
                  ? (p.dark ? const Color(0xFF2B2B2B) : const Color(0xFFE7E7E7))
                  : (primary ? t.activeBg : t.btn),
              shape: StadiumBorder(
                  side: primary
                      ? BorderSide.none
                      : BorderSide(color: t.btnBorder)),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, size: 15, color: fg),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(label,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: fg)),
                        ),
                      ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _chip(String label, bool active, VoidCallback? onTap,
      {IconData? icon}) {
    return Semantics(
      button: true,
      selected: active,
      enabled: onTap != null,
      label: label,
      child: ExcludeSemantics(
        child: Focus(
          canRequestFocus: false,
          child: SizedBox(
            height: 36,
            child: Material(
              color: active ? t.activeBg : t.chip,
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (icon != null) ...[
                          Icon(icon,
                              size: 13,
                              color: active ? t.activeText : t.chipText),
                          const SizedBox(width: 5),
                        ],
                        Flexible(
                          child: Text(label,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: active ? t.activeText : t.chipText)),
                        ),
                      ]),
                ),
              ),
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
        button: true,
        selected: active,
        label: label,
        child: ExcludeSemantics(
          child: Focus(
            canRequestFocus: false,
            child: Material(
              color: active ? t.activeBg : Colors.transparent,
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap:
                    busy || picking ? null : () => setState(() => menu = idx),
                child: SizedBox(
                  height: 32,
                  child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon,
                            size: 15, color: active ? t.activeText : t.tabText),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(label,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: active ? t.activeText : t.tabText)),
                        ),
                      ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _circleBtn(IconData icon, VoidCallback? onTap, String tip) {
    return Tooltip(
      message: tip,
      child: Semantics(
        button: true,
        enabled: onTap != null,
        label: tip,
        child: ExcludeSemantics(
          child: Focus(
            canRequestFocus: false,
            child: Material(
              color: t.iconBtn,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onTap,
                child: SizedBox(
                    width: 36,
                    height: 36,
                    child: Icon(icon,
                        size: 18, color: onTap == null ? t.muted : t.text)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _lab(String s) => Text(s,
      style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
          color: t.lab));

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
    return ValueListenableBuilder<double?>(
      valueListenable: progressN,
      builder: (_, progress, __) {
        if (progress == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 6,
                  backgroundColor: t.track,
                  color: t.fill,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text('${(progress * 100).round()}%',
                style: TextStyle(
                    fontSize: 11, fontWeight: FontWeight.w700, color: t.muted)),
            const SizedBox(width: 8),
            _pillBtn('Batal', Icons.close, _cancelActive,
                small: true, width: 84),
          ]),
        );
      },
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final k = event.logicalKey;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final alt = HardwareKeyboard.instance.isAltPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (event is KeyDownEvent && ctrl && !alt && k == LogicalKeyboardKey.keyO) {
      _openFile();
      return KeyEventResult.handled;
    }
    if (ctrl || alt) return KeyEventResult.ignored;
    if (event is KeyDownEvent && k == LogicalKeyboardKey.escape) {
      if (busy) {
        _cancelActive();
      } else {
        _stopPlay();
      }
      return KeyEventResult.handled;
    }
    if (busy || picking) return KeyEventResult.ignored;
    if (event is KeyDownEvent && k == LogicalKeyboardKey.space) {
      _togglePlay();
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      if (k == LogicalKeyboardKey.arrowLeft) {
        _stopPlay();
        _seek(pos - (shift ? 1 : 0.1));
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowRight) {
        _stopPlay();
        _seek(pos + (shift ? 1 : 0.1));
        return KeyEventResult.handled;
      }
    }
    if (event is KeyDownEvent && k == LogicalKeyboardKey.keyS && hasFile) {
      _saveFrame();
      return KeyEventResult.handled;
    }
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
          Container(
            width: double.infinity,
            height: 56,
            decoration: BoxDecoration(
                color: t.topbar,
                border: Border(bottom: BorderSide(color: t.barBorder))),
            padding: const EdgeInsets.fromLTRB(14, 10, 16, 10),
            child: Row(children: [
              Image.asset(
                  p.dark
                      ? 'assets/conkframe-logo-white.png'
                      : 'assets/conkframe-logo-black.png',
                  width: 28,
                  height: 28),
              const SizedBox(width: 7),
              Text('ConkFrame',
                  style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: t.text)),
              const SizedBox(width: 10),
              Container(width: 1, height: 20, color: t.divider),
              const SizedBox(width: 10),
              Expanded(
                child: Tooltip(
                  message: hasFile ? '$fileName • $fileMeta' : 'Video ke foto',
                  child: Text(
                      hasFile
                          ? '$fileName  •  ${probe!.dispW}×${probe!.dispH}'
                          : 'Video ke foto',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: t.muted)),
                ),
              ),
              const SizedBox(width: 8),
              Row(mainAxisSize: MainAxisSize.min, children: [
                _circleBtn(
                    p.dark ? Icons.light_mode : Icons.dark_mode,
                    busy || picking
                        ? null
                        : () {
                            setState(() => p.dark = !p.dark);
                            _savePrefs();
                            _syncTitlebar();
                          },
                    p.dark ? 'Mode Terang' : 'Mode Gelap'),
                const SizedBox(width: 8),
                _pillBtn('Buka Video', Icons.file_upload_outlined,
                    busy || picking ? null : _openFile,
                    primary: true, width: 118),
              ]),
            ]),
          ),
          Expanded(
            child: LayoutBuilder(builder: (context, c) {
              final inspectorW = (c.maxWidth * 0.27).clamp(260.0, 300.0);
              return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: _previewArea()),
                              const SizedBox(height: 11),
                              ValueListenableBuilder<double>(
                                valueListenable: posN,
                                builder: (_, posV, __) => Row(children: [
                                  Flexible(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: Text(fmtTime(posV),
                                          style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: t.muted)),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 6,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8),
                                      child: SliderTheme(
                                        data: _sliderTheme,
                                        child: Semantics(
                                          label:
                                              'Posisi video ${fmtTime(posV)}',
                                          child: Slider(
                                            min: 0,
                                            max: math.max(duration, 0.1),
                                            value: posV
                                                .clamp(0.0,
                                                    math.max(duration, 0.1))
                                                .toDouble(),
                                            onChanged:
                                                hasFile && !busy && !picking
                                                    ? (v) {
                                                        _stopPlay();
                                                        _seek(v);
                                                      }
                                                    : null,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Flexible(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerRight,
                                      child: Text(fmtTime(duration),
                                          textAlign: TextAlign.right,
                                          style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: t.muted)),
                                    ),
                                  ),
                                ]),
                              ),
                              const SizedBox(height: 11),
                              Row(children: [
                                Expanded(
                                  child: Tooltip(
                                    message: status,
                                    child: SelectableText(
                                        '${busy ? '⏳ ' : '● '}$status',
                                        maxLines: 1,
                                        style: TextStyle(
                                            fontSize: 11, color: t.muted)),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Tooltip(
                                  message: 'Buka folder simpan: ${p.outDir}',
                                  child: InkWell(
                                    onTap: busy || picking
                                        ? null
                                        : () async {
                                            try {
                                              await _ensureOutDir(p.outDir);
                                              await Process.start(
                                                  _explorer, [p.outDir]);
                                            } catch (e) {
                                              _setStatus(
                                                  'Folder ora bisa dibuka: ${_friendlyError(e)}');
                                            }
                                          },
                                    child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text('·  ',
                                              style: TextStyle(
                                                  fontSize: 11,
                                                  color: t.muted)),
                                          Icon(Icons.folder_outlined,
                                              size: 14, color: t.muted),
                                          const SizedBox(width: 6),
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(
                                                maxWidth: 240),
                                            child: Text(p.outDir,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                    fontSize: 11,
                                                    color: t.muted)),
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
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 16),
                      decoration: BoxDecoration(
                        color: t.inspector,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              height: 38,
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                  color: t.tabs,
                                  borderRadius: BorderRadius.circular(19)),
                              child: Row(children: [
                                _miniTab('Frame', Icons.center_focus_weak, 0),
                                const SizedBox(width: 2),
                                _miniTab('Potong', Icons.content_cut, 1),
                              ]),
                            ),
                            const SizedBox(height: 10),
                            Expanded(
                                child: menu == 0
                                    ? _frameInspector()
                                    : _cutInspector()),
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
      onTap: busy || picking
          ? null
          : hasFile
              ? _togglePlay
              : _openFile,
      child: LayoutBuilder(builder: (context, c) {
        final aspect = probe?.aspect ?? 16 / 9;
        double w = c.maxWidth, h = w / aspect;
        if (h > c.maxHeight) {
          h = c.maxHeight;
          w = h * aspect;
        }
        return Center(
          child: RepaintBoundary(
            child: Container(
              width: w,
              height: h,
              decoration: BoxDecoration(
                color: t.emptyBg,
                borderRadius: BorderRadius.circular(14),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(fit: StackFit.expand, children: [
                if (previewBytes != null)
                  Image.memory(previewBytes!,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      cacheWidth: (w * MediaQuery.of(context).devicePixelRatio)
                          .round()
                          .clamp(320, 1280))
                else
                  Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Image.asset(
                          p.dark
                              ? 'assets/conkframe-logo-white.png'
                              : 'assets/conkframe-logo-black.png',
                          width: 72,
                          height: 72),
                      const SizedBox(height: 8),
                      Text(hasFile ? 'Memuat preview…' : 'Belum ada video',
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: t.text)),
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
                    left: 12,
                    bottom: 12,
                    child: ValueListenableBuilder<double>(
                      valueListenable: posN,
                      builder: (_, posV, __) => Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 5),
                        decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.65),
                            borderRadius: BorderRadius.circular(16)),
                        child: Text(
                            '${fmtTime(posV)} / ${fmtTime(duration)}${playing ? '' : ' • tanpa audio'}',
                            style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Colors.white)),
                      ),
                    ),
                  ),
                if (hasFile)
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: Tooltip(
                      message: playing ? 'Pause (Space)' : 'Play (Space)',
                      child: Semantics(
                        button: true,
                        label: playing ? 'Pause' : 'Play',
                        child: ExcludeSemantics(
                          child: Focus(
                            canRequestFocus: false,
                            child: Material(
                              color: Colors.white,
                              shape: const CircleBorder(),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: busy || picking ? null : _togglePlay,
                                child: SizedBox(
                                  width: 36,
                                  height: 36,
                                  child: Icon(
                                      playing ? Icons.pause : Icons.play_arrow,
                                      size: 18,
                                      color: const Color(0xFF111111)),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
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
        message: p.outDir,
        child: Text(p.outDir,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: t.muted)),
      ),
      const SizedBox(height: 7),
      _pillBtn('Ganti Folder', Icons.folder_outlined,
          busy || picking ? null : _changeFolder,
          small: true),
    ]);
  }

  Widget _infoSection() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _lab('INFO VIDEO'),
      const SizedBox(height: 7),
      Text(hasFile ? '$fileName\n$fileMeta' : 'Belum ada video kebuka.',
          overflow: TextOverflow.ellipsis,
          maxLines: 3,
          style: TextStyle(fontSize: 11, color: t.muted, height: 1.5)),
    ]);
  }

  Widget _settingsSection() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _lab('AKSELERASI GPU (QUICKSYNC)'),
      const SizedBox(height: 7),
      Row(children: [
        for (final (i, mode) in ['auto', 'on', 'off'].indexed) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: _chip(
                mode == 'auto' ? 'Auto' : (mode == 'on' ? 'On' : 'Off'),
                p.gpuMode == mode,
                busy || picking
                    ? null
                    : () {
                        setState(() => p.gpuMode = mode);
                        _savePrefs();
                      }),
          ),
        ],
      ]),
      const SizedBox(height: 4),
      Text(
          qsvDecode
              ? 'QuickSync kedeteksi di laptop ini.'
              : 'QuickSync ora kedeteksi, jalan pake CPU.',
          style: TextStyle(fontSize: 11, color: t.muted)),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: _chip(
              'PNG cepat',
              p.pngFast,
              busy || picking
                  ? null
                  : () {
                      setState(() => p.pngFast = !p.pngFast);
                      _savePrefs();
                    }),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _chip(
              'Potong GPU',
              p.cutGpu,
              busy || picking
                  ? null
                  : () {
                      setState(() => p.cutGpu = !p.cutGpu);
                      _savePrefs();
                    }),
        ),
      ]),
      const SizedBox(height: 4),
      Text('PNG cepat: lossless, file +13% tapi batch ~35% lebih cepet.',
          style: TextStyle(fontSize: 11, color: t.muted)),
    ]);
  }

  Widget _rangeRow(String label, double value, VoidCallback? onSet) {
    return Row(children: [
      Expanded(child: _timeBox(label, value)),
      const SizedBox(width: 7),
      _pillBtn('Set Posisi', Icons.gps_fixed, onSet, small: true, width: 104),
    ]);
  }

  Widget _timeBox(String label, double v) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
          color: t.timeBox, borderRadius: BorderRadius.circular(10)),
      child: Row(children: [
        Flexible(
          child: Text(label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 10, fontWeight: FontWeight.w800, color: t.muted)),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(fmtTime(v),
                style: TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w800, color: t.text)),
          ),
        ),
      ]),
    );
  }

  Widget _frameInspector() {
    final batchInfo = hasFile
        ? 'Sumber ${fmtDur(fps)} fps • efektif ${fmtNum(eff, 3)} dtk • '
            '±$batchEst frame ${p.batchUnique ? 'unik' : '(duplikat boleh)'} • '
            'estimasi ${_fmtBytes(_batchEstBytes)}'
        : 'Buka video dulu buat batch.';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: SingleChildScrollView(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _lab('FORMAT'),
            const SizedBox(height: 7),
            Row(children: [
              Expanded(
                  child: _chip(
                      'PNG',
                      p.formatPng,
                      busy || picking
                          ? null
                          : () {
                              setState(() => p.formatPng = true);
                              _savePrefs();
                            })),
              const SizedBox(width: 7),
              Expanded(
                  child: _chip(
                      'JPG',
                      !p.formatPng,
                      busy || picking
                          ? null
                          : () {
                              setState(() => p.formatPng = false);
                              _savePrefs();
                            })),
            ]),
            const SizedBox(height: 10),
            Opacity(
              opacity: p.formatPng ? 0.55 : 1,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _lab('KUALITAS JPG · ${p.quality.round()}%'),
                    SliderTheme(
                      data: _sliderTheme,
                      child: Slider(
                        min: 50,
                        max: 100,
                        value: p.quality,
                        onChanged: p.formatPng || busy || picking
                            ? null
                            : (v) {
                                setState(() => p.quality = v);
                                _savePrefs();
                              },
                      ),
                    ),
                  ]),
            ),
            _pillBtn('Simpan Frame', Icons.image_outlined,
                hasFile && !busy && !picking ? _saveFrame : null,
                primary: true),
            const SizedBox(height: 10),
            Container(height: 1, color: t.divider),
            const SizedBox(height: 10),
            _lab('BATCH TIAP (DTK)'),
            const SizedBox(height: 7),
            Row(children: [
              for (final (i, v) in [0.1, 0.5, 1.0, 2.0, 5.0].indexed) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: _chip(
                      fmtDur(v),
                      p.interval == v,
                      busy || picking
                          ? null
                          : () {
                              setState(() => p.interval = v);
                              _savePrefs();
                            }),
                ),
              ],
            ]),
            const SizedBox(height: 7),
            Row(children: [
              Expanded(
                child: _chip(
                    'Frame unik',
                    p.batchUnique,
                    busy || picking
                        ? null
                        : () {
                            setState(() => p.batchUnique = true);
                            _savePrefs();
                          }),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _chip(
                    'Sesuai interval',
                    !p.batchUnique,
                    busy || picking
                        ? null
                        : () {
                            setState(() => p.batchUnique = false);
                            _savePrefs();
                          }),
              ),
            ]),
            const SizedBox(height: 10),
            _lab('RENTANG BATCH'),
            const SizedBox(height: 7),
            _rangeRow(
                'Mulai',
                batchStart,
                hasFile && !busy && !picking
                    ? () => setState(() {
                          batchStart = pos;
                          if (batchEnd < batchStart) batchEnd = batchStart;
                        })
                    : null),
            const SizedBox(height: 7),
            _rangeRow(
                'Selesai',
                batchEnd,
                hasFile && !busy && !picking
                    ? () => setState(() {
                          batchEnd = pos;
                          if (batchStart > batchEnd) batchStart = batchEnd;
                        })
                    : null),
            const SizedBox(height: 7),
            Text('${fmtTime(batchStart)} – ${fmtTime(batchEnd)}\n$batchInfo',
                style: TextStyle(fontSize: 11, color: t.muted, height: 1.45)),
            if (batchEst > 1000)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                    '⚠ $batchEst frame itu banyak bang, prosesnya lama. JPG lebih cepet dari PNG.',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: t.warn)),
              ),
            const SizedBox(height: 10),
            Container(height: 1, color: t.divider),
            const SizedBox(height: 10),
            _folderSection(),
            const SizedBox(height: 10),
            _infoSection(),
            const SizedBox(height: 10),
            Container(height: 1, color: t.divider),
            const SizedBox(height: 10),
            _settingsSection(),
          ]),
        ),
      ),
      _progressBar(),
      const SizedBox(height: 10),
      _pillBtn('Ambil Batch', Icons.layers_outlined,
          hasFile && !busy && !picking ? _saveBatch : null),
    ]);
  }

  Widget _cutInspector() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: SingleChildScrollView(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _lab('TITIK MULAI'),
            const SizedBox(height: 7),
            _rangeRow(
                'Mulai',
                cutStart,
                hasFile && !busy && !picking
                    ? () => setState(() {
                          cutStart = pos;
                          if (cutEnd < cutStart) cutEnd = cutStart;
                        })
                    : null),
            const SizedBox(height: 10),
            _lab('TITIK SELESAI'),
            const SizedBox(height: 7),
            _rangeRow(
                'Selesai',
                cutEnd,
                hasFile && !busy && !picking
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
              Expanded(
                  child: _chip(
                      'Cepat',
                      p.cutFast,
                      busy || picking
                          ? null
                          : () {
                              setState(() => p.cutFast = true);
                              _savePrefs();
                            },
                      icon: Icons.bolt)),
              const SizedBox(width: 7),
              Expanded(
                  child: _chip(
                      'Akurat',
                      !p.cutFast,
                      busy || picking
                          ? null
                          : () {
                              setState(() => p.cutFast = false);
                              _savePrefs();
                            },
                      icon: Icons.gps_fixed)),
            ]),
            const SizedBox(height: 7),
            Text(
                p.cutFast
                    ? 'Cepat: tanpa re-encode, mulai ikut keyframe (bisa meleset beberapa detik)'
                    : 'Akurat: re-encode presisi 0,1 detik${p.cutGpu && qsvEncode ? ', GPU QuickSync' : ', CPU x264'}',
                style: TextStyle(fontSize: 11, color: t.muted, height: 1.45)),
            const SizedBox(height: 10),
            Container(height: 1, color: t.divider),
            const SizedBox(height: 10),
            _folderSection(),
            const SizedBox(height: 10),
            _infoSection(),
            const SizedBox(height: 10),
            Container(height: 1, color: t.divider),
            const SizedBox(height: 10),
            _settingsSection(),
          ]),
        ),
      ),
      _progressBar(),
      const SizedBox(height: 10),
      _pillBtn('Potong Video', Icons.content_cut,
          hasFile && !busy && !picking ? _doCut : null,
          primary: true),
    ]);
  }
}
