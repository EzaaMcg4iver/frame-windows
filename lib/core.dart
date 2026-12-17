// ConkFrame core logic murni (tanpa Flutter/IO) — unit-testable.
// Probe parsing, estimasi batch, format waktu, sanitasi nama, prefs.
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
/// Anchor ketat ^\s*Duration: / ^\s*Stream # biar metadata title ora ngeracun
/// (baris title mulai 'title :' jadi ora match). Format stream ffmpeg baru:
/// 'Stream #0:0[0x1](und): Video:' — bracket id sebelum bahasa, urutan bebas.
/// Return null kalau durasi/stream video ora kebaca.
ProbeInfo? parseProbe(String text) {
  double? rawDur;
  var startOffset = 0.0;
  final streams = <_Stream>[];
  var hasAudio = false, hasSubtitle = false;
  _Stream? current;
  final durRe = RegExp(
      r'^\s*Duration:\s*(\d+):(\d+):([\d.]+)(?:\s*,\s*start:\s*(-?[\d.]+))?');
  final streamRe = RegExp(
      r'^\s*Stream #\d+:(\d+)(?:\([^)]*\)|\[[^\]]*\])*:\s*(\w+):\s*([^,\n]+)(.*)$');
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
    final sm = streamRe.firstMatch(line);
    if (sm != null) {
      final kind = sm.group(2)!;
      if (kind == 'Audio') hasAudio = true;
      if (kind == 'Subtitle') hasSubtitle = true;
      if (kind != 'Video') {
        current = null;
        continue;
      }
      final st = _Stream()
        ..index = int.parse(sm.group(1)!)
        ..codec = sm.group(3)!.trim().split(' ').first.toLowerCase()
        ..attachedPic = line.contains('attached pic');
      final rest = sm.group(4) ?? '';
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
  if (rawDur == null) return null;
  final dur = rawDur - startOffset;
  final candidates =
      streams.where((s) => !s.attachedPic && s.w >= 16 && s.h >= 16).toList();
  if (candidates.isEmpty || dur <= 0) return null;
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
double? parseDuration(String text) {
  final m = RegExp(r'^\s*Duration:\s*(\d+):(\d+):([\d.]+)', multiLine: true)
      .firstMatch(text);
  if (m == null) return null;
  return int.parse(m.group(1)!) * 3600 +
      int.parse(m.group(2)!) * 60 +
      double.parse(m.group(3)!);
}

class Prefs {
  bool dark = false;
  bool formatPng = true;
  double quality = 95;
  double interval = 0.1;
  bool cutFast = false;
  bool batchUnique = true;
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
  p.formatPng = b('formatPng', true);
  p.cutFast = b('cutFast', false);
  p.batchUnique = b('batchUnique', true);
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
      'dark': p.dark,
      'formatPng': p.formatPng,
      'quality': p.quality,
      'interval': p.interval,
      'cutFast': p.cutFast,
      'batchUnique': p.batchUnique,
      'pngFast': p.pngFast,
      'gpuMode': p.gpuMode,
      'cutGpu': p.cutGpu,
      'outDir': p.outDir,
    };
