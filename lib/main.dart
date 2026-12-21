// ignore_for_file: deprecated_member_use
// Frame v0.6.1 Flutter Windows by Becca Labs — redesign brand kit mono,
// logo Stacked Frames. ffmpeg.exe wajib sebelahan Frame.exe (installer).
// Pipeline installer-only, tanpa updater.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';

const kVersion = '0.6.2';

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
  Color get muted => dark ? const Color(0xFFC9C9D4) : const Color(0xFF3F3F46);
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
  Color get lab => text;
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
  bool sidebarCollapsed = false;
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
  final statusN = ValueNotifier<String>('Ready. Open a video to start.');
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
      ? '${probe!.dispW}×${probe!.dispH}${fps > 0 ? ' • ${fmtDur(fps)} fps' : ''} • ${fmtDur(duration)}s'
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
        _setStatus('Busy processing, drop ignored for now.');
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
      _setStatus('Dropped file is not a supported video or image.');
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
            'ffmpeg.exe not found next to Frame.exe. Please reinstall.');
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
        _setStatus('Failed to save settings: $e');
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
    if (s.contains('Failed') ||
        s.contains('gagal') ||
        s.contains('saved') ||
        s.contains('failed')) {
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
    _diag('OPEN_LOG', 'from Settings > Diagnostics');
    try {
      if (!_diagFile.existsSync()) _diagFile.createSync(recursive: true);
      await Process.start('notepad.exe', [_diagFile.path]);
    } catch (_) {
      try {
        await Process.start(_explorer, ['/select,${_diagFile.path}']);
      } catch (e) {
        _setStatus('Could not open log: ${_friendlyError(e)}');
      }
    }
  }

  Future<void> _clearDiagLog() async {
    try {
      _prefsDir.createSync(recursive: true);
      _diagFile.writeAsStringSync('', flush: true);
      _diag('CLEAR_LOG', 'from Settings > Diagnostics');
      _setStatus('Diagnostic log cleared.');
    } catch (e) {
      _setStatus('Failed to clear log: ${_friendlyError(e)}');
    }
  }

  Future<void> _copyDiagLog() async {
    try {
      final text = _diagFile.existsSync() ? _diagFile.readAsStringSync() : '';
      final tail =
          text.length > 60000 ? text.substring(text.length - 60000) : text;
      await Clipboard.setData(ClipboardData(text: tail));
      _setStatus('Diagnostic log copied, ready to paste.');
    } catch (e) {
      _setStatus('Failed to copy log: ${_friendlyError(e)}');
    }
  }

  void _setPos(double v) {
    pos = v.clamp(0.0, math.max(0.0, duration)).toDouble();
    posN.value = pos;
  }

  String _friendlyError(Object e) {
    final s = e.toString().trim();
    if (s.contains('Cancelled')) return 'Cancelled.';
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
      throw 'ffmpeg not found or failed to run. Place ffmpeg.exe next to Frame.exe.';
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
      throw 'ffmpeg timed out (${timeout.inSeconds}s), cancelled.';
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
          _setStatus('$label (GPU failed, retrying on CPU…)');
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
      throw 'ffmpeg not found or failed to run. Place ffmpeg.exe next to Frame.exe.';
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
    if (_cancelled) throw 'Cancelled';
    if (code != 0) {
      _diag('FFMPEG_GAGAL', '$label exit=$code stderr=${tail.join(' | ')}');
      throw _friendlyError(tail.join('\n'));
    }
  }

  void _cancelActive() {
    if (_activeProc == null) return;
    _cancelled = true;
    _setStatus('Cancelling…');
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
      throw '$what failed: output file is empty or was not created.';
    }
  }

  Future<void> _validateCut(String path, double expectedSec) async {
    await _validateFile(path, 'Potong');
    final r = await _runRaw(['-hide_banner', '-i', _long(path)],
        timeout: const Duration(seconds: 30));
    final info = parseProbe(r.stderr);
    if (info == null) throw 'Cut failed: output has no valid video stream.';
    if (info.duration < math.min(0.2, expectedSec * 0.5)) {
      throw 'Cut failed: output duration ${fmtDur(info.duration)}s is too short.';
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
    throw 'Could not create a unique partial folder in $dir';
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
    throw 'Could not create a unique partial file in $dir';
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
      throw 'Could not create save folder: $dir ($e)';
    }
    final type = FileSystemEntity.typeSync(_long(dir));
    if (type != FileSystemEntityType.directory) {
      throw 'Save folder is not a folder: $dir';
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
              ? 'Image|*.png;*.jpg;*.jpeg;*.webp;*.bmp|All files|*.*'
              : 'Video|*.mp4;*.mov;*.mkv;*.webm;*.avi;*.m4v;*.ts;*.m2ts;*.wmv;*.flv;*.mpg;*.mpeg|All files|*.*',
        },
      );
      final outF = proc.stdout.transform(utf8.decoder).join();
      final code = await proc.exitCode.timeout(const Duration(minutes: 5));
      final out = (await outF).trim();
      if (code != 0) {
        _setStatus('Could not open $kind dialog.');
        return null;
      }
      return (out.isEmpty || out == '__CANCEL__') ? null : out;
    } on TimeoutException {
      proc?.kill(ProcessSignal.sigkill); // ora ninggalin dialog yatim
      _setStatus('Dialog timed out, cancelled.');
      return null;
    } catch (e) {
      _setStatus('Dialog failed: ${_friendlyError(e)}');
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
      _setStatus('Save folder changed.');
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
      _setStatus('Busy processing, please wait.');
      return;
    }
    final ext = path.split('.').last.toLowerCase();
    if (!_videoExts.contains(ext)) {
      _setStatus('That file is not a supported video.');
      return;
    }
    if (!File(_long(path)).existsSync()) {
      _setStatus('File not found: $path');
      return;
    }
    final gen = ++_loadGen;
    _previewGen++;
    _playTimer?.cancel();
    setState(() {
      busy = true;
      playing = false;
      status = 'Reading video…';
    });
    try {
      final st = File(_long(path)).statSync();
      final cacheKey = '$path|${st.size}|${st.modified.millisecondsSinceEpoch}';
      var info = _probeCache[cacheKey];
      if (info == null) {
        info = await _probeRobust(path);
        if (info == null) {
          throw 'Could not read video duration/stream. Check Settings > Diagnostics > Open Log.';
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
        status = 'Video opened. Drag the slider, 0.1s precision.';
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
      if (bytes.isEmpty) throw 'empty preview';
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
        _setStatus('Preview failed at ${fmtTime(at)}: ${_friendlyError(e)}');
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
    final job = _startJob('Save Frame', fileName);
    setState(() {
      busy = true;
      status = 'Saving frame ${snapPng ? 'PNG' : 'JPG'}…';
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
      _setStatus('Frame saved: $out');
    } catch (e) {
      var note = '';
      if (partial != null && !await _deleteQuiet(partial)) {
        note = ' File parsial gagal dihapus: $partial';
      }
      _finishJob(job, _cancelled ? 'batal' : 'gagal', '');
      _setStatus('Failed to save frame: ${_friendlyError(e)}$note');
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
      _setStatus('Batch range is empty.');
      return;
    }
    final count = batchEst;
    if (count > 5000) {
      _setStatus(
          'Too many: $count frames. Increase the interval or shorten the range.');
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
        _startJob('Convert MP4 to ${snapPng ? 'PNG' : 'JPG'}', fileName);
    setState(() {
      busy = true;
      status = 'Extracting ±$count frames… 0%';
    });
    _cancelled = false;
    String? partialDir, finalDir;
    try {
      await _ensureOutDir(snapOut);
      final free = await _freeBytes(snapOut);
      if (free != null && snapEstBytes > free * 0.95) {
        throw 'Not enough disk space: estimated ${_fmtBytes(snapEstBytes)}, '
            '${_fmtBytes(free.toDouble())} free.';
      }
      final ext = snapPng ? 'png' : 'jpg';
      final modeTag = snapMode; // unik | interval | interpolasi (suffix folder)
      _diag('BATCH',
          'mode=$snapMode interval=$snapInterval eff=$snapEff fpsSumber=$snapFps estimasi=$count');
      final base =
          '$snapStem-frames-${_stamp(snapStart)}-every${fmtDur(snapEff).replaceAll('.', '_')}s-$modeTag';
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
        throw 'Batch failed: 0 frames created (range/interval hit no frames).';
      }
      finalDir = await _renameUnique(partialDir, snapOut, base, isDir: true);
      _finishJob(job, 'selesai', finalDir);
      _setStatus('Batch saved $files frames to: $finalDir');
    } catch (e) {
      var note = '';
      if (partialDir != null && !await _deleteQuiet(partialDir, dir: true)) {
        note = ' Folder parsial gagal dihapus: $partialDir';
      }
      _finishJob(job, _cancelled ? 'batal' : 'gagal', '');
      _setStatus(_cancelled
          ? 'Batch cancelled, partial folder deleted.$note'
          : 'Batch failed: ${_friendlyError(e)}$note');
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
      _setStatus('Cut range is empty. Set Start and End first.');
      return;
    }
    _stopPlay();
    final snapFast = p.cutFast, snapOut = p.outDir, snapStem = _stem;
    final snapStart = cutStart, snapEnd = cutEnd;
    final snapGpu = p.cutGpu && qsvEncode && gpuUsable;
    final job = _startJob('Cut Video', fileName);
    setState(() {
      busy = true;
      status =
          snapFast ? 'Cutting (fast)… 0%' : 'Cutting accurately (re-encode)… 0%';
    });
    _cancelled = false;
    String? partial, out;
    try {
      await _ensureOutDir(snapOut);
      final stem = '$snapStem-cut-${_stamp(snapStart)}-${_stamp(snapEnd)}';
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
          _setStatus('GPU failed, retrying on CPU…');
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
      _setStatus('Video cut saved: $out');
    } catch (e) {
      var note = '';
      if (partial != null && !await _deleteQuiet(partial)) {
        note = ' File parsial gagal dihapus: $partial';
      }
      _finishJob(job, _cancelled ? 'batal' : 'gagal', '');
      _setStatus(_cancelled
          ? 'Cut cancelled, partial file deleted.$note'
          : 'Cut failed: ${_friendlyError(e)}$note');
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
      _setStatus('Could not open folder: ${_friendlyError(e)}');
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
      _setStatus('Image not found: $path');
      return;
    }
    setState(() {
      busy = true;
      status = 'Reading image…';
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
        status = 'Image opened. Drag the crop box.';
      });
      cropRectN.value = cropForRatio(cropRatio, cropImgW, cropImgH);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          status = 'Failed to read image: ${_friendlyError(e)}';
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
      status = 'Grabbing frame for crop…';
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
          status = 'Failed to grab frame: ${_friendlyError(e)}';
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
        _startJob('Crop Image', src.split(Platform.pathSeparator).last);
    setState(() {
      busy = true;
      status = 'Cropping image ${px.w}×${px.h}…';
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
      _setStatus('Cropped image saved: $out');
    } catch (e) {
      if (partial != null) await _deleteQuiet(partial);
      _finishJob(job, _cancelled ? 'batal' : 'gagal', '');
      _setStatus('Failed to crop image: ${_friendlyError(e)}');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // ---------- UI pieces ----------
  Widget _pillBtn(String label, IconData icon, VoidCallback? onTap,
      {bool primary = false, bool small = false, double? width, bool sameBox = false}) {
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
                  : (primary ? t.activeBg : (sameBox ? t.timeBox : t.btn)),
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
                                  fontWeight: FontWeight.w600,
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
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(label,
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: active ? t.activeText : t.chipText)),
                          ),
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
          fontSize: 13, fontWeight: FontWeight.w600, color: t.lab));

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
            _pillBtn('Cancel', Icons.close, _cancelActive,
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

  void _win(String m) {
    _windowChannel.invokeMethod(m).catchError((_) => null);
  }

  Widget _titleBar() {
    Widget pill(String label, IconData icon, VoidCallback onTap,
        {bool darkPill = false}) {
      final bg = darkPill ? t.activeBg : t.card;
      final fg = darkPill ? t.activeText : t.text;
      return Semantics(
        button: true,
        label: label,
        child: ExcludeSemantics(
          child: Focus(
            canRequestFocus: false,
            child: Material(
              color: bg,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                  side: darkPill
                      ? BorderSide.none
                      : BorderSide(color: t.barBorder)),
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.all(7),
                  child: Tooltip(
                      message: label,
                      child: Icon(icon, size: 17, color: fg)),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget winBtn(IconData icon, String label, VoidCallback onTap,
        {bool danger = false}) {
      return Tooltip(
        message: label,
        child: Semantics(
          button: true,
          label: label,
          child: ExcludeSemantics(
            child: Focus(
              canRequestFocus: false,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onTap,
                  hoverColor: danger
                      ? const Color(0xFFE81123)
                      : t.container,
                  child: SizedBox(
                      width: 46,
                      height: 40,
                      child: Icon(icon, size: 15, color: t.text)),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: 40,
      decoration: BoxDecoration(
          color: t.bg,
          border: Border(bottom: BorderSide(color: t.barBorder))),
      child: Row(children: [
        const SizedBox(width: 10),
        pill(sidebarCollapsed ? 'Expand sidebar' : 'Collapse sidebar',
            Icons.view_sidebar_outlined,
            () => setState(() => sidebarCollapsed = !sidebarCollapsed)),
        const SizedBox(width: 8),
        pill(isDark ? 'Light mode' : 'Dark mode',
            isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            () {
          setState(() => p.themeMode = isDark ? 'terang' : 'gelap');
          _savePrefs();
          _syncTitlebar();
        }, darkPill: true),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => _win('drag'),
            onDoubleTap: () => _win('maximizeToggle'),
            child: const SizedBox.expand(),
          ),
        ),
        winBtn(Icons.remove, 'Minimize', () => _win('minimize')),
        winBtn(Icons.crop_square, 'Maximize', () => _win('maximizeToggle')),
        winBtn(Icons.close, 'Close', () => _win('close'), danger: true),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: t.bg,
        body: Column(children: [
          _titleBar(),
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _sidebar(),
              Expanded(child: _pageBody()),
            ]),
          ),
          _statusBar(),
        ]),
      ),
    );
  }

  static const _nav = [
    ('Home', Icons.home_outlined),
    ('Convert MP4 → PNG', Icons.image_outlined),
    ('Cut Video', Icons.content_cut),
    ('Crop Image', Icons.crop),
    ('Queue', Icons.format_list_bulleted),
    ('History', Icons.history),
    ('Settings', Icons.tune),
  ];

  Widget _sidebar() {
    final collapsed = sidebarCollapsed;
    Widget navItem(int i) {
      final (label, icon) = _nav[i];
      final active = page == i;
      final item = Material(
        color: active ? t.container : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            _stopPlay();
            setState(() => page = i);
          },
          child: SizedBox(
            height: 42,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 12),
              child: Row(
                  mainAxisAlignment: collapsed
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  children: [
                    Icon(icon, size: 21, color: t.text),
                    if (!collapsed) ...[
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(label,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight:
                                    active ? FontWeight.w600 : FontWeight.w500,
                                color: t.text)),
                      ),
                      if (i == 4 && jobs.any((j) => j.status == 'jalan'))
                        Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                                color: t.fill, shape: BoxShape.circle)),
                    ],
                  ]),
            ),
          ),
        ),
      );
      return Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Semantics(
          button: true,
          selected: active,
          label: label,
          child: ExcludeSemantics(
            child: Focus(
                canRequestFocus: false,
                child: collapsed ? Tooltip(message: label, child: item) : item),
          ),
        ),
      );
    }

    Widget groupLabel(String label) => collapsed
        ? const SizedBox(height: 14)
        : Padding(
            padding: const EdgeInsets.fromLTRB(12, 18, 12, 8),
            child: Text(label,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.88,
                    color: t.muted)),
          );

    final logo = Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
          color: t.container, borderRadius: BorderRadius.circular(12)),
      padding: const EdgeInsets.all(7),
      child: Image.asset(isDark
          ? 'assets/frame-logo-white.png'
          : 'assets/frame-logo-black.png'),
    );
    final beccaTile = Container(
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
    );

    // Sidebar Lega 256, footer datar (garis atas, tanpa kartu).
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      width: collapsed ? 76 : 256,
      decoration: BoxDecoration(
          color: t.bg, border: Border(right: BorderSide(color: t.barBorder))),
      padding: EdgeInsets.fromLTRB(collapsed ? 12 : 20, 18, collapsed ? 12 : 20, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (collapsed)
          Center(child: logo)
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(children: [
              logo,
              const SizedBox(width: 10),
              Flexible(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text('Frame',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                            color: t.text)),
                    Text('by Becca Labs',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: t.muted)),
                  ])),
            ]),
          ),
        groupLabel('WORK'),
        for (var i = 0; i < 4; i++) navItem(i),
        groupLabel('HISTORY & SYSTEM'),
        for (var i = 4; i < 7; i++) navItem(i),
        const Spacer(),
        Container(
          padding: const EdgeInsets.only(top: 14),
          decoration:
              BoxDecoration(border: Border(top: BorderSide(color: t.barBorder))),
          child: collapsed
              ? Center(child: beccaTile)
              : Row(children: [
                  beccaTile,
                  const SizedBox(width: 10),
                  Flexible(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text('Becca Labs',
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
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
          title: 'Convert MP4 to PNG',
          subtitle: hasFile
              ? '$fileName · ${fmtDur(duration)}s · ${probe!.dispW}×${probe!.dispH} · ${fmtDur(fps)} fps'
              : 'Convert video into PNG/JPG frames.',
          inspector: _frameInspector()),
      2 => _videoWorkspace(
          title: 'Cut Video',
          subtitle: hasFile
              ? '$fileName · ${fmtDur(duration)}s · ${probe!.dispW}×${probe!.dispH}'
              : 'Cut video with 0.1s precision.',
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
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.88,
                  color: t.muted)),
          const SizedBox(height: 6),
          Text(title,
              style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.9,
                  height: 1.05,
                  color: t.text)),
          const SizedBox(height: 8),
          Text(subtitle,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.5, height: 1.5, color: t.muted)),
        ]),
      ),
      if (action != null) action,
    ]);
  }

  Widget _panel(Widget child) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(21),
          border: Border.all(color: t.barBorder),
        ),
        child: child,
      );

  Widget _berandaPage() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    bool done(HistoryEntry e) => e.status == 'selesai';
    final doneMonth = history.where((e) {
      final d = DateTime.fromMillisecondsSinceEpoch(e.ts);
      return done(e) && d.year == now.year && d.month == now.month;
    }).length;
    final frames =
        history.where((e) => done(e) && e.kind.startsWith('Convert')).length;
    final cuts = history
        .where((e) =>
            done(e) && (e.kind == 'Cut Video' || e.kind == 'Crop Image' || e.kind == 'Potong Video' || e.kind == 'Potong Gambar'))
        .length;
    // Chart bar harian 14 hari dari riwayat asli.
    final days = List.generate(14, (i) {
      final day = today.subtract(Duration(days: 13 - i));
      return history.where((e) {
        final d = DateTime.fromMillisecondsSinceEpoch(e.ts);
        return done(e) &&
            d.year == day.year &&
            d.month == day.month &&
            d.day == day.day;
      }).length;
    });
    final prev14 = history.where((e) {
      final d = DateTime.fromMillisecondsSinceEpoch(e.ts);
      final day = DateTime(d.year, d.month, d.day);
      return done(e) &&
          !day.isBefore(today.subtract(const Duration(days: 27))) &&
          day.isBefore(today.subtract(const Duration(days: 13)));
    }).length;
    final cur14 = days.fold<int>(0, (a, b) => a + b);
    final pct = prev14 == 0
        ? null
        : (((cur14 - prev14) / prev14) * 100).round();
    final maxDay = days.fold<int>(1, (a, b) => b > a ? b : a);
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    String dayLabel(int i) {
      final d = today.subtract(Duration(days: 13 - i));
      return '${d.day} ${months[d.month - 1]}';
    }

    Widget stat(String label, String v, String chip) => Expanded(
          child: _panel(Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(child: _lab(label)),
                  _chip(chip, false, null),
                ]),
                const SizedBox(height: 10),
                Text(v,
                    style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.8,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: t.text)),
              ])),
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _pageHeader(
            'Welcome', 'Home', 'Your export stats, at a glance.'),
        const SizedBox(height: 20),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          stat('Exports done', '$doneMonth', 'This month'),
          const SizedBox(width: 16),
          stat('Frame MP4 → PNG', '$frames', 'Total'),
          const SizedBox(width: 16),
          stat('Video & image cuts', '$cuts', 'Total'),
        ]),
        const SizedBox(height: 16),
        _panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: _lab('Exports, last 14 days')),
            if (pct != null)
              _chip('${pct >= 0 ? '+' : ''}$pct%', false, null),
          ]),
          const SizedBox(height: 18),
          SizedBox(
            height: 150,
            child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < 14; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: Tooltip(
                        message: '${dayLabel(i)} · ${days[i]} exports',
                        child: Container(
                          height: days[i] == 0
                              ? 6
                              : 24 + 126 * (days[i] / maxDay),
                          decoration: BoxDecoration(
                              color: i >= 7
                                  ? t.text
                                  : (isDark
                                      ? const Color(0xFF3A3A46)
                                      : const Color(0xFFC9C9D4)),
                              borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(6))),
                        ),
                      ),
                    ),
                  ],
                ]),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Text(dayLabel(0),
                style: TextStyle(fontSize: 11, color: t.muted)),
            const Spacer(),
            Text(dayLabel(7),
                style: TextStyle(fontSize: 11, color: t.muted)),
            const Spacer(),
            Text(dayLabel(13),
                style: TextStyle(fontSize: 11, color: t.muted)),
          ]),
        ])),
        const SizedBox(height: 16),
        ValueListenableBuilder<int>(
          valueListenable: jobsN,
          builder: (_, __, ___) {
            final running = jobs.where((j) => j.status == 'jalan').firstOrNull;
            if (running == null) {
              return _panel(Row(children: [
                Icon(Icons.check_circle_outline, size: 17, color: t.muted),
                const SizedBox(width: 10),
                Flexible(
                  child: Text('Nothing running. All quiet.',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: t.muted)),
                ),
              ]));
            }
            return _panel(Row(children: [
              Container(
                width: 92,
                height: 52,
                decoration: BoxDecoration(
                    color: t.container,
                    borderRadius: BorderRadius.circular(10)),
                alignment: Alignment.center,
                child: Icon(Icons.movie_outlined, size: 20, color: t.muted),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Running — ${running.kind}',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: t.text)),
                      const SizedBox(height: 8),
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
              const SizedBox(width: 14),
              Text('${(running.progress * 100).round()}%',
                  style: TextStyle(fontSize: 12, color: t.muted)),
              const SizedBox(width: 12),
              _pillBtn('Cancel', Icons.close, _cancelActive,
                  small: true, width: 84),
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
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _pageHeader('Video', title, subtitle,
            action: _pillBtn('Open Video', Icons.file_upload_outlined,
                busy || picking ? null : _openFile,
                primary: true, width: 142)),
        const SizedBox(height: 20),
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
                    padding: const EdgeInsets.all(20),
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
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _pageHeader(
            'Image',
            'Crop Image',
            cropFile == null
                ? 'Drag the crop box, then save.'
                : '$name · $cropImgW×$cropImgH',
            action: Row(mainAxisSize: MainAxisSize.min, children: [
              _pillBtn('From Video Frame', Icons.movie_outlined,
                  hasFile && !busy && !picking ? _cropFromFrame : null,
                  small: true, width: 164),
              const SizedBox(width: 8),
              _pillBtn('Open Image', Icons.image_outlined,
                  busy || picking ? null : _openCropImage,
                  primary: true, small: true, width: 140),
            ])),
        const SizedBox(height: 12),
        Row(children: [
          for (final (label, ratio) in <(String, double?)>[
            ('Free', null),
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
              'Left',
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
              'Right',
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
          _pillBtn('Save', Icons.save_outlined,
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
              Text('No image yet',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: t.text)),
              const SizedBox(height: 6),
              Text(
                  'Click to open an image, drag & drop, or grab a video frame',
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
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _pageHeader('History & System', 'Queue',
            'Running and finished jobs.',
            action: _pillBtn(
                'Clear Finished',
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
                    'Queue is empty. Convert or cut something first.',
                    style: TextStyle(fontSize: 12, color: t.muted)));
              }
              return ListView.separated(
                itemCount: jobs.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) {
                  final j = jobs[i];
                  final label = switch (j.status) {
                    'jalan' => 'Running ${(j.progress * 100).round()}%',
                    'selesai' => 'Done',
                    'batal' => 'Cancelled',
                    _ => 'Failed',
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
                                  'Cancelled', Icons.close, _cancelActive,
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
                              _pillBtn('Open Folder', Icons.folder_outlined,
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
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _pageHeader('History & System', 'History',
            'Your recent exports.',
            action: _pillBtn(
                'Clear History',
                Icons.delete_outline,
                history.isEmpty
                    ? null
                    : () {
                        setState(() => history = []);
                        unawaited(_saveHistory());
                      },
                small: true,
                width: 152)),
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(children: [
            const SizedBox(width: 108),
            Expanded(flex: 5, child: _lab('File')),
            Expanded(flex: 2, child: Center(child: _lab('Time'))),
            Expanded(flex: 3, child: Center(child: _lab('Location'))),
            const SizedBox(width: 122),
          ]),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: history.isEmpty
              ? _panel(Text('No export history yet.',
                  style: TextStyle(fontSize: 12, color: t.muted)))
              : ListView.separated(
                  itemCount: history.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final e = history[i];
                    final d = DateTime.fromMillisecondsSinceEpoch(e.ts);
                    final when =
                        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
                    String short(String v, int n) => v.length <= n
                        ? v
                        : '${v.substring(0, n - 9)}…${v.substring(v.length - 8)}';
                    final kindEn = switch (e.kind) {
                      'Potong Video' => 'Cut Video',
                      'Potong Gambar' => 'Crop Image',
                      'Simpan Frame' => 'Save Frame',
                      _ => e.kind.replaceAll('Convert MP4 ke', 'Convert MP4 to'),
                    };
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
                              Text(short(kindEn, 28),
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: t.text)),
                              const SizedBox(height: 3),
                              Text(short(e.input, 34),
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 12.5, color: t.muted)),
                            ]),
                      ),
                      Expanded(
                          flex: 2,
                          child: Center(
                              child: Text(when,
                                  textAlign: TextAlign.center,
                                  style:
                                      TextStyle(fontSize: 13, color: t.text)))),
                      Expanded(
                          flex: 3,
                          child: Center(
                              child: Text(short(e.output, 36),
                                  textAlign: TextAlign.center,
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      TextStyle(fontSize: 13, color: t.text)))),
                      if (e.output.isNotEmpty)
                        _pillBtn('Open', Icons.folder_outlined,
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
          label: '$title theme',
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

    Widget rowText(String title, String sub) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: t.text)),
            const SizedBox(height: 2),
            Text(sub,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: t.muted)),
          ]),
        );
    Widget divider() => Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Container(height: 1, color: t.divider),
        );

    // Satu kolom: Tema, Folder+GPU, Diagnostik, Tentang di bawah Diagnostik.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _pageHeader('History & System', 'Settings',
            'Theme, folder, performance, diagnostics.'),
        const SizedBox(height: 20),
        _panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _lab('Theme'),
          const SizedBox(height: 12),
          Row(children: [
            themeCard('terang', 'Light', 'Clean white'),
            const SizedBox(width: 10),
            themeCard('gelap', 'Dark', 'Deep black'),
            const SizedBox(width: 10),
            themeCard('sistem', 'System', 'Follow Windows'),
          ]),
        ])),
        const SizedBox(height: 16),
        _panel(Column(children: [
          Row(children: [
            rowText('Save folder', p.outDir),
            _pillBtn('Change', Icons.folder_outlined,
                busy || picking ? null : _changeFolder,
                small: true, width: 92),
          ]),
          divider(),
          _settingsSection(),
        ])),
        const SizedBox(height: 16),
        _panel(Column(children: [
          Row(children: [
            rowText('Diagnostics', 'Log for bug reports.'),
            _pillBtn('Open Log', Icons.description_outlined, _openDiagLog,
                small: true, width: 104),
            const SizedBox(width: 8),
            _pillBtn('Copy Log', Icons.copy_outlined, _copyDiagLog,
                small: true, width: 104),
            const SizedBox(width: 8),
            _pillBtn('Clear Log', Icons.delete_outline, _clearDiagLog,
                small: true, width: 104),
          ]),
          divider(),
          Row(children: [
            rowText('About', 'Frame v$kVersion · by Eja · Becca Labs'),
            _chip('Latest', false, null),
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
                                hasFile ? 'Memuat preview…' : 'No video yet',
                                style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: t.text)),
                            const SizedBox(height: 8),
                            Text(
                                hasFile
                                    ? 'One moment, grabbing the frame'
                                    : 'Click to open a video, or drag & drop a file here',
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
                            '${fmtTime(posV)} / ${fmtTime(duration)}${playing ? '' : ' • no audio'}',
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

  Widget _settingsSection() {
    final dis = busy || picking;
    Widget switchRow(String title, bool value, ValueChanged<bool> onChanged) =>
        Row(children: [
          Expanded(
              child: Text(title,
                  style: TextStyle(fontSize: 13.5, color: t.text))),
          Switch(
              value: value,
              activeColor: t.fill,
              onChanged: dis ? null : onChanged),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('GPU acceleration (QuickSync)',
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: t.text)),
            const SizedBox(height: 2),
            Text(
                qsvDecode
                    ? 'QuickSync detected on this laptop.'
                    : 'QuickSync not detected, running on CPU.',
                style: TextStyle(fontSize: 12, color: t.muted)),
          ]),
        ),
        SizedBox(
          width: 220,
          child: _segmented([
            ('Auto', p.gpuMode == 'auto',
                dis ? null : () { setState(() => p.gpuMode = 'auto'); _savePrefs(); }),
            ('On', p.gpuMode == 'on',
                dis ? null : () { setState(() => p.gpuMode = 'on'); _savePrefs(); }),
            ('Off', p.gpuMode == 'off',
                dis ? null : () { setState(() => p.gpuMode = 'off'); _savePrefs(); }),
          ]),
        ),
      ]),
      const SizedBox(height: 8),
      switchRow('Fast PNG', p.pngFast, (v) {
        setState(() => p.pngFast = v);
        _savePrefs();
      }),
      switchRow('GPU cut', p.cutGpu, (v) {
        setState(() => p.cutGpu = v);
        _savePrefs();
      }),
    ]);
  }

  // Baris Grid Presisi: label 76 tetap, kontrol rata kanan.
  Widget _gridRow(String label, Widget control) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          SizedBox(width: 76, child: _lab(label)),
          Expanded(child: control),
        ]),
      );

  Widget _segmented(List<(String, bool, VoidCallback?)> items) => Row(children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(child: _chip(items[i].$1, items[i].$2, items[i].$3)),
        ],
      ]);

  Widget _rangeRow(String label, double value, VoidCallback? onSet) {
    return Row(children: [
      Expanded(child: _timeBox(label, value)),
      const SizedBox(width: 7),
      _pillBtn('Set', Icons.gps_fixed, onSet, small: true, width: 84, sameBox: true),
    ]);
  }

  Widget _timeBox(String label, double v) {
    // Cuma jam/menit/detik, tanpa tulisan Start/End di dalam kotak.
    return Container(
      height: 37,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
          color: t.timeBox, borderRadius: BorderRadius.circular(10)),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(fmtTime(v),
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
                fontSize: 14, fontWeight: FontWeight.w600, color: t.text)),
      ),
    );
  }

  Widget _frameInspector() {
    final dis = busy || picking;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: SingleChildScrollView(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _gridRow(
                'Format',
                _segmented([
                  ('PNG', p.formatPng,
                      dis ? null : () { setState(() => p.formatPng = true); _savePrefs(); }),
                  ('JPG', !p.formatPng,
                      dis ? null : () { setState(() => p.formatPng = false); _savePrefs(); }),
                ])),
            if (!p.formatPng)
              _gridRow(
                  'Quality',
                  Row(children: [
                    Expanded(
                      child: SliderTheme(
                        data: _sliderTheme,
                        child: Slider(
                          min: 50,
                          max: 100,
                          value: p.quality,
                          onChanged: dis
                              ? null
                              : (v) { setState(() => p.quality = v); _savePrefs(); },
                        ),
                      ),
                    ),
                    Text('${p.quality.round()}%',
                        style: TextStyle(fontSize: 12, color: t.muted)),
                  ])),
            _gridRow(
                'Interval',
                _segmented([
                  for (final v in [0.1, 0.5, 1.0, 2.0, 5.0])
                    (v == v.roundToDouble() ? v.toInt().toString() : v.toString(), p.interval == v,
                        dis ? null : () { setState(() => p.interval = v); _savePrefs(); }),
                ])),
            _gridRow(
                'Mode',
                _segmented([
                  ('Unique frames', p.batchMode == 'unik',
                      dis ? null : () { setState(() => p.batchMode = 'unik'); _savePrefs(); }),
                  ('Exact interval', p.batchMode == 'interval',
                      dis ? null : () { setState(() => p.batchMode = 'interval'); _savePrefs(); }),
                  ('Interpolate', p.batchMode == 'interpolasi',
                      dis ? null : () { setState(() => p.batchMode = 'interpolasi'); _savePrefs(); }),
                ])),
            if (p.batchMode == 'interpolasi')
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(
                    'Interpolation is heavy and may artifact on fast motion.',
                    style: TextStyle(fontSize: 11, color: t.muted, height: 1.4)),
              ),
            _gridRow(
                'Start',
                _rangeRow('Start', batchStart,
                    hasFile && !dis
                        ? () => setState(() {
                              batchStart = pos;
                              if (batchEnd < batchStart) batchEnd = batchStart;
                            })
                        : null)),
            _gridRow(
                'End',
                _rangeRow('Done', batchEnd,
                    hasFile && !dis
                        ? () => setState(() {
                              batchEnd = pos;
                              if (batchStart > batchEnd) batchStart = batchEnd;
                            })
                        : null)),
            Container(height: 1, color: t.divider),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                  child: Text('Frame ±$batchEst',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: t.text))),
              Text('Estimated ${_fmtBytes(_batchEstBytes)}',
                  style: TextStyle(fontSize: 12.5, color: t.muted)),
            ]),
            if (batchEst > 1000)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                    '⚠ $batchEst frames is a lot, this will take a while.',
                    style: TextStyle(fontSize: 11, color: t.muted)),
              ),
            const SizedBox(height: 14),
            _pillBtn('Save Frame', Icons.image_outlined,
                hasFile && !dis ? _saveFrame : null,
                small: true),
          ]),
        ),
      ),
      _progressBar(),
      const SizedBox(height: 10),
      _pillBtn('Extract Batch', Icons.layers_outlined,
          hasFile && !dis ? _saveBatch : null,
          primary: true),
    ]);
  }

  Widget _cutInspector() {
    final dis = busy || picking;
    Widget summary(String k, String v) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Expanded(
                child: Text(k,
                    style: TextStyle(fontSize: 13, color: t.muted))),
            Text(v,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: t.text)),
          ]),
        );
    // Bar datar no.2: tanpa Info Video / keterangan / GPU.
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: SingleChildScrollView(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _gridRow(
                'Start',
                _rangeRow('Start', cutStart,
                    hasFile && !dis
                        ? () => setState(() {
                              cutStart = pos;
                              if (cutEnd < cutStart) cutEnd = cutStart;
                            })
                        : null)),
            _gridRow(
                'End',
                _rangeRow('Done', cutEnd,
                    hasFile && !dis
                        ? () => setState(() {
                              cutEnd = pos;
                              if (cutStart > cutEnd) cutStart = cutEnd;
                            })
                        : null)),
            _gridRow(
                'Mode',
                _segmented([
                  ('Fast', p.cutFast,
                      dis ? null : () { setState(() => p.cutFast = true); _savePrefs(); }),
                  ('Accurate', !p.cutFast,
                      dis ? null : () { setState(() => p.cutFast = false); _savePrefs(); }),
                ])),
            Container(height: 1, color: t.divider),
            const SizedBox(height: 14),
            summary('Duration', '${fmtDur(cutEnd - cutStart)}s'),
            summary('Mode', p.cutFast ? 'Fast' : 'Accurate'),
          ]),
        ),
      ),
      _progressBar(),
      const SizedBox(height: 10),
      _pillBtn('Cut Video', Icons.content_cut,
          hasFile && !dis ? _doCut : null,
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
