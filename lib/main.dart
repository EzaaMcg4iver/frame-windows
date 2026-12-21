// ignore_for_file: deprecated_member_use
// Frame v0.6.0 Flutter Windows by Becca Labs — redesign brand kit mono,
// logo Stacked Frames. ffmpeg.exe wajib sebelahan Frame.exe (installer).
// Pipeline installer-only, tanpa updater.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';

const kVersion = '0.6.0';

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
  runApp(FrameApp(initialFile: initial));
}

class FrameApp extends StatelessWidget {
  final String? initialFile;
  const FrameApp({super.key, this.initialFile});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Frame',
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
  // Token brand kit Becca Labs persis.
  Color get bg => dark ? const Color(0xFF0E0E12) : const Color(0xFFFAFAFC);
  Color get card => dark ? const Color(0xFF16161C) : const Color(0xFFFFFFFF);
  Color get container =>
      dark ? const Color(0xFF1C1C22) : const Color(0xFFF0F0F4);
  Color get barBorder =>
      dark ? const Color(0xFF2C2C35) : const Color(0xFFE4E4EA);
  Color get borderHover =>
      dark ? const Color(0xFF3A3A46) : const Color(0xFFC9C9D4);
  Color get tabs => container;
  Color get tabText => muted;
  Color get activeBg =>
      dark ? const Color(0xFFFFFFFF) : const Color(0xFF111114);
  Color get activeText =>
      dark ? const Color(0xFF111114) : const Color(0xFFFFFFFF);
  Color get text => dark ? const Color(0xFFF4F4F6) : const Color(0xFF111114);
  Color get muted => dark ? const Color(0xFFA3A3AF) : const Color(0xFF6B6B76);
  Color get btn => card;
  Color get btnBorder => barBorder;
  Color get chip => container;
  Color get chipText => text;
  Color get track => container;
  Color get fill => text;
  Color get emptyBg => container;
  Color get topbar => bg;
  Color get inspector => card;
  Color get iconBtn => container;
  Color get timeBox => container;
  Color get divider => barBorder;
  Color get lab => muted;
  Color get warn => text; // mono total, ora ada warna aksen
}

class Job {
  final String kind, input;
  String output = '', status = 'jalan';
  double progress = 0;
  Job(this.kind, this.input);
}

class HomePage extends StatefulWidget {
  final String? initialFile;
  const HomePage({super.key, this.initialFile});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  static const _dropChannel = MethodChannel('frame/drop');
  static const _windowChannel = MethodChannel('frame/window');
  static const _imageExts = ['png', 'jpg', 'jpeg', 'webp', 'bmp'];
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
  int page =
      0; // 0 Beranda 1 Convert 2 Potong Video 3 Potong Gambar 4 Antrian 5 Riwayat 6 Pengaturan
  final jobs = <Job>[];
  final jobsN = ValueNotifier<int>(0);
  List<HistoryEntry> history = [];
  // Potong Gambar
  String? cropFile;
  Uint8List? cropBytes;
  int cropImgW = 0, cropImgH = 0;
  final cropRectN = ValueNotifier<CropRect>(CropRect.full);
  double? cropRatio = 4 / 5;
  int cropRot = 0; // quarter turns clockwise
  bool cropFlip = false, cropPng = true;
  double cropQuality = 95;
  String? file;
  String fileName = '';
  ProbeInfo? probe;
  double pos = 0;
  double batchStart = 0, batchEnd = 0;
  double cutStart = 0, cutEnd = 0;
  bool busy = false, playing = false, picking = false;
  final statusN = ValueNotifier<String>('Siap. Buka video dulu bang.');
  String get status => statusN.value;
  set status(String s) => statusN.value = s;
  final previewN = ValueNotifier<Uint8List?>(null);
  final filmstripN = ValueNotifier<List<Uint8List?>>(const []);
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

  bool get isDark =>
      p.themeMode == 'gelap' ||
      (p.themeMode == 'sistem' &&
          WidgetsBinding.instance.platformDispatcher.platformBrightness ==
              Brightness.dark);
  T get t => T(isDark);
  bool get hasFile => file != null && probe != null;
  double get duration => probe?.duration ?? 0;
  double get fps => probe?.fps ?? 0;
  double get eff => effIntervalMode(p.interval, fps, p.batchMode);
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

  // Decode QSV ngasih surface qsv ke filter graph; filter CPU (scale/fps/
  // format) ora bisa nerima langsung ('Impossible to convert formats
  // src qsv -> dst yuv420p', exit -40 di Workpro). Download dulu ke nv12.
  String _vf(bool hw, List<String> filters) =>
      [if (hw) 'hwdownload,format=nv12', ...filters].join(',');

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
    if (appdata != null) return Directory('$appdata\\Frame');
    return Directory('${Platform.environment['HOME']}/.config/frame');
  }

  // Migrasi sekali dari folder data versi lama (setting/riwayat/log).
  void _migrateOldData() {
    try {
      final appdata = Platform.environment['APPDATA'];
      final old = appdata != null
          ? Directory('$appdata\\ConkFrame')
          : Directory('${Platform.environment['HOME']}/.config/conkframe');
      if (!old.existsSync()) return;
      _prefsDir.createSync(recursive: true);
      for (final name in [
        'settings.json',
        'history.json',
        'diagnostik.log',
        'theme.txt'
      ]) {
        final src = File('${old.path}${Platform.pathSeparator}$name');
        final dst = File('${_prefsDir.path}${Platform.pathSeparator}$name');
        if (src.existsSync() && !dst.existsSync()) src.copySync(dst.path);
      }
    } catch (_) {}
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
        '$profile${Platform.pathSeparator}Pictures${Platform.pathSeparator}Frame';
    _migrateOldData();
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
        final ext = path.split('.').last.toLowerCase();
        if (_videoExts.contains(ext)) {
          setState(() => page = 1);
          _loadPath(path);
          return;
        }
        if (_imageExts.contains(ext)) {
          setState(() => page = 3);
          _loadCropImage(path);
          return;
        }
      }
      _setStatus('File yang di-drop bukan video/gambar yang didukung bang.');
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _syncTitlebar();
      unawaited(_startupChecks());
      unawaited(_cleanupTempPreviews());
      unawaited(_loadHistory());
      final init = widget.initialFile;
      if (init != null) {
        if (_imageExts.contains(init.split('.').last.toLowerCase())) {
          page = 3;
          _loadCropImage(init);
        } else {
          page = 1;
          _loadPath(init);
        }
      }
    });
  }

  @override
  @override
  void didChangePlatformBrightness() {
    if (p.themeMode == 'sistem' && mounted) {
      setState(() {});
      _syncTitlebar();
    }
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
    jobsN.dispose();
    cropRectN.dispose();
    statusN.dispose();
    previewN.dispose();
    filmstripN.dispose();
    super.dispose();
  }

  void _syncTitlebar() {
    _windowChannel.invokeMethod('setDark', isDark).catchError((_) => null);
  }

  Future<void> _startupChecks() async {
    final ff = _ffmpeg;
    _diag('STARTUP',
        'Frame v$kVersion exe=${Platform.resolvedExecutable}\nffmpeg=$ff exists=${File(ff).existsSync()} size=${File(ff).existsSync() ? File(ff).lengthSync() : 0}');
    if (!File(ff).existsSync()) {
      if (mounted) {
        setState(() => status =
            'ffmpeg.exe ga ketemu sebelahan Frame.exe bang. Install ulang yak.');
      }
      return;
    }
    try {
      final ver =
          await _runRaw(['-version'], timeout: const Duration(seconds: 10));
      final hw = await _runRaw(['-hide_banner', '-hwaccels'],
          timeout: const Duration(seconds: 10));
      final enc = await _runRaw(['-hide_banner', '-encoders'],
          timeout: const Duration(seconds: 10));
      _diag('FFMPEG',
          'exit=${ver.code} ${ver.stdout.split('\n').first}\nqsvDecode=${hw.stderr.contains('qsv') || hw.stdout.contains('qsv')} qsvEncode=${enc.stdout.contains('h264_qsv')}');
      if (!mounted) return;
      setState(() {
        qsvDecode = hw.stderr.contains('qsv') || hw.stdout.contains('qsv');
        qsvEncode = enc.stdout.contains('h264_qsv');
      });
    } catch (e) {
      _diag('FFMPEG_GAGAL', '$e');
      // ffmpeg korup: status pas operasi pertama aja.
    }
  }

  // ---------- prefs ----------
  void _loadPrefs(String defaultOut) {
    try {
      final f = _prefsFile;
      if (f.existsSync() && f.lengthSync() < 65536) {
        p = parsePrefs(jsonDecode(f.readAsStringSync()), defaultOut);
        if (p.outDir.endsWith(
            '${Platform.pathSeparator}Pictures${Platform.pathSeparator}ConkFrame')) {
          p.outDir = defaultOut;
        }
        return;
      }
    } catch (_) {}
    // Fallback lama theme.txt
    try {
      final theme = File('${_prefsDir.path}${Platform.pathSeparator}theme.txt')
          .readAsStringSync()
          .trim();
      p.themeMode = theme == 'gelap' ? 'gelap' : 'terang';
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
        if (name.startsWith('frame-preview-') && name.endsWith('.jpg')) {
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
    if (s.contains('Gagal') ||
        s.contains('gagal') ||
        s.contains('kesimpan') ||
        s.contains('kepotong')) {
      _diag('STATUS', s);
    }
    status = s; // statusN: cuma status bar yang rebuild
  }

  // ---------- log diagnostik ----------
  File get _diagFile =>
      File('${_prefsDir.path}${Platform.pathSeparator}diagnostik.log');

  void _diag(String event, [String detail = '']) {
    try {
      _prefsDir.createSync(recursive: true);
      final f = _diagFile;
      if (f.existsSync() && f.lengthSync() > 1024 * 1024) {
        // Rotate: simpan ekor ~256KB biar ora bengkak.
        final bytes = f.readAsBytesSync();
        f.writeAsBytesSync(bytes.sublist(bytes.length - 256 * 1024),
            flush: true);
      }
      final ts = DateTime.now().toIso8601String();
      f.writeAsStringSync('[$ts] $event${detail.isEmpty ? '' : '\n$detail'}\n',
          mode: FileMode.append, flush: true);
    } catch (_) {}
  }

  Future<void> _openDiagLog() async {
    _diag('BUKA_LOG', 'dari Pengaturan > Diagnostik');
    try {
      if (!_diagFile.existsSync()) _diagFile.createSync(recursive: true);
      await Process.start('notepad.exe', [_diagFile.path]);
    } catch (_) {
      try {
        await Process.start(_explorer, ['/select,${_diagFile.path}']);
      } catch (e) {
        _setStatus('Log ora bisa dibuka: ${_friendlyError(e)}');
      }
    }
  }

  Future<void> _copyDiagLog() async {
    try {
      final text = _diagFile.existsSync() ? _diagFile.readAsStringSync() : '';
      final tail =
          text.length > 60000 ? text.substring(text.length - 60000) : text;
      await Clipboard.setData(ClipboardData(text: tail));
      _setStatus('Log diagnostik kesalin, tinggal paste ke chat bang.');
    } catch (e) {
      _setStatus('Gagal salin log: ${_friendlyError(e)}');
    }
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
      throw 'ffmpeg ga ketemu / gagal jalan. Taruh ffmpeg.exe di folder yang sama dengan Frame.exe.';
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
      {Duration timeout = const Duration(seconds: 60),
      Future<void> Function()? onHwFallback}) async {
    var r = await _runRaw(build(gpuUsable), timeout: timeout);
    if (r.code != 0 && gpuUsable && !_cancelled) {
      _diag('GPU_GAGAL', 'exit=${r.code} stderr=${r.stderr.trim()}');
      await onHwFallback?.call(); // bersihin partial sebelum retry CPU
      r = await _runRaw(build(false), timeout: timeout); // fallback CPU
    }
    if (r.code != 0) throw _friendlyError(r.stderr);
  }

  Future<void> _ffmpegProgress(
      List<String> Function(bool hw) build, double totalSec, String label,
      {bool allowHwFallback = true,
      Future<void> Function()? onHwFallback}) async {
    var hw = gpuUsable;
    while (true) {
      try {
        await _ffmpegProgressOnce(build(hw), totalSec, label);
        return;
      } catch (e) {
        if (hw && allowHwFallback && !_cancelled) {
          hw = false;
          _diag('GPU_GAGAL', '$label: $e');
          _setStatus('$label (GPU gagal, ulang pake CPU…)');
          await onHwFallback?.call(); // bersihin partial sebelum retry CPU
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
      throw 'ffmpeg ga ketemu / gagal jalan. Taruh ffmpeg.exe di folder yang sama dengan Frame.exe.';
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
            final running = jobs.where((j) => j.status == 'jalan').firstOrNull;
            if (running != null) {
              running.progress = progressN.value!;
              jobsN.value++;
            }
            final pctStatus = '$label ${(progressN.value! * 100).round()}%';
            if (status != pctStatus) status = pctStatus;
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
    if (code != 0) {
      _diag('FFMPEG_GAGAL', '$label exit=$code stderr=${tail.join(' | ')}');
      throw _friendlyError(tail.join('\n'));
    }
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

  // Klaim folder/file PARTIAL eksklusif. Folder/file final ora dibuat
  // duluan: rename partial ke target existing gagal di Windows
  // (PathExistsException), jadi nama final dipilih pas rename.
  String _claimPartialDir(String dir, String base) {
    for (var n = 1; n < 10000; n++) {
      final name =
          n == 1 ? '$base.partial' : '${uniqueCandidateName(base, n)}.partial';
      final path = '$dir${Platform.pathSeparator}$name';
      try {
        Directory(_long(path)).createSync();
        return path;
      } on FileSystemException {
        continue;
      }
    }
    throw 'Ora bisa bikin folder parsial unik di $dir';
  }

  String _claimPartialFile(String dir, String stem, String ext) {
    for (var n = 1; n < 10000; n++) {
      final name = n == 1
          ? '$stem.partial.$ext'
          : '${uniqueCandidateName(stem, n)}.partial.$ext';
      final path = '$dir${Platform.pathSeparator}$name';
      try {
        File(_long(path)).createSync(exclusive: true);
        return path;
      } on FileSystemException {
        continue;
      }
    }
    throw 'Ora bisa bikin file parsial unik di $dir';
  }

  Future<String> _renameUnique(String partial, String dir, String baseName,
          {bool isDir = false}) =>
      renameToUnique(partial, dir, baseName,
          isDir: isDir, sep: Platform.pathSeparator, mapPath: _long);

  Future<void> _cleanDirContents(String dir) async {
    try {
      await for (final e in Directory(_long(dir)).list()) {
        await e.delete(recursive: true);
      }
    } catch (_) {}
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
  Future<String?> _pick(String kind) async {
    // video|gambar|folder
    final folder = kind == 'folder';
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
$d.Title = $env:CF_TITLE
$d.Filter = $env:CF_FILTER
if ($env:CF_INIT -and (Test-Path -LiteralPath $env:CF_INIT)) { $d.InitialDirectory = $env:CF_INIT }
if ($d.ShowDialog($owner) -eq 'OK') { [Console]::Out.Write($d.FileName) } else { [Console]::Out.Write('__CANCEL__') }
''';
    Process? proc;
    try {
      proc = await Process.start(
        _powershell,
        ['-NoProfile', '-STA', '-WindowStyle', 'Hidden', '-Command', script],
        environment: {
          'CF_INIT': init,
          'CF_TITLE': kind == 'gambar' ? 'Buka Gambar' : 'Buka Video',
          'CF_FILTER': kind == 'gambar'
              ? 'Gambar|*.png;*.jpg;*.jpeg;*.webp;*.bmp|Semua file|*.*'
              : 'Video|*.mp4;*.mov;*.mkv;*.webm;*.avi;*.m4v;*.ts;*.m2ts;*.wmv;*.flv;*.mpg;*.mpeg|Semua file|*.*',
        },
      );
      final outF = proc.stdout.transform(utf8.decoder).join();
      final code = await proc.exitCode.timeout(const Duration(minutes: 5));
      final out = (await outF).trim();
      if (code != 0) {
        _setStatus('Dialog $kind gagal dibuka.');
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
    final picked = await _pick('video');
    if (picked != null && !busy && mounted) _loadPath(picked);
  }

  Future<void> _changeFolder() async {
    if (busy || picking) return;
    final picked = await _pick('folder');
    if (picked != null && !busy && mounted) {
      setState(() => p.outDir = picked);
      _savePrefs();
      _setStatus('Folder simpan diganti.');
    }
  }

  // Probe berlapis + log diagnostik penuh biar bug ketahuan dari log user.
  Future<ProbeInfo?> _probeRobust(String path) async {
    final attempts = <List<String>>[
      ['-hide_banner', '-i', _long(path)],
      [
        '-hide_banner',
        '-analyzeduration',
        '100M',
        '-probesize',
        '100M',
        '-i',
        _long(path)
      ],
      if (_long(path) != path) ['-hide_banner', '-i', path],
    ];
    ProbeInfo? info;
    for (var i = 0; i < attempts.length; i++) {
      final args = attempts[i];
      _diag('PROBE', 'attempt=${i + 1} ffmpeg=$_ffmpeg args=${args.join(' ')}');
      try {
        final r = await _runRaw(args, timeout: const Duration(seconds: 30));
        info = parseProbe(r.stderr);
        _diag('PROBE_HASIL',
            'attempt=${i + 1} exit=${r.code} parse=${info == null ? 'NULL' : 'dur=${info.duration} ${info.width}x${info.height} fps=${info.fps} codec=${info.codec} stream=${info.streamIndex}'}\nstderr:\n${r.stderr}');
        if (info != null && info.duration > 0) return info;
        if (info != null) break; // stream ok, durasi 0 -> estimasi di bawah
      } catch (e) {
        _diag('PROBE_ERROR', 'attempt=${i + 1} $e');
      }
    }
    if (info != null && info.duration <= 0) {
      // Durasi N/A: estimasi dari decode null, ambil time= terakhir.
      _diag('PROBE_ESTIMASI_DURASI', 'decode null map 0:${info.streamIndex}');
      try {
        final r = await _runRaw([
          '-hide_banner',
          '-i',
          _long(path),
          '-map',
          '0:${info.streamIndex}',
          '-f',
          'null',
          '-'
        ], timeout: const Duration(seconds: 90));
        var last = 0.0;
        for (final m
            in RegExp(r'time=(\d+):(\d+):([\d.]+)').allMatches(r.stderr)) {
          last = int.parse(m.group(1)!) * 3600 +
              int.parse(m.group(2)!) * 60 +
              double.parse(m.group(3)!);
        }
        _diag('PROBE_ESTIMASI_HASIL', 'exit=${r.code} durasi=$last');
        if (last > 0) return info.withDuration(last);
      } catch (e) {
        _diag('PROBE_ESTIMASI_ERROR', '$e');
      }
      return null;
    }
    return info;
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
        info = await _probeRobust(path);
        if (info == null) {
          throw 'Durasi/stream video ga kebaca bang. Cek Pengaturan > Diagnostik > Buka Log yak.';
        }
        // Cache cuma probe sukses berdurasi; gagal ora pernah ke-cache.
        if (info.duration > 0) {
          if (_probeCache.length > 20) _probeCache.clear();
          _probeCache[cacheKey] = info;
        }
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
        previewN.value = null;
        filmstripN.value = const [];
        playing = false;
        busy = false;
        status = 'Video kebuka. Geser slider, presisi 0,1 detik.';
      });
      _setPos(0);
      _requestPreview(immediate: true);
      unawaited(_loadFilmstrip(gen));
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

  // Filmstrip 6 thumbnail merata sepanjang video, klik buat seek.
  Future<void> _loadFilmstrip(int gen) async {
    final f = file;
    final pr = probe;
    if (f == null || pr == null || duration <= 0) return;
    final thumbs = List<Uint8List?>.filled(6, null);
    for (var i = 0; i < 6; i++) {
      if (gen != _loadGen || !mounted) return;
      final at = duration * (i + 0.5) / 6;
      final tmp =
          '${Directory.systemTemp.path}${Platform.pathSeparator}frame-thumb-$pid-$i-${_rand.nextInt(1 << 30)}.jpg';
      try {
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
                  _vf(hw, ["scale='min(320,iw)':-2"]),
                  '-q:v',
                  '6',
                  '-y',
                  tmp,
                ],
            timeout: const Duration(seconds: 20));
        thumbs[i] = await File(tmp).readAsBytes();
        if (gen == _loadGen && mounted) {
          filmstripN.value = List.of(thumbs);
        }
      } catch (_) {
        // thumbnail gagal: biarin placeholder, ora ganggu workspace
      } finally {
        try {
          await File(tmp).delete();
        } catch (_) {}
      }
    }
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
      if (mounted) previewN.value = cached;
      if (playing) _prefetchPreview(at + 0.1);
      return;
    }
    _previewBusy = true;
    final gen = ++_previewGen;
    final loadGen = _loadGen;
    final tmp =
        '${Directory.systemTemp.path}${Platform.pathSeparator}frame-preview-$pid-$gen-${_rand.nextInt(1 << 30)}.jpg';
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
            _vf(hw, _previewFilter()),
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
                  _vf(hw, [
                    "scale='min(960,iw)':'min(960,ih)':force_original_aspect_ratio=decrease"
                  ]),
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
        previewN.value = bytes;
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
    final job = _startJob('Simpan Frame', fileName);
    setState(() {
      busy = true;
      status = 'Menyimpan frame ${snapPng ? 'PNG' : 'JPG'}…';
    });
    String? partial, out;
    try {
      await _ensureOutDir(snapOut);
      final ext = snapPng ? 'png' : 'jpg';
      final stem = '$snapStem-frame-${_stamp(at)}';
      partial = _claimPartialFile(snapOut, stem, ext);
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
            if (hw || _imageFilter(png: snapPng).isNotEmpty) ...[
              '-vf',
              _vf(hw, _imageFilter(png: snapPng))
            ],
            if (snapPng && p.pngFast) ...['-compression_level', '1'],
            if (!snapPng) ...['-q:v', '$snapQ'],
            '-y',
            _long(partial!),
          ];
      try {
        await _ffmpegOk(build,
            timeout: const Duration(seconds: 60),
            onHwFallback: () => _deleteQuiet(partial!));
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
                  if (hw) ...['-vf', _vf(hw, const [])],
                  if (!snapPng) ...['-q:v', '$snapQ'],
                  '-y',
                  _long(partial!),
                ],
            timeout: const Duration(seconds: 60));
      }
      await _validateFile(partial, 'Simpan frame');
      out = await _renameUnique(partial, snapOut, '$stem.$ext');
      _finishJob(job, 'selesai', out);
      _setStatus('Frame kesimpan: $out');
    } catch (e) {
      var note = '';
      if (partial != null && !await _deleteQuiet(partial)) {
        note = ' File parsial gagal dihapus: $partial';
      }
      _finishJob(job, _cancelled ? 'batal' : 'gagal', '');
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
    final snapEff = eff,
        snapMode = p.batchMode,
        snapInterval = p.interval,
        snapFps = fps;
    final snapEstBytes = _batchEstBytes;
    final job =
        _startJob('Convert MP4 ke ${snapPng ? 'PNG' : 'JPG'}', fileName);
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
      final modeTag = snapMode; // unik | interval | interpolasi (suffix folder)
      _diag('BATCH',
          'mode=$snapMode interval=$snapInterval eff=$snapEff fpsSumber=$snapFps estimasi=$count');
      final base =
          '$snapStem-frames-${_stamp(snapStart)}-tiap${fmtDur(snapEff).replaceAll(',', '_')}dtk-$modeTag';
      partialDir = _claimPartialDir(snapOut, base);
      final vfList = [
        ..._imageFilter(png: snapPng),
        batchModeFilter(snapMode, snapInterval, snapFps),
      ];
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
            _vf(hw, vfList),
            if (snapPng && p.pngFast) ...['-compression_level', '1'],
            if (!snapPng) ...['-q:v', '$snapQ'],
            '-y',
            _long('$partialDir${Platform.pathSeparator}frame-%04d.$ext'),
          ];
      try {
        await _ffmpegProgress(
            build, snapEnd - snapStart, 'Mengambil ±$count frame…',
            onHwFallback: () => _cleanDirContents(partialDir!));
      } catch (_) {
        if (!pr.isHdr || _cancelled) rethrow;
        await _cleanDirContents(partialDir);
        final vf2 = [batchModeFilter(snapMode, snapInterval, snapFps)];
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
                  _vf(hw, vf2),
                  if (!snapPng) ...['-q:v', '$snapQ'],
                  '-y',
                  _long('$partialDir${Platform.pathSeparator}frame-%04d.$ext'),
                ],
            snapEnd - snapStart,
            'Mengambil ±$count frame…',
            onHwFallback: () => _cleanDirContents(partialDir!));
      }
      final files = Directory(_long(partialDir))
          .listSync()
          .whereType<File>()
          .where((x) => x.lengthSync() > 0)
          .length;
      if (files == 0) {
        throw 'Batch gagal: 0 frame kebentuk (rentang/interval ora kena frame).';
      }
      finalDir = await _renameUnique(partialDir, snapOut, base, isDir: true);
      _finishJob(job, 'selesai', finalDir);
      _setStatus('Batch kesimpan $files frame di: $finalDir');
    } catch (e) {
      var note = '';
      if (partialDir != null && !await _deleteQuiet(partialDir, dir: true)) {
        note = ' Folder parsial gagal dihapus: $partialDir';
      }
      _finishJob(job, _cancelled ? 'batal' : 'gagal', '');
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
    final job = _startJob('Potong Video', fileName);
    setState(() {
      busy = true;
      status =
          snapFast ? 'Memotong (cepat)… 0%' : 'Memotong akurat (re-encode)… 0%';
    });
    _cancelled = false;
    String? partial, out;
    try {
      await _ensureOutDir(snapOut);
      final stem = '$snapStem-potong-${_stamp(snapStart)}-${_stamp(snapEnd)}';
      partial = _claimPartialFile(snapOut, stem, 'mp4');
      List<String> args(
              {required bool subs, required bool gpu, required bool hw}) =>
          [
            '-hide_banner',
            '-loglevel',
            'error',
            '-stats',
            if (hw && !snapFast) ..._hwArgs,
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
              _vf(hw, [
                if (pr.sar != 1) "scale=trunc(iw*${pr.sar}/2)*2:ih,setsar=1",
                if (pr.isHdr)
                  'zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,'
                      'tonemap=tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv',
                'scale=trunc(iw/2)*2:trunc(ih/2)*2',
                'format=yuv420p',
                'fps=${fps > 0 ? fps : 30}',
              ]),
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
          _diag('GPU_GAGAL', 'Potong GPU: $e');
          _setStatus('GPU gagal, ulang pake CPU…');
          await _deleteQuiet(partial);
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
      out = await _renameUnique(partial, snapOut, '$stem.mp4');
      _finishJob(job, 'selesai', out);
      _setStatus('Video kepotong: $out');
    } catch (e) {
      var note = '';
      if (partial != null && !await _deleteQuiet(partial)) {
        note = ' File parsial gagal dihapus: $partial';
      }
      _finishJob(job, _cancelled ? 'batal' : 'gagal', '');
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

  // ---------- antrian + riwayat ----------
  Job _startJob(String kind, String input) {
    final j = Job(kind, input);
    jobs.insert(0, j);
    if (jobs.length > 50) jobs.removeRange(50, jobs.length);
    jobsN.value++;
    return j;
  }

  void _finishJob(Job j, String status, String output) {
    j.status = status;
    j.output = output;
    j.progress = status == 'selesai' ? 1 : j.progress;
    jobsN.value++;
    history.insert(
        0,
        HistoryEntry(DateTime.now().millisecondsSinceEpoch, j.kind, j.input,
            output, status));
    if (history.length > 100) history = history.take(100).toList();
    unawaited(_saveHistory());
    if (mounted) setState(() {});
  }

  File get _historyFile =>
      File('${_prefsDir.path}${Platform.pathSeparator}history.json');

  Future<void> _loadHistory() async {
    try {
      final f = _historyFile;
      if (await f.exists() && await f.length() < 262144) {
        history = parseHistory(jsonDecode(await f.readAsString()));
        if (mounted) setState(() {});
      }
    } catch (_) {}
  }

  Future<void> _saveHistory() async {
    try {
      await _prefsDir.create(recursive: true);
      final tmp = File('${_historyFile.path}.tmp-$pid');
      await tmp.writeAsString(
          jsonEncode(history.map((e) => e.toJson()).toList()),
          flush: true);
      await tmp.rename(_historyFile.path);
    } catch (_) {}
  }

  Future<void> _openFolderOf(String path) async {
    try {
      final dir = Directory(path).existsSync() ? path : File(path).parent.path;
      await _ensureOutDir(dir);
      await Process.start(_explorer, [dir]);
    } catch (e) {
      _setStatus('Folder ora bisa dibuka: ${_friendlyError(e)}');
    }
  }

  // ---------- potong gambar ----------
  Future<void> _openCropImage() async {
    if (busy || picking) return;
    final picked = await _pick('gambar');
    if (picked != null && !busy && mounted) _loadCropImage(picked);
  }

  Future<void> _loadCropImage(String path) async {
    if (busy || picking) return;
    if (!File(_long(path)).existsSync()) {
      _setStatus('Gambar ora ketemu: $path');
      return;
    }
    setState(() {
      busy = true;
      status = 'Membaca gambar…';
    });
    try {
      final bytes = await File(_long(path)).readAsBytes();
      final codec = await decodeImageFromList(bytes);
      if (!mounted) return;
      setState(() {
        cropFile = path;
        cropBytes = bytes;
        cropImgW = codec.width;
        cropImgH = codec.height;
        cropRot = 0;
        cropFlip = false;
        busy = false;
        status = 'Gambar kebuka. Tarik kotak crop-nya bang.';
      });
      cropRectN.value = cropForRatio(cropRatio, cropImgW, cropImgH);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          status = 'Gagal baca gambar: ${_friendlyError(e)}';
        });
      }
    }
  }

  Future<void> _cropFromFrame() async {
    final f = file, pr = probe;
    if (f == null || pr == null || busy || picking) return;
    _stopPlay();
    setState(() {
      busy = true;
      status = 'Mengambil frame buat crop…';
    });
    try {
      await _ensureOutDir(p.outDir);
      final tmp =
          '${Directory.systemTemp.path}${Platform.pathSeparator}frame-crop-$pid-${_rand.nextInt(1 << 30)}.png';
      final at = math.min(pos, math.max(0.0, duration - 0.05));
      await _ffmpegOk(
          (hw) => [
                '-hide_banner',
                '-loglevel',
                'error',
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
                if (_imageFilter(png: true).isNotEmpty) ...[
                  '-vf',
                  _imageFilter(png: true).join(',')
                ],
                '-y',
                tmp,
              ],
          timeout: const Duration(seconds: 60));
      await _validateFile(tmp, 'Ambil frame');
      if (mounted) setState(() => busy = false);
      await _loadCropImage(tmp);
      if (mounted) setState(() => page = 3);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          status = 'Gagal ambil frame: ${_friendlyError(e)}';
        });
      }
    }
  }

  int get _cropDispW => cropRot.isOdd ? cropImgH : cropImgW;
  int get _cropDispH => cropRot.isOdd ? cropImgW : cropImgH;

  Future<void> _saveCrop() async {
    final src = cropFile;
    if (src == null || cropImgW == 0 || busy || picking) return;
    final rect = cropRectN.value;
    final px = cropPixels(rect, _cropDispW, _cropDispH);
    final snapPng = cropPng, snapQ = qualityToQ(cropQuality);
    final snapOut = p.outDir;
    final stem = sanitizeStem(src
        .split(Platform.pathSeparator)
        .last
        .replaceAll(RegExp(r'\.[^.]+$'), ''));
    final job =
        _startJob('Potong Gambar', src.split(Platform.pathSeparator).last);
    setState(() {
      busy = true;
      status = 'Memotong gambar ${px.w}×${px.h}…';
    });
    _cancelled = false;
    String? partial, out;
    try {
      await _ensureOutDir(snapOut);
      final ext = snapPng ? 'png' : 'jpg';
      final outStem = '$stem-crop-${px.w}x${px.h}';
      partial = _claimPartialFile(snapOut, outStem, ext);
      final vf = [
        if (cropRot == 1) 'transpose=1',
        if (cropRot == 2) 'hflip,vflip',
        if (cropRot == 3) 'transpose=2',
        if (cropFlip) 'hflip',
        'crop=${px.w}:${px.h}:${px.x}:${px.y}',
      ].join(',');
      await _ffmpegOk(
          (hw) => [
                '-hide_banner',
                '-loglevel',
                'error',
                '-threads',
                '6',
                '-i',
                _long(src),
                '-frames:v',
                '1',
                '-vf',
                vf,
                if (snapPng && p.pngFast) ...['-compression_level', '1'],
                if (!snapPng) ...['-q:v', '$snapQ'],
                '-y',
                _long(partial!),
              ],
          timeout: const Duration(seconds: 60),
          onHwFallback: () => _deleteQuiet(partial!));
      await _validateFile(partial, 'Potong gambar');
      out = await _renameUnique(partial, snapOut, '$outStem.$ext');
      _finishJob(job, 'selesai', out);
      _setStatus('Gambar kepotong: $out');
    } catch (e) {
      if (partial != null) await _deleteQuiet(partial);
      _finishJob(job, _cancelled ? 'batal' : 'gagal', '');
      _setStatus('Gagal potong gambar: ${_friendlyError(e)}');
    } finally {
      if (mounted) setState(() => busy = false);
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
            height: small ? 37 : 44,
            child: Material(
              color: !enabled
                  ? (isDark ? const Color(0xFF2B2B2B) : const Color(0xFFE7E7E7))
                  : (primary ? t.activeBg : t.btn),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: primary
                      ? BorderSide.none
                      : BorderSide(color: t.btnBorder)),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 17),
                  child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, size: 17, color: fg),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(label,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 14,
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
            height: 34,
            child: Material(
              color: active ? t.activeBg : t.chip,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: active
                      ? BorderSide.none
                      : BorderSide(color: t.barBorder)),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 13),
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
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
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

  Widget _lab(String s) => Text(s,
      style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.96,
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
        body: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _sidebar(),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _pageBody()),
                  _statusBar(),
                ]),
          ),
        ]),
      ),
    );
  }

  static const _nav = [
    ('Beranda', Icons.home_outlined),
    ('Convert MP4 → PNG', Icons.image_outlined),
    ('Potong Video', Icons.content_cut),
    ('Potong Gambar', Icons.crop),
    ('Antrian', Icons.format_list_bulleted),
    ('Riwayat', Icons.history),
    ('Pengaturan', Icons.tune),
  ];

  Widget _sidebar() {
    Widget navItem(int i) {
      final (label, icon) = _nav[i];
      final active = page == i;
      return Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Semantics(
          button: true,
          selected: active,
          label: label,
          child: ExcludeSemantics(
            child: Focus(
              canRequestFocus: false,
              child: Material(
                color: active ? t.container : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    _stopPlay();
                    setState(() => page = i);
                  },
                  child: SizedBox(
                    height: 38,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(children: [
                        Icon(icon, size: 17, color: active ? t.text : t.muted),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(label,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: active
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: active ? t.text : t.muted)),
                        ),
                        if (i == 4 && jobs.any((j) => j.status == 'jalan'))
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                                color: t.fill, shape: BoxShape.circle),
                          ),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget groupLabel(String label) => Padding(
          padding: const EdgeInsets.fromLTRB(12, 18, 12, 8),
          child: Text(label,
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.88,
                  color: t.muted)),
        );

    return Container(
      width: 236,
      decoration: BoxDecoration(
          color: t.bg, border: Border(right: BorderSide(color: t.barBorder))),
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                  color: t.container, borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.all(7),
              child: Image.asset(isDark
                  ? 'assets/frame-logo-white.png'
                  : 'assets/frame-logo-black.png'),
            ),
            const SizedBox(width: 10),
            Flexible(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text('Frame',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: t.text)),
                  Text('by Becca Labs',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: t.muted)),
                ])),
          ]),
        ),
        groupLabel('KERJA'),
        for (var i = 0; i < 4; i++) navItem(i),
        groupLabel('RIWAYAT & SISTEM'),
        for (var i = 4; i < 7; i++) navItem(i),
        const Spacer(),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: t.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: t.barBorder)),
          child: Row(children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE4E4EA))),
              child: const Text('./B',
                  style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontFamilyFallback: ['Consolas'],
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF111114))),
            ),
            const SizedBox(width: 10),
            Flexible(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text('Becca Labs',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: t.text)),
                  Text('Frame v$kVersion',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: t.muted)),
                ])),
          ]),
        ),
      ]),
    );
  }

  Widget _statusBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 10),
      decoration:
          BoxDecoration(border: Border(top: BorderSide(color: t.barBorder))),
      child: Row(children: [
        Expanded(
          child: ValueListenableBuilder<String>(
            valueListenable: statusN,
            builder: (_, statusV, __) => Tooltip(
              message: statusV,
              child: SelectableText('${busy ? '⏳ ' : '● '}$statusV',
                  maxLines: 1, style: TextStyle(fontSize: 11, color: t.muted)),
            ),
          ),
        ),
        const SizedBox(width: 6),
        InkWell(
          onTap: busy || picking ? null : () => _openFolderOf(p.outDir),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.folder_outlined, size: 14, color: t.muted),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: Text(p.outDir,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: t.muted)),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _pageBody() {
    // Lazy: cuma page aktif yang dibuild, state operasi tetap di parent.
    return switch (page) {
      0 => _berandaPage(),
      1 => _videoWorkspace(
          title: 'Convert MP4 ke PNG',
          subtitle: hasFile
              ? '$fileName · ${fmtDur(duration)} dtk · ${probe!.dispW}×${probe!.dispH} · ${fmtDur(fps)} fps'
              : 'Convert video jadi frame PNG/JPG.',
          inspector: _frameInspector()),
      2 => _videoWorkspace(
          title: 'Potong Video',
          subtitle: hasFile
              ? '$fileName · ${fmtDur(duration)} dtk · ${probe!.dispW}×${probe!.dispH}'
              : 'Potong video presisi 0,1 detik.',
          inspector: _cutInspector()),
      3 => _cropPage(),
      4 => _antrianPage(),
      5 => _riwayatPage(),
      _ => _pengaturanPage(),
    };
  }

  Widget _pageHeader(String eyebrow, String title, String subtitle,
      {Widget? action}) {
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(eyebrow.toUpperCase(),
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                  color: t.muted)),
          const SizedBox(height: 6),
          Text(title,
              style: TextStyle(
                  fontSize: 36,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1.26,
                  height: 1.05,
                  color: t.text)),
          const SizedBox(height: 8),
          Text(subtitle,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14.5, height: 1.6, color: t.muted)),
        ]),
      ),
      if (action != null) action,
    ]);
  }

  Widget _panel(Widget child) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(21),
          border: Border.all(color: t.barBorder),
        ),
        child: child,
      );

  Widget _berandaPage() {
    final now = DateTime.now();
    final doneMonth = history.where((e) {
      final d = DateTime.fromMillisecondsSinceEpoch(e.ts);
      return e.status == 'selesai' &&
          d.year == now.year &&
          d.month == now.month;
    }).length;
    final frames = history.where((e) => e.kind.startsWith('Convert')).length;
    final cuts = history
        .where((e) => e.kind == 'Potong Video' || e.kind == 'Potong Gambar')
        .length;
    Widget stat(String v, String label, String chip) => Expanded(
          child: _panel(Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(v,
                        style: TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: t.text)),
                    const SizedBox(height: 2),
                    Text(label,
                        style: TextStyle(fontSize: 13.5, color: t.muted)),
                  ]),
            ),
            _chip(chip, false, null),
          ])),
        );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(34, 30, 34, 28),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _pageHeader('Selamat datang', 'Beranda',
            'Ambil frame dari video, potong, simpan. Tanpa ganggu kerjaanmu.',
            action: _pillBtn('Buka Video', Icons.file_upload_outlined,
                busy || picking ? null : _openFile,
                primary: true, width: 150)),
        const SizedBox(height: 24),
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              flex: 16,
              child: _panel(Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _lab('VIDEO TERAKHIR'),
                    const SizedBox(height: 10),
                    Text(
                        hasFile
                            ? fileName
                            : (history.isEmpty
                                ? 'Belum ada video'
                                : history.first.input
                                    .split(Platform.pathSeparator)
                                    .last),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                            color: t.text)),
                    const SizedBox(height: 4),
                    Text(
                        hasFile
                            ? fileMeta
                            : 'Buka video buat mulai ambil frame.',
                        style: TextStyle(fontSize: 13.5, color: t.muted)),
                    const SizedBox(height: 16),
                    AspectRatio(
                      aspectRatio: 16 / 8.4,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: ValueListenableBuilder<Uint8List?>(
                          valueListenable: previewN,
                          builder: (_, bytes, __) => bytes != null
                              ? Image.memory(bytes, fit: BoxFit.cover)
                              : Container(
                                  color: t.container,
                                  alignment: Alignment.center,
                                  child: Image.asset(
                                      isDark
                                          ? 'assets/frame-logo-white.png'
                                          : 'assets/frame-logo-black.png',
                                      width: 56,
                                      height: 56)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(spacing: 10, runSpacing: 10, children: [
                      _pillBtn('Convert MP4 → PNG', Icons.image_outlined,
                          () => setState(() => page = 1),
                          primary: true),
                      _pillBtn('Potong Video', Icons.content_cut,
                          () => setState(() => page = 2)),
                      _pillBtn('Potong Gambar', Icons.crop,
                          () => setState(() => page = 3)),
                    ]),
                  ])),
            ),
            const SizedBox(width: 20),
            Expanded(
              flex: 10,
              child: Column(children: [
                stat('$doneMonth', 'Ekspor selesai', 'Bulan ini'),
                const SizedBox(height: 16),
                stat('$frames', 'Frame MP4 → PNG', 'Total'),
                const SizedBox(height: 16),
                stat('$cuts', 'Potong video & gambar', 'Total'),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 24),
        _lab('SEDANG BERJALAN'),
        const SizedBox(height: 12),
        ValueListenableBuilder<int>(
          valueListenable: jobsN,
          builder: (_, __, ___) {
            final running = jobs.where((j) => j.status == 'jalan').firstOrNull;
            if (running == null) {
              return _panel(Text('Ora ada proses jalan. Santai dulu bang.',
                  style: TextStyle(fontSize: 13.5, color: t.muted)));
            }
            return _panel(Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 124,
                  height: 70,
                  child: ValueListenableBuilder<Uint8List?>(
                    valueListenable: previewN,
                    builder: (_, bytes, __) => bytes != null
                        ? Image.memory(bytes, fit: BoxFit.cover)
                        : Container(color: t.container),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('${running.kind} — ${running.input}',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: t.text)),
                      const SizedBox(height: 3),
                      Text('Jalan ${(running.progress * 100).round()}%',
                          style: TextStyle(fontSize: 13, color: t.muted)),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                            value: running.progress,
                            minHeight: 6,
                            backgroundColor: t.track,
                            color: t.fill),
                      ),
                    ]),
              ),
              const SizedBox(width: 16),
              _pillBtn('Batal', Icons.close, _cancelActive, width: 96),
            ]));
          },
        ),
      ]),
    );
  }

  Widget _videoWorkspace(
      {required String title,
      required String subtitle,
      required Widget inspector}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(34, 30, 34, 28),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _pageHeader('Video', title, subtitle,
            action: _pillBtn('Buka Video', Icons.file_upload_outlined,
                busy || picking ? null : _openFile,
                primary: true, width: 128)),
        const SizedBox(height: 24),
        Expanded(
          child: LayoutBuilder(builder: (context, c) {
            const inspectorW = 320.0;
            return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: _previewArea()),
                          const SizedBox(height: 11),
                          ValueListenableBuilder<double>(
                            valueListenable: posN,
                            builder: (_, posV, __) => Row(children: [
                              Text(fmtTime(posV),
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: t.muted)),
                              Expanded(
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 8),
                                  child: SliderTheme(
                                    data: _sliderTheme,
                                    child: Slider(
                                      min: 0,
                                      max: math.max(duration, 0.1),
                                      value: posV
                                          .clamp(0.0, math.max(duration, 0.1))
                                          .toDouble(),
                                      onChanged: hasFile && !busy && !picking
                                          ? (v) {
                                              _stopPlay();
                                              _seek(v);
                                            }
                                          : null,
                                    ),
                                  ),
                                ),
                              ),
                              Text(fmtTime(duration),
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: t.muted)),
                            ]),
                          ),
                          if (hasFile) ...[
                            const SizedBox(height: 12),
                            ValueListenableBuilder<List<Uint8List?>>(
                              valueListenable: filmstripN,
                              builder: (_, thumbs, __) => Row(children: [
                                for (var i = 0; i < 6; i++) ...[
                                  if (i > 0) const SizedBox(width: 10),
                                  Expanded(
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(12),
                                      onTap: busy || picking
                                          ? null
                                          : () {
                                              _stopPlay();
                                              _seek(duration * (i + 0.5) / 6);
                                            },
                                      child: AspectRatio(
                                        aspectRatio: 16 / 9,
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: t.container,
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            border: Border.all(
                                                color: (pos / duration * 6)
                                                            .floor() ==
                                                        i
                                                    ? t.text
                                                    : t.barBorder,
                                                width: (pos / duration * 6)
                                                            .floor() ==
                                                        i
                                                    ? 2
                                                    : 1),
                                          ),
                                          clipBehavior: Clip.antiAlias,
                                          child: Stack(
                                              fit: StackFit.expand,
                                              children: [
                                                if (i < thumbs.length &&
                                                    thumbs[i] != null)
                                                  Image.memory(thumbs[i]!,
                                                      fit: BoxFit.cover),
                                                Positioned(
                                                  left: 6,
                                                  bottom: 4,
                                                  child: Text(
                                                      fmtTime(duration *
                                                          (i + 0.5) /
                                                          6),
                                                      style: const TextStyle(
                                                          fontSize: 10,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: Colors.white,
                                                          shadows: [
                                                            Shadow(
                                                                blurRadius: 4)
                                                          ])),
                                                ),
                                              ]),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ]),
                            ),
                          ],
                        ]),
                  ),
                  const SizedBox(width: 20),
                  Container(
                    width: inspectorW,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                        color: t.card,
                        borderRadius: BorderRadius.circular(21),
                        border: Border.all(color: t.barBorder)),
                    child: inspector,
                  ),
                ]);
          }),
        ),
      ]),
    );
  }

  Widget _cropPage() {
    final name = cropFile?.split(Platform.pathSeparator).last;
    return Padding(
      padding: const EdgeInsets.fromLTRB(34, 30, 34, 28),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _pageHeader(
            'Gambar',
            'Potong Gambar',
            cropFile == null
                ? 'Crop gambar atau frame video dengan rasio preset.'
                : '$name · $cropImgW×$cropImgH',
            action: Row(mainAxisSize: MainAxisSize.min, children: [
              _pillBtn('Dari Frame Video', Icons.movie_outlined,
                  hasFile && !busy && !picking ? _cropFromFrame : null,
                  small: true, width: 150),
              const SizedBox(width: 8),
              _pillBtn('Buka Gambar', Icons.image_outlined,
                  busy || picking ? null : _openCropImage,
                  primary: true, small: true, width: 128),
            ])),
        const SizedBox(height: 12),
        Row(children: [
          for (final (label, ratio) in <(String, double?)>[
            ('Bebas', null),
            ('1:1', 1.0),
            ('4:5', 4 / 5),
            ('9:16', 9 / 16),
            ('16:9', 16 / 9),
          ]) ...[
            SizedBox(
              width: 64,
              child: _chip(
                  label,
                  cropRatio == ratio,
                  busy || picking
                      ? null
                      : () {
                          setState(() => cropRatio = ratio);
                          if (cropImgW > 0) {
                            cropRectN.value =
                                cropForRatio(ratio, _cropDispW, _cropDispH);
                          }
                        }),
            ),
            const SizedBox(width: 6),
          ],
        ]),
        const SizedBox(height: 12),
        Expanded(child: _cropCanvas()),
        const SizedBox(height: 12),
        _panel(Row(children: [
          _pillBtn(
              'Kiri',
              Icons.rotate_left,
              cropFile != null && !busy
                  ? () => setState(() {
                        cropRot = (cropRot + 3) % 4;
                        cropRectN.value =
                            cropForRatio(cropRatio, _cropDispW, _cropDispH);
                      })
                  : null,
              small: true,
              width: 84),
          const SizedBox(width: 8),
          _pillBtn(
              'Kanan',
              Icons.rotate_right,
              cropFile != null && !busy
                  ? () => setState(() {
                        cropRot = (cropRot + 1) % 4;
                        cropRectN.value =
                            cropForRatio(cropRatio, _cropDispW, _cropDispH);
                      })
                  : null,
              small: true,
              width: 92),
          const SizedBox(width: 8),
          _pillBtn(
              'Flip',
              Icons.flip,
              cropFile != null && !busy
                  ? () => setState(() => cropFlip = !cropFlip)
                  : null,
              small: true,
              width: 84),
          const Spacer(),
          SizedBox(
              width: 70,
              child: _chip('PNG', cropPng,
                  busy ? null : () => setState(() => cropPng = true))),
          const SizedBox(width: 6),
          SizedBox(
              width: 70,
              child: _chip('JPG', !cropPng,
                  busy ? null : () => setState(() => cropPng = false))),
          const SizedBox(width: 10),
          _pillBtn('Simpan', Icons.save_outlined,
              cropFile != null && !busy && !picking ? _saveCrop : null,
              primary: true, small: true, width: 104),
        ])),
      ]),
    );
  }

  Widget _cropCanvas() {
    if (cropBytes == null || cropImgW == 0) {
      return GestureDetector(
        onTap: busy || picking ? null : _openCropImage,
        child: Container(
          decoration: BoxDecoration(
              color: t.emptyBg, borderRadius: BorderRadius.circular(14)),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Image.asset(
                  isDark
                      ? 'assets/frame-logo-white.png'
                      : 'assets/frame-logo-black.png',
                  width: 64,
                  height: 64),
              const SizedBox(height: 8),
              Text('Belum ada gambar',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: t.text)),
              const SizedBox(height: 6),
              Text(
                  'Klik buat buka gambar, drag & drop, atau ambil dari frame video',
                  style: TextStyle(fontSize: 12, color: t.muted)),
            ]),
          ),
        ),
      );
    }
    final aspect = _cropDispW / _cropDispH;
    return LayoutBuilder(builder: (context, c) {
      double w = c.maxWidth, h = w / aspect;
      if (h > c.maxHeight) {
        h = c.maxHeight;
        w = h * aspect;
      }
      return Center(
        child: RepaintBoundary(
          child: SizedBox(
            width: w,
            height: h,
            child: Stack(fit: StackFit.expand, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..scale(cropFlip ? -1.0 : 1.0, 1.0),
                  child: RotatedBox(
                    quarterTurns: cropRot,
                    child: Image.memory(cropBytes!,
                        fit: BoxFit.fill,
                        gaplessPlayback: true,
                        cacheWidth:
                            (w * MediaQuery.of(context).devicePixelRatio)
                                .round()
                                .clamp(320, 1600)),
                  ),
                ),
              ),
              ValueListenableBuilder<CropRect>(
                valueListenable: cropRectN,
                builder: (_, r, __) {
                  final px = cropPixels(r, _cropDispW, _cropDispH);
                  return Stack(fit: StackFit.expand, children: [
                    Positioned.fill(
                        child: CustomPaint(painter: _CropPainter(r, isDark))),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 10,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 4),
                          decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.8),
                              borderRadius: BorderRadius.circular(999)),
                          child: Text(
                              '${px.w} × ${px.h} px${cropRatio != null ? ' · ${cropRatio == 1 ? '1:1' : cropRatio == 4 / 5 ? '4:5' : cropRatio == 9 / 16 ? '9:16' : '16:9'}' : ''}',
                              style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white)),
                        ),
                      ),
                    ),
                  ]);
                },
              ),
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: busy
                      ? null
                      : (d) => _cropDrag(d.localPosition, d.delta, w, h),
                ),
              ),
            ]),
          ),
        ),
      );
    });
  }

  void _cropDrag(Offset local, Offset delta, double w, double h) {
    final r = cropRectN.value;
    final nx = local.dx / w, ny = local.dy / h;
    final dx = delta.dx / w, dy = delta.dy / h;
    const tol = 0.06;
    final nearL = (nx - r.x).abs() < tol,
        nearR = (nx - (r.x + r.w)).abs() < tol;
    final nearT = (ny - r.y).abs() < tol,
        nearB = (ny - (r.y + r.h)).abs() < tol;
    double x = r.x, y = r.y, nw = r.w, nh = r.h;
    if (nearL || nearR || nearT || nearB) {
      if (nearL) {
        x += dx;
        nw -= dx;
      }
      if (nearR) nw += dx;
      if (nearT) {
        y += dy;
        nh -= dy;
      }
      if (nearB) nh += dy;
      if (cropRatio != null) {
        // Kunci rasio: tinggi ikut lebar (normalized ke dimensi display).
        nh = (nw * _cropDispW / cropRatio!) / _cropDispH;
        if (nearT && !nearB) y = r.y + r.h - nh;
      }
    } else if (nx > r.x && nx < r.x + r.w && ny > r.y && ny < r.y + r.h) {
      x += dx;
      y += dy;
    } else {
      return;
    }
    cropRectN.value = CropRect(x, y, nw, nh).clamp();
  }

  Widget _antrianPage() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(34, 30, 34, 28),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _pageHeader('Proses', 'Antrian',
            'Job yang sedang jalan dan yang selesai sesi ini.',
            action: _pillBtn(
                'Hapus Selesai',
                Icons.cleaning_services_outlined,
                jobs.any((j) => j.status != 'jalan')
                    ? () {
                        jobs.removeWhere((j) => j.status != 'jalan');
                        jobsN.value++;
                        setState(() {});
                      }
                    : null,
                small: true,
                width: 140)),
        const SizedBox(height: 12),
        Expanded(
          child: ValueListenableBuilder<int>(
            valueListenable: jobsN,
            builder: (_, __, ___) {
              if (jobs.isEmpty) {
                return _panel(Text(
                    'Antrian kosong bang. Convert / potong dulu yak.',
                    style: TextStyle(fontSize: 12, color: t.muted)));
              }
              return ListView.separated(
                itemCount: jobs.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) {
                  final j = jobs[i];
                  final label = switch (j.status) {
                    'jalan' => 'Jalan ${(j.progress * 100).round()}%',
                    'selesai' => 'Selesai',
                    'batal' => 'Batal',
                    _ => 'Gagal',
                  };
                  return _panel(Row(children: [
                    Container(
                        width: 92,
                        height: 52,
                        decoration: BoxDecoration(
                            color: t.container,
                            borderRadius: BorderRadius.circular(10)),
                        alignment: Alignment.center,
                        child: Icon(Icons.movie_outlined,
                            size: 20, color: t.muted)),
                    const SizedBox(width: 16),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                          Row(children: [
                            Expanded(
                                child: Text('${j.kind} — ${j.input}',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: t.text))),
                            _chip(label, j.status == 'selesai', null),
                          ]),
                          if (j.status == 'jalan') ...[
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                  value: j.progress,
                                  minHeight: 6,
                                  backgroundColor: t.track,
                                  color: t.fill),
                            ),
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerRight,
                              child: _pillBtn(
                                  'Batal', Icons.close, _cancelActive,
                                  small: true, width: 84),
                            ),
                          ],
                          if (j.output.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Row(children: [
                              Expanded(
                                  child: Text(j.output,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 11, color: t.muted))),
                              _pillBtn('Buka Folder', Icons.folder_outlined,
                                  () => _openFolderOf(j.output),
                                  small: true, width: 122),
                            ]),
                          ],
                        ])),
                  ]));
                },
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _riwayatPage() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(34, 30, 34, 28),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _pageHeader('Ekspor', 'Riwayat',
            'Ekspor terakhir, tersimpan otomatis di perangkatmu.',
            action: _pillBtn(
                'Hapus Riwayat',
                Icons.delete_outline,
                history.isEmpty
                    ? null
                    : () {
                        setState(() => history = []);
                        unawaited(_saveHistory());
                      },
                small: true,
                width: 140)),
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(children: [
            Expanded(flex: 5, child: _lab('BERKAS')),
            Expanded(flex: 2, child: _lab('WAKTU')),
            Expanded(flex: 3, child: _lab('LOKASI')),
            const SizedBox(width: 122),
          ]),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: history.isEmpty
              ? _panel(Text('Belum ada riwayat ekspor.',
                  style: TextStyle(fontSize: 12, color: t.muted)))
              : ListView.separated(
                  itemCount: history.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final e = history[i];
                    final d = DateTime.fromMillisecondsSinceEpoch(e.ts);
                    final when =
                        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
                    return _panel(Row(children: [
                      Container(
                          width: 92,
                          height: 52,
                          decoration: BoxDecoration(
                              color: t.container,
                              borderRadius: BorderRadius.circular(10)),
                          alignment: Alignment.center,
                          child: Icon(Icons.image_outlined,
                              size: 20, color: t.muted)),
                      const SizedBox(width: 16),
                      Expanded(
                        flex: 5,
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(e.kind,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: t.text)),
                              const SizedBox(height: 3),
                              Text(e.input,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 12.5, color: t.muted)),
                            ]),
                      ),
                      Expanded(
                          flex: 2,
                          child: Text(when,
                              style: TextStyle(fontSize: 13, color: t.muted))),
                      Expanded(
                          flex: 3,
                          child: Text(e.output,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, color: t.muted))),
                      if (e.output.isNotEmpty)
                        _pillBtn('Buka', Icons.folder_outlined,
                            () => _openFolderOf(e.output),
                            small: true, width: 122),
                    ]));
                  },
                ),
        ),
      ]),
    );
  }

  Widget _pengaturanPage() {
    Widget themeCard(String mode, String title, String sub) {
      final active = p.themeMode == mode;
      return Expanded(
        child: Semantics(
          button: true,
          selected: active,
          label: 'Tema $title',
          child: ExcludeSemantics(
            child: Focus(
              canRequestFocus: false,
              child: Material(
                color: t.card,
                borderRadius: BorderRadius.circular(21),
                child: InkWell(
                  borderRadius: BorderRadius.circular(21),
                  onTap: () {
                    setState(() => p.themeMode = mode);
                    _savePrefs();
                    _syncTitlebar();
                  },
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(21),
                      border: Border.all(
                          color: active ? t.fill : t.barBorder,
                          width: active ? 2.5 : 1),
                    ),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            height: 92,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: t.barBorder),
                              gradient: mode == 'sistem'
                                  ? const LinearGradient(colors: [
                                      Colors.white,
                                      Colors.white,
                                      Color(0xFF141414),
                                      Color(0xFF141414)
                                    ], stops: [
                                      0,
                                      0.5,
                                      0.5,
                                      1
                                    ])
                                  : null,
                              color: mode == 'terang'
                                  ? Colors.white
                                  : mode == 'gelap'
                                      ? const Color(0xFF141414)
                                      : null,
                            ),
                            child: Row(children: [
                              Container(
                                  width: 34,
                                  decoration: BoxDecoration(
                                      border: Border(
                                          right:
                                              BorderSide(color: t.barBorder)))),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        for (var k = 0; k < 3; k++)
                                          Container(
                                            height: 6,
                                            width: 70.0 - k * 14,
                                            margin: const EdgeInsets.only(
                                                bottom: 6),
                                            decoration: BoxDecoration(
                                                color: mode == 'terang'
                                                    ? const Color(0xFFDDDDDD)
                                                    : const Color(0xFF3A3A3A),
                                                borderRadius:
                                                    BorderRadius.circular(3)),
                                          ),
                                      ]),
                                ),
                              ),
                            ]),
                          ),
                          const SizedBox(height: 8),
                          Text('$title${active ? ' ✓' : ''}',
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: t.text)),
                          Text(sub,
                              style: TextStyle(fontSize: 11, color: t.muted)),
                        ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(34, 30, 34, 28),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _pageHeader(
            'Preferensi', 'Pengaturan', 'Tema, folder simpan, dan performa.'),
        const SizedBox(height: 20),
        Row(children: [
          for (final label in [
            'Tampilan',
            'Penyimpanan',
            'Performa',
            'Diagnostik',
            'Tentang'
          ]) ...[
            _chip(label, label == 'Tampilan', null),
            const SizedBox(width: 8),
          ],
        ]),
        const SizedBox(height: 20),
        Row(children: [
          themeCard('terang', 'Terang', 'Putih bersih'),
          const SizedBox(width: 10),
          themeCard('gelap', 'Gelap', 'Hitam pekat'),
          const SizedBox(width: 10),
          themeCard('sistem', 'Sistem', 'Ikuti Windows'),
        ]),
        const SizedBox(height: 12),
        _panel(Column(children: [
          Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Ikuti tema sistem',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: t.text)),
                    Text('Otomatis terang/gelap dari Windows',
                        style: TextStyle(fontSize: 11, color: t.muted)),
                  ]),
            ),
            Switch(
              value: p.themeMode == 'sistem',
              activeColor: t.fill,
              onChanged: (v) {
                setState(() =>
                    p.themeMode = v ? 'sistem' : (isDark ? 'gelap' : 'terang'));
                _savePrefs();
                _syncTitlebar();
              },
            ),
          ]),
          Container(height: 1, color: t.divider),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Folder simpan',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: t.text)),
                    Text(p.outDir,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: t.muted)),
                  ]),
            ),
            _pillBtn('Ubah', Icons.folder_outlined,
                busy || picking ? null : _changeFolder,
                small: true, width: 84),
          ]),
          const SizedBox(height: 10),
          Container(height: 1, color: t.divider),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Tentang',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: t.text)),
                    Text('Frame v$kVersion · by Eja',
                        style: TextStyle(fontSize: 11, color: t.muted)),
                  ]),
            ),
            _chip('Terbaru', false, null),
          ]),
        ])),
        const SizedBox(height: 16),
        _panel(_settingsSection()),
        const SizedBox(height: 16),
        _panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Diagnostik',
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w700, color: t.text)),
          const SizedBox(height: 2),
          Text(
              'Buat cari tahu bug: log probe video, ffmpeg, dan error kesimpen di diagnostik.log. Kalo ada yang gagal, buka/salin log ini terus kirim.',
              style: TextStyle(fontSize: 11, color: t.muted)),
          const SizedBox(height: 10),
          Row(children: [
            _pillBtn('Buka Log', Icons.description_outlined, _openDiagLog,
                small: true, width: 120),
            const SizedBox(width: 8),
            _pillBtn('Salin Log', Icons.copy_outlined, _copyDiagLog,
                small: true, width: 120),
          ]),
        ])),
      ]),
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
                color: t.container,
                borderRadius: BorderRadius.circular(21),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(fit: StackFit.expand, children: [
                ValueListenableBuilder<Uint8List?>(
                  valueListenable: previewN,
                  builder: (_, previewBytes, __) => previewBytes != null
                      ? Image.memory(previewBytes,
                          fit: BoxFit.contain,
                          gaplessPlayback: true,
                          filterQuality: FilterQuality.medium,
                          cacheWidth:
                              (w * MediaQuery.of(context).devicePixelRatio)
                                  .round()
                                  .clamp(320, 1280))
                      : Center(
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            Image.asset(
                                isDark
                                    ? 'assets/frame-logo-white.png'
                                    : 'assets/frame-logo-black.png',
                                width: 72,
                                height: 72),
                            const SizedBox(height: 8),
                            Text(
                                hasFile ? 'Memuat preview…' : 'Belum ada video',
                                style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    color: t.text)),
                            const SizedBox(height: 8),
                            Text(
                                hasFile
                                    ? 'Sebentar bang, frame lagi diambil'
                                    : 'Klik buka video, atau drag & drop file ke sini',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 12, color: t.muted)),
                          ]),
                        ),
                ),
                if (hasFile)
                  Positioned(
                    left: 12,
                    top: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 5),
                      decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.72),
                          borderRadius: BorderRadius.circular(999)),
                      child: Text(fileName,
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.white)),
                    ),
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
      _pillBtn('Set', Icons.gps_fixed, onSet, small: true, width: 84),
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
            '±$batchEst frame ${switch (p.batchMode) {
            'unik' => 'unik',
            'interpolasi' => 'interpolasi',
            _ => '(duplikat boleh)'
          }} • '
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
            _lab('INTERVAL BATCH (DTK)'),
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
              for (final (i, (mode, label)) in [
                ('unik', 'Frame unik'),
                ('interval', 'Sesuai interval'),
                ('interpolasi', 'Interpolasi'),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: _chip(
                      label,
                      p.batchMode == mode,
                      busy || picking
                          ? null
                          : () {
                              setState(() => p.batchMode = mode);
                              _savePrefs();
                            }),
                ),
              ],
            ]),
            if (p.batchMode == 'interpolasi') ...[
              const SizedBox(height: 6),
              Text(
                  'Interpolasi: frame tengah dibikin dari tebakan gerakan, interval beneran asli tanpa duplikat. Prosesnya berat + bisa ada artefak di gerakan cepet.',
                  style: TextStyle(fontSize: 11, color: t.warn, height: 1.4)),
            ],
            const SizedBox(height: 10),
            _lab('RENTANG'),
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
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                  color: t.container, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                Expanded(
                    child: Text('Frame ±$batchEst',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: t.text))),
                Expanded(
                    child: Text('Estimasi ${_fmtBytes(_batchEstBytes)}',
                        style: TextStyle(fontSize: 13, color: t.muted))),
              ]),
            ),
            const SizedBox(height: 7),
            Text('${fmtTime(batchStart)} – ${fmtTime(batchEnd)} · $batchInfo',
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
          hasFile && !busy && !picking ? _saveBatch : null,
          primary: true),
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
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                  color: t.container, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                Expanded(
                    child: Text('Durasi ${fmtDur(cutEnd - cutStart)} dtk',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: t.text))),
                Expanded(
                    child: Text('Mode ${p.cutFast ? 'Cepat' : 'Akurat'}',
                        style: TextStyle(fontSize: 13, color: t.muted))),
              ]),
            ),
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

class _CropPainter extends CustomPainter {
  final CropRect r;
  final bool dark;
  const _CropPainter(this.r, this.dark);
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(r.x * size.width, r.y * size.height,
        r.w * size.width, r.h * size.height);
    final dim = Paint()..color = Colors.black.withOpacity(0.45);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, rect.top), dim);
    canvas.drawRect(
        Rect.fromLTWH(0, rect.bottom, size.width, size.height - rect.bottom),
        dim);
    canvas.drawRect(Rect.fromLTWH(0, rect.top, rect.left, rect.height), dim);
    canvas.drawRect(
        Rect.fromLTWH(
            rect.right, rect.top, size.width - rect.right, rect.height),
        dim);
    final line = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRect(rect, line);
    final grid = Paint()
      ..color = Colors.white.withOpacity(0.65)
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      canvas.drawLine(Offset(rect.left + rect.width * i / 3, rect.top),
          Offset(rect.left + rect.width * i / 3, rect.bottom), grid);
      canvas.drawLine(Offset(rect.left, rect.top + rect.height * i / 3),
          Offset(rect.right, rect.top + rect.height * i / 3), grid);
    }
    final handleFill = Paint()..color = Colors.white;
    final handleBorder = Paint()
      ..color = const Color(0xFF111111)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final c in [
      rect.topLeft,
      rect.topRight,
      rect.bottomLeft,
      rect.bottomRight
    ]) {
      final hr = Rect.fromCenter(center: c, width: 16, height: 16);
      canvas.drawRRect(
          RRect.fromRectAndRadius(hr, const Radius.circular(4)), handleFill);
      canvas.drawRRect(
          RRect.fromRectAndRadius(hr, const Radius.circular(4)), handleBorder);
    }
  }

  @override
  bool shouldRepaint(_CropPainter old) => old.r != r || old.dark != dark;
}
