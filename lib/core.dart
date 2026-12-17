// ConkFrame core logic murni (tanpa Flutter/IO) — unit-testable.
// Probe parsing, estimasi batch, format waktu, sanitasi nama, prefs.
import 'dart:io';
import 'dart:math' as math;

String fmtTime(double t) {
  t = math.max(0, t);
  final h = (t / 3600).floor();
  final m = ((t - h * 3600) / 60).floor();
  final s = t - h * 3600 - m * 60;
  final ss = s.toStringAsFixed(1).padLeft(4, '0');
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$ss';
  return '${m.toString().padLeft(2, '0')}:$ss';
}

String fmtDur(double t) =>
    math.max(0, t).toStringAsFixed(1).replaceAll('.', ',');

String fmtNum(double t, int dec) => t.toStringAsFixed(dec).replaceAll('.', ',');

/// Interval efektif batch. Mode unik: ora lebih rapat dari fps sumber
/// (anti frame duplikat). Mode sesuai interval: paksa interval user.
double effInterval(double interval, double fps, bool unique) {
  if (!unique || fps <= 0) return interval;
  return math.max(interval, 1 / fps);
}

/// Mode batch Convert: 'unik' frame asli doang, 'interval' paksa interval
/// (duplikat boleh), 'interpolasi' frame tengah disintesis minterpolate
/// biar interval beneran asli tanpa duplikat persis.
const batchModes = ['unik', 'interval', 'interpolasi'];

double effIntervalMode(double interval, double fps, String mode) =>
    effInterval(interval, fps, mode == 'unik');

/// Filter ffmpeg batch per mode. Interpolasi: minterpolate ke fps target
/// (1/interval) + fps eof_action=pass biar frame endpoint ikut keluar
/// (8fps/30,93dtk interval 0,1 -> 310 frame, terverifikasi sintetis).
/// Target <= fps sumber: ora perlu sintesis, fps filter biasa cukup.
String batchModeFilter(String mode, double interval, double fps) {
  final eff = effIntervalMode(interval, fps, mode);
  final target = 1 / interval;
  if (mode == 'interpolasi' && (fps <= 0 || target > fps)) {
    final t = target.toStringAsFixed(6);
    return 'minterpolate=fps=$t:mi_mode=mci:mc_mode=aobmc:me_mode=bidir:vsbmc=1,'
        'fps=$t:round=near:eof_action=pass';
  }
  return 'fps=${(1 / eff).toStringAsFixed(6)}:round=near:eof_action=pass';
}

/// Estimasi jumlah frame batch. Endpoint akhir ora ikut (fps filter),
/// jadi ceil(L/eff - eps), minimal 1 kalau rentang > 0.
int batchEstimate(double length, double eff) {
  if (length <= 0 || eff <= 0) return 0;
  return math.max(1, (length / eff - 1e-9).ceil());
}

/// Kualitas JPG UI 50..100 -> ffmpeg -q:v 16..2 (makin kecil makin bagus).
int qualityToQ(double quality) =>
    (31 - quality / 100 * 30).round().clamp(2, 31);

/// Nama file aman: buang karakter ilegal + %, potong 80 char.
String sanitizeStem(String stem) {
  var s = stem.replaceAll(RegExp(r'[\\/:*?"<>|%]'), '_').trim();
  s = s.replaceAll(RegExp(r'\s+'), ' ');
  if (s.length > 80) s = s.substring(0, 80).trim();
  return s.isEmpty ? 'video' : s;
}

class ProbeInfo {
  final double duration; // detik, sudah dikurang start offset
  final double startOffset;
  final int streamIndex; // index absolut stream video utama
  final int width, height;
  final double sar; // sample aspect ratio, 1 = square
  final double fps;
  final int rotation; // 0/90/180/270 display rotation
  final String codec;
  final String pixFmt;
  final bool isHdr;
  final bool hasAudio;
  final bool hasSubtitle;
  const ProbeInfo({
    required this.duration,
    required this.startOffset,
    required this.streamIndex,
    required this.width,
    required this.height,
    required this.sar,
    required this.fps,
    required this.rotation,
    required this.codec,
    required this.pixFmt,
    required this.isHdr,
    required this.hasAudio,
    required this.hasSubtitle,
  });
  int get dispW {
    final w = (width * sar).round();
    return (rotation == 90 || rotation == 270) ? height : w;
  }

  int get dispH {
    final w = (width * sar).round();
    return (rotation == 90 || rotation == 270) ? w : height;
  }

  double get aspect => dispW > 0 && dispH > 0 ? dispW / dispH : 16 / 9;

  ProbeInfo withDuration(double d) => ProbeInfo(
        duration: d,
        startOffset: startOffset,
        streamIndex: streamIndex,
        width: width,
        height: height,
        sar: sar,
        fps: fps,
        rotation: rotation,
        codec: codec,
        pixFmt: pixFmt,
        isHdr: isHdr,
        hasAudio: hasAudio,
        hasSubtitle: hasSubtitle,
      );
}

class _Stream {
  int index = -1;
  String codec = '';
  int w = 0, h = 0;
  double sar = 1, fps = 0;
  int rotation = 0;
  String pixFmt = '';
  bool attachedPic = false;
  bool hdr = false;
}

/// Parse output `ffmpeg -hide_banner -i file` (stderr).
/// Anchor ^\s*Duration: / ^\s*Stream # biar metadata title ora ngeracun
/// (baris title mulai 'title :' jadi ora match). Format stream longgar:
/// 'Stream #0:0[0x1](und): Video:', '(und)[0x1]', '(default)', dll semua
/// diterima — yang penting anchor Stream # + jenis Video/Audio/Subtitle.
/// Durasi ora kebaca (N/A) tapi stream video ada: return info duration 0,
/// caller estimasi durasi via decode null. Null cuma kalau ora ada stream
/// video valid sama sekali.
ProbeInfo? parseProbe(String rawText) {
  // ffmpeg Windows stderr CRLF: split('\n') ninggalin \r di ujung baris,
  // regex stream (.*)$ gagal match \r -> parse NULL. Normalisasi dulu.
  final text = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  double? rawDur;
  var startOffset = 0.0;
  final streams = <_Stream>[];
  var hasAudio = false, hasSubtitle = false;
  _Stream? current;
  final durRe = RegExp(
      r'^\s*Duration:\s*(\d+):(\d+):([\d.]+)(?:\s*,\s*start:\s*(-?[\d.]+))?');
  final durAltRe = RegExp(r'^\s*Duration:\s*([\d.]+)\s*(?:s|sec)');
  final streamRe = RegExp(
      r'^\s*Stream #\d+:(\d+).*?:\s*(Video|Audio|Subtitle|Data):\s*(.*)$');
  for (final line in text.split('\n')) {
    final dm = durRe.firstMatch(line);
    if (dm != null && rawDur == null) {
      rawDur = int.parse(dm.group(1)!) * 3600 +
          int.parse(dm.group(2)!) * 60 +
          double.parse(dm.group(3)!);
      startOffset = double.tryParse(dm.group(4) ?? '') ?? 0;
      if (startOffset < 0) startOffset = 0;
      continue;
    }
    if (rawDur == null) {
      final am = durAltRe.firstMatch(line);
      if (am != null) {
        rawDur = double.tryParse(am.group(1)!);
        continue;
      }
    }
    final sm = streamRe.firstMatch(line);
    if (sm != null) {
      final kind = sm.group(2)!;
      if (kind == 'Audio') hasAudio = true;
      if (kind == 'Subtitle') hasSubtitle = true;
      if (kind != 'Video') {
        current = null;
        continue;
      }
      final rest = sm.group(3) ?? '';
      final st = _Stream()
        ..index = int.parse(sm.group(1)!)
        ..codec = rest.trim().split(RegExp(r'[\s,(]')).first.toLowerCase()
        ..attachedPic = line.contains('attached pic');
      // Dimensi: token WxH pertama di bagian format (setelah codec).
      final dimM = RegExp(r'\b(\d{2,5})x(\d{2,5})\b').firstMatch(rest);
      if (dimM != null) {
        st.w = int.parse(dimM.group(1)!);
        st.h = int.parse(dimM.group(2)!);
      }
      final sarM = RegExp(r'SAR\s+(\d+):(\d+)').firstMatch(rest);
      if (sarM != null) {
        final a = int.parse(sarM.group(1)!), b = int.parse(sarM.group(2)!);
        if (a > 0 && b > 0) st.sar = a / b;
      }
      final fpsM = RegExp(r'([\d.]+)\s*fps').firstMatch(rest);
      final tbrM = RegExp(r'([\d.]+)\s*tbr').firstMatch(rest);
      st.fps = double.tryParse(fpsM?.group(1) ?? '') ??
          double.tryParse(tbrM?.group(1) ?? '') ??
          0;
      // pix_fmt token pertama setelah codec di rest (mis. yuv420p10le).
      final pf =
          RegExp(r'\b(yuv\w+|rgb\w+|bgr\w+|gray\w*|nv12|p010\w*|gbrp\w*)\b')
              .firstMatch(rest);
      st.pixFmt = pf?.group(1) ?? '';
      st.hdr = rest.contains('bt2020') ||
          rest.contains('smpte2084') ||
          rest.contains('arib-std-b67');
      streams.add(st);
      current = st;
      continue;
    }
    // Side data / metadata milik stream video terakhir.
    if (current != null) {
      final rotM = RegExp(r'rotation of (-?\d+) degrees').firstMatch(line);
      if (rotM != null) {
        current.rotation = ((int.parse(rotM.group(1)!) % 360) + 360) % 360;
      }
      final metaRot = RegExp(r'^\s*rotate\s*:\s*(-?\d+)\s*$').firstMatch(line);
      if (metaRot != null) {
        current.rotation = ((int.parse(metaRot.group(1)!) % 360) + 360) % 360;
      }
    }
  }
  var dur = (rawDur ?? 0) - startOffset;
  if (dur <= 0 && (rawDur ?? 0) > 0) {
    // start offset bogus >= durasi: pake durasi mentah, offset dibuang.
    dur = rawDur!;
    startOffset = 0;
  }
  if (dur < 0) dur = 0;
  final candidates =
      streams.where((s) => !s.attachedPic && s.w >= 2 && s.h >= 2).toList();
  if (candidates.isEmpty) return null;
  candidates.sort((a, b) => (b.w * b.h).compareTo(a.w * a.h));
  final main = candidates.first;
  return ProbeInfo(
    duration: dur,
    startOffset: startOffset,
    streamIndex: main.index,
    width: main.w,
    height: main.h,
    sar: main.sar,
    fps: main.fps,
    rotation: main.rotation,
    codec: main.codec,
    pixFmt: main.pixFmt,
    isHdr: main.hdr,
    hasAudio: hasAudio,
    hasSubtitle: hasSubtitle,
  );
}

/// Durasi dari output ffmpeg -i (buat validasi output potong).
double? parseDuration(String rawText) {
  final text = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final m = RegExp(r'^\s*Duration:\s*(\d+):(\d+):([\d.]+)', multiLine: true)
      .firstMatch(text);
  if (m == null) return null;
  return int.parse(m.group(1)!) * 3600 +
      int.parse(m.group(2)!) * 60 +
      double.parse(m.group(3)!);
}

class Prefs {
  bool dark = false; // legacy, dimigrasi ke themeMode
  String themeMode = 'terang'; // terang | gelap | sistem
  bool formatPng = true;
  double quality = 95;
  double interval = 0.1;
  bool cutFast = false;
  bool batchUnique = true; // legacy, dimigrasi ke batchMode
  String batchMode = 'unik'; // unik | interval | interpolasi
  bool pngFast = true;
  String gpuMode = 'auto'; // auto | on | off
  bool cutGpu = true;
  String outDir = '';
}

/// Parse prefs per-field: satu field rusak ora buang semua setting.
Prefs parsePrefs(Object? raw, String defaultOutDir) {
  final p = Prefs()..outDir = defaultOutDir;
  if (raw is! Map) return p;
  bool b(String k, bool dflt) => raw[k] is bool ? raw[k] as bool : dflt;
  p.dark = b('dark', false);
  final tm = raw['themeMode'];
  p.themeMode = (tm is String && ['terang', 'gelap', 'sistem'].contains(tm))
      ? tm
      : (p.dark ? 'gelap' : 'terang');
  p.formatPng = b('formatPng', true);
  p.cutFast = b('cutFast', false);
  p.batchUnique = b('batchUnique', true);
  final bm = raw['batchMode'];
  p.batchMode = (bm is String && batchModes.contains(bm))
      ? bm
      : (p.batchUnique ? 'unik' : 'interval');
  p.pngFast = b('pngFast', true);
  p.cutGpu = b('cutGpu', true);
  final q = raw['quality'];
  if (q is num && q.isFinite) p.quality = q.toDouble().clamp(50, 100);
  final iv = raw['interval'];
  if (iv is num && [0.1, 0.5, 1.0, 2.0, 5.0].contains(iv.toDouble())) {
    p.interval = iv.toDouble();
  }
  final gm = raw['gpuMode'];
  if (gm is String && ['auto', 'on', 'off'].contains(gm)) p.gpuMode = gm;
  final od = raw['outDir'];
  if (od is String && od.trim().isNotEmpty && od.length < 1000) {
    p.outDir = od.trim();
  }
  return p;
}

Map<String, dynamic> prefsToJson(Prefs p) => {
      'dark': p.themeMode == 'gelap',
      'themeMode': p.themeMode,
      'formatPng': p.formatPng,
      'quality': p.quality,
      'interval': p.interval,
      'cutFast': p.cutFast,
      'batchUnique': p.batchMode == 'unik',
      'batchMode': p.batchMode,
      'pngFast': p.pngFast,
      'gpuMode': p.gpuMode,
      'cutGpu': p.cutGpu,
      'outDir': p.outDir,
    };

// ---------- v0.5.0: crop, antrian, riwayat ----------
class CropRect {
  final double x, y, w, h; // normalized 0..1
  const CropRect(this.x, this.y, this.w, this.h);
  static const full = CropRect(0.08, 0.08, 0.84, 0.84);
  CropRect clamp() {
    final nw = w.clamp(0.05, 1.0).toDouble();
    final nh = h.clamp(0.05, 1.0).toDouble();
    return CropRect(x.clamp(0.0, 1 - nw).toDouble(),
        y.clamp(0.0, 1 - nh).toDouble(), nw, nh);
  }
}

/// Rect terbesar di tengah dengan rasio target (w/h) utk gambar imgW x imgH.
CropRect cropForRatio(double? ratio, int imgW, int imgH) {
  if (ratio == null || imgW <= 0 || imgH <= 0) return CropRect.full;
  final imgRatio = imgW / imgH;
  double nw, nh;
  if (ratio >= imgRatio) {
    nw = 0.92;
    nh = (0.92 * imgW / ratio) / imgH;
  } else {
    nh = 0.92;
    nw = (0.92 * imgH * ratio) / imgW;
  }
  return CropRect((1 - nw) / 2, (1 - nh) / 2, nw, nh).clamp();
}

/// Pixel crop dari rect normalized; minimal 2px, di dalam batas.
({int x, int y, int w, int h}) cropPixels(CropRect r, int imgW, int imgH) {
  final c = r.clamp();
  var w = math.max(2, (c.w * imgW).round());
  var h = math.max(2, (c.h * imgH).round());
  w = math.min(w, imgW);
  h = math.min(h, imgH);
  final x = (c.x * imgW).round().clamp(0, imgW - w).toInt();
  final y = (c.y * imgH).round().clamp(0, imgH - h).toInt();
  return (x: x, y: y, w: w, h: h);
}

class HistoryEntry {
  final int ts; // epoch ms
  final String kind, input, output, status; // status: selesai|gagal|batal
  const HistoryEntry(this.ts, this.kind, this.input, this.output, this.status);
  Map<String, dynamic> toJson() => {
        'ts': ts,
        'kind': kind,
        'input': input,
        'output': output,
        'status': status
      };
  static HistoryEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final ts = raw['ts'], kind = raw['kind'], input = raw['input'];
    final output = raw['output'], status = raw['status'];
    if (ts is! num || kind is! String || input is! String) return null;
    return HistoryEntry(ts.toInt(), kind, input, output is String ? output : '',
        status is String ? status : 'selesai');
  }
}

List<HistoryEntry> parseHistory(Object? raw) {
  if (raw is! List) return [];
  return raw
      .map(HistoryEntry.fromJson)
      .whereType<HistoryEntry>()
      .take(100)
      .toList();
}

/// Nama kandidat unik: n=1 nama asli, n>=2 'nama (n)' sebelum ekstensi.
String uniqueCandidateName(String baseName, int n) {
  if (n <= 1) return baseName;
  final dot = baseName.lastIndexOf('.');
  if (dot > 0) {
    return '${baseName.substring(0, dot)} ($n)${baseName.substring(dot)}';
  }
  return '$baseName ($n)';
}

/// Rename partial -> nama final unik di [dir]. Target yang sudah ada
/// (folder/file hasil sebelumnya) ora ditimpa: geser ke ' (2)', ' (3)', dst.
/// Ini fix PathExistsException Windows: rename folder ke folder existing gagal.
Future<String> renameToUnique(String partial, String dir, String baseName,
    {bool isDir = false,
    String sep = '/',
    String Function(String)? mapPath}) async {
  final map = mapPath ?? (p) => p;
  for (var n = 1; n < 10000; n++) {
    final cand = '$dir$sep${uniqueCandidateName(baseName, n)}';
    // Cek eksplisit semua tipe entity (file/folder/link) sebelum rename:
    // Windows Directory.rename ke target existing throw PathExists,
    // File.rename bisa nimpa — dua-duanya ora boleh kejadian.
    if (FileSystemEntity.typeSync(map(cand), followLinks: false) !=
        FileSystemEntityType.notFound) {
      continue;
    }
    try {
      if (isDir) {
        await Directory(map(partial)).rename(map(cand));
      } else {
        await File(map(partial)).rename(map(cand));
      }
      return cand;
    } on PathExistsException {
      continue; // balapan sama proses lain: coba nama berikutnya
    }
  }
  throw 'Ora bisa bikin nama unik di $dir';
}
