import 'dart:async';
import 'dart:math' as math;
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:http/http.dart' as http;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';

const kInk = Color(0xFF0B0E13);
const kPanel = Color(0xFF141922);
const kGold = Color(0xFFD9A441);
const kCream = Color(0xFFF3EAD3);
const kMuted = Color(0xFF9AA3AF);
const kNodeEmail = 'shieldoflight@muse.ai';
const kReferralCode = 'OJ5M18';
const kIntakeUrl = 'https://shield-intake.tamshield.workers.dev/submit';
const kAppKey = 'sk-app-fbb38022232cc6af1452b267';

Future<bool> postToIntake(String kind, String text, String email) async {
  try {
    final resp = await http
        .post(
          Uri.parse(kIntakeUrl),
          headers: {
            'Content-Type': 'application/json',
            'X-App-Key': kAppKey,
          },
          body: jsonEncode({'kind': kind, 'text': text, 'email': email}),
        )
        .timeout(const Duration(seconds: 15));
    return resp.statusCode == 200;
  } catch (_) {
    return false;
  }
}
const kBtcAddress = 'bc1qwjlee7q3w6rdpwggsx38a3tc4nr05h9w9qxkev';

void main() => runApp(const ShieldApp());


// ---------- Ambient music: free endless streams, shuffled per request ----------

class MusicChannel {
  final String name, mood, url;
  const MusicChannel(this.name, this.mood, this.url);
}

const kMusicChannels = [
  MusicChannel('Night Cave', 'mystery - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Night%20Cave.mp3'),
  MusicChannel('Crypto', 'mystery - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Crypto.mp3'),
  MusicChannel('Ice Demon', 'mystery - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Ice%20Demon.mp3'),
  MusicChannel('Mystery Bazaar', 'mystery - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Mystery%20Bazaar.mp3'),
  MusicChannel('Covert Affair', 'mystery - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Covert%20Affair.mp3'),
  MusicChannel('Mesmerize', 'mystery - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Mesmerize.mp3'),
  MusicChannel('Darkest Child', 'mystery - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Darkest%20Child.mp3'),
  MusicChannel('The Descent', 'mystery - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/The%20Descent.mp3'),
  MusicChannel('Lightless Dawn', 'mystery - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Lightless%20Dawn.mp3'),
  MusicChannel('Floating Cities', 'discovery - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Floating%20Cities.mp3'),
  MusicChannel('Expeditionary', 'discovery - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Expeditionary.mp3'),
  MusicChannel('Enchanted Journey', 'discovery - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Enchanted%20Journey.mp3'),
  MusicChannel('Perspectives', 'discovery - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Perspectives.mp3'),
  MusicChannel('Wisps of Whorls', 'discovery - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Wisps%20of%20Whorls.mp3'),
  MusicChannel('Water Prelude', 'discovery - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Water%20Prelude.mp3'),
  MusicChannel('Ambiment', 'focus - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Ambiment.mp3'),
  MusicChannel('Long Note One', 'focus - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Long%20Note%20One.mp3'),
  MusicChannel('Long Note Two', 'focus - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Long%20Note%20Two.mp3'),
  MusicChannel('Long Note Three', 'focus - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Long%20Note%20Three.mp3'),
  MusicChannel('Long Note Four', 'focus - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Long%20Note%20Four.mp3'),
  MusicChannel('Healing', 'focus - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Healing.mp3'),
  MusicChannel('Music for Manatees', 'focus - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Music%20for%20Manatees.mp3'),
  MusicChannel('Peace of Mind', 'focus - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Peace%20of%20Mind.mp3'),
  MusicChannel('Meditation Impromptu 01', 'focus - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Meditation%20Impromptu%2001.mp3'),
  MusicChannel('Satiate', 'focus - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Satiate.mp3'),
  MusicChannel('Deep Haze', 'focus - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Deep%20Haze.mp3'),
  MusicChannel('Blue Feather', 'focus - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Blue%20Feather.mp3'),
  MusicChannel('Immersed', 'focus - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Immersed.mp3'),
  MusicChannel('Quasi Motion', 'focus - Kevin MacLeod',
      'https://incompetech.com/music/royalty-free/mp3-royaltyfree/Quasi%20Motion.mp3'),
];

// ---------- Living light: animated emblem, dust, glow, entrances ----------

class ShieldEmblem extends StatefulWidget {
  final double size;
  final bool rays;
  const ShieldEmblem({super.key, this.size = 120, this.rays = true});
  @override
  State<ShieldEmblem> createState() => _ShieldEmblemState();
}

class _ShieldEmblemState extends State<ShieldEmblem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 18))
        ..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => CustomPaint(
        size: Size.square(widget.size),
        painter: _EmblemPainter(_c.value, rays: widget.rays),
      ),
    );
  }
}

class _EmblemPainter extends CustomPainter {
  final double t;
  final bool rays;
  _EmblemPainter(this.t, {this.rays = true});

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;
    final pulse = 0.5 + 0.5 * math.sin(t * math.pi * 2 * 4);

    final halo = Paint()
      ..shader = RadialGradient(colors: [
        kGold.withOpacity(0.26 + 0.16 * pulse),
        kGold.withOpacity(0.0),
      ]).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r, halo);

    if (rays) {
      final rayPaint = Paint()..color = kGold.withOpacity(0.32);
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(t * math.pi * 2);
      for (var i = 0; i < 12; i++) {
        canvas.save();
        canvas.rotate(i * math.pi / 6);
        final w = r * 0.045;
        final path = Path()
          ..moveTo(-w, -r * 0.54)
          ..lineTo(w, -r * 0.54)
          ..lineTo(0, -r * 0.98)
          ..close();
        canvas.drawPath(path, rayPaint);
        canvas.restore();
      }
      canvas.restore();
    }

    final sw = size.width * 0.56;
    final sh = size.height * 0.68;
    final left = c.dx - sw / 2;
    final top = c.dy - sh / 2;
    final shield = Path()
      ..moveTo(c.dx, top)
      ..lineTo(left + sw, top + sh * 0.10)
      ..quadraticBezierTo(left + sw, top + sh * 0.55, c.dx, top + sh)
      ..quadraticBezierTo(left, top + sh * 0.55, left, top + sh * 0.10)
      ..close();
    final fill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [const Color(0xFF1B2230), kInk],
      ).createShader(Rect.fromLTWH(left, top, sw, sh));
    canvas.drawPath(shield, fill);
    canvas.drawPath(
        shield,
        Paint()
          ..color = kGold
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.4, size.width * 0.016));

    final sunC = Offset(c.dx, c.dy - sh * 0.06);
    final sunR = sw * (0.16 + 0.02 * pulse);
    final sunGlow = Paint()
      ..shader = RadialGradient(colors: [
        kGold.withOpacity(0.7),
        kGold.withOpacity(0.0),
      ]).createShader(Rect.fromCircle(center: sunC, radius: sunR * 2.6));
    canvas.drawCircle(sunC, sunR * 2.6, sunGlow);
    final sun = Paint()
      ..shader = RadialGradient(colors: [
        const Color(0xFFFFE9B0),
        kGold,
      ]).createShader(Rect.fromCircle(center: sunC, radius: sunR));
    canvas.drawCircle(sunC, sunR, sun);

    for (var i = 0; i < 14; i++) {
      final seed = i * 37.7;
      final px = (math.sin(seed) * 0.5 + 0.5) * size.width;
      final py = (math.cos(seed * 1.3) * 0.5 + 0.5) * size.height;
      final tw = 0.5 + 0.5 * math.sin(t * math.pi * 2 * 2 + i * 1.7);
      canvas.drawCircle(Offset(px, py), 1 + 1.3 * tw,
          Paint()..color = kGold.withOpacity(0.10 + 0.38 * tw));
    }
  }

  @override
  bool shouldRepaint(_EmblemPainter old) => old.t != t;
}

class DustField extends StatefulWidget {
  const DustField({super.key});
  @override
  State<DustField> createState() => _DustFieldState();
}

class _DustFieldState extends State<DustField>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 24))
        ..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) => CustomPaint(
          size: Size.infinite,
          painter: _DustPainter(_c.value),
        ),
      ),
    );
  }
}

class _DustPainter extends CustomPainter {
  final double t;
  _DustPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    for (var i = 0; i < 26; i++) {
      final speed = 0.5 + (i % 5) * 0.22;
      final fx = math.sin(i * 91.7) * 0.5 + 0.5;
      final fy = 1.0 - ((t * speed + i * 0.173) % 1.0);
      final sway = math.sin(t * 6.283 * speed + i * 2.1) * 14;
      final x = fx * size.width + sway;
      final y = fy * size.height;
      final tw = 0.5 + 0.5 * math.sin(t * 6.283 * 3 + i * 1.3);
      canvas.drawCircle(Offset(x, y), 0.8 + 1.4 * tw,
          Paint()..color = kGold.withOpacity(0.05 + 0.10 * tw));
    }
  }

  @override
  bool shouldRepaint(_DustPainter old) => old.t != t;
}

class GlowButton extends StatefulWidget {
  final Widget child;
  const GlowButton({super.key, required this.child});
  @override
  State<GlowButton> createState() => _GlowButtonState();
}

class _GlowButtonState extends State<GlowButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1700))
    ..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: kGold.withOpacity(0.16 + 0.30 * _c.value),
              blurRadius: 14 + 20 * _c.value,
              spreadRadius: 0.5 + 1.5 * _c.value,
            ),
          ],
        ),
        child: child,
      ),
      child: widget.child,
    );
  }
}

class FadeIn extends StatefulWidget {
  final Widget child;
  final int delayMs;
  const FadeIn({super.key, required this.child, this.delayMs = 0});
  @override
  State<FadeIn> createState() => _FadeInState();
}

class _FadeInState extends State<FadeIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 480));
  @override
  void initState() {
    super.initState();
    if (widget.delayMs == 0) {
      _c.forward();
    } else {
      Future.delayed(Duration(milliseconds: widget.delayMs), () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final anim = CurvedAnimation(parent: _c, curve: Curves.easeOut);
    return FadeTransition(
      opacity: anim,
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 0.05), end: Offset.zero)
            .animate(anim),
        child: widget.child,
      ),
    );
  }
}

class ShieldApp extends StatelessWidget {
  const ShieldApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Shield of Light',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: kInk,
        colorScheme: const ColorScheme.dark(
          primary: kGold,
          surface: kPanel,
          onSurface: kCream,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: kInk,
          foregroundColor: kCream,
          elevation: 0,
        ),
        useMaterial3: true,
      ),
      home: const HomeShell(),
    );
  }
}

// ---------- Data ----------

class Check {
  final int number;
  final String claim, verdict, confidenceLabel, checkedDate, restatement,
      counterEvidence, caveats;
  final int confidencePct;
  final List<Map<String, String>> evidence;
  final List<Map<String, String>> sources;
  Check.fromJson(Map<String, dynamic> j)
      : number = j['number'],
        claim = j['claim'],
        verdict = j['verdict'],
        confidenceLabel = j['confidenceLabel'],
        confidencePct = j['confidencePct'],
        checkedDate = j['checkedDate'],
        restatement = j['restatement'],
        counterEvidence = j['counterEvidence'],
        caveats = j['caveats'],
        evidence = (j['evidence'] as List)
            .map((e) =>
                {'angle': e['angle'] as String, 'text': e['text'] as String})
            .toList(),
        sources = (j['sources'] as List)
            .map((e) =>
                {'label': e['label'] as String, 'url': e['url'] as String})
            .toList();
  String get haystack => [
        claim,
        verdict,
        restatement,
        counterEvidence,
        caveats,
        ...evidence.map((e) => '${e['angle']} ${e['text']}'),
        ...sources.map((e) => e['label']!),
      ].join(' ').toLowerCase();
}

class FiledRequest {
  final String claim;
  final String filedAt;
  FiledRequest(this.claim, this.filedAt);
  Map<String, dynamic> toJson() => {'claim': claim, 'filedAt': filedAt};
  static FiledRequest fromJson(Map<String, dynamic> j) =>
      FiledRequest(j['claim'], j['filedAt']);
}

// ---------- Shell ----------

class BaitSummary {
  final int id;
  final String headline;
  final String source;
  final String date;
  final String verdict;
  final String comment;
  BaitSummary(this.id, this.headline, this.source, this.date, this.verdict,
      this.comment);
  factory BaitSummary.fromJson(Map<String, dynamic> j) => BaitSummary(
      j['id'] as int,
      j['headline'] as String,
      j['source'] as String,
      (j['date'] ?? '') as String,
      j['verdict'] as String,
      j['comment'] as String);
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  List<Check> _checks = [];
  List<FiledRequest> _requests = [];
  List<BaitSummary> _summaries = [];
  String? _sharedText;
  String? _sharedLink;
  StreamSubscription? _shareSub;
  final AudioPlayer _player = AudioPlayer();
  bool _musicOn = true;
  int _channelIdx = -1;
  String _channelName = '';
  String _channelMood = '';

  @override
  void initState() {
    super.initState();
    _loadChecks();
    _loadSummaries();
    _loadRequests();
    _initSharing();
    _initMusic();
    _restoreOverlay();
    FlutterOverlayWindow.overlayListener.listen((event) async {
      if (event == 'overlay_off') {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('overlay_on', false);
      }
    });
  }

  Future<void> _loadChecks() async {
    final raw = await rootBundle.loadString('assets/checks.json');
    final list = (jsonDecode(raw) as List)
        .map((j) => Check.fromJson(j as Map<String, dynamic>))
        .toList();
    if (mounted) setState(() => _checks = list);
  }

  Future<void> _loadSummaries() async {
    final raw = await rootBundle.loadString('assets/summaries.json');
    final list = (jsonDecode(raw) as List)
        .map((j) => BaitSummary.fromJson(j as Map<String, dynamic>))
        .toList();
    if (mounted) setState(() => _summaries = list);
  }

  Future<void> _loadRequests() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList('my_requests') ?? [];
    if (mounted) {
      setState(() => _requests =
          raw.map((s) => FiledRequest.fromJson(jsonDecode(s))).toList());
    }
  }

  Future<void> _saveRequests() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
        'my_requests', _requests.map((r) => jsonEncode(r.toJson())).toList());
  }

  Future<void> _initMusic() async {
    _player.onPlayerComplete.listen((_) {
      if (_musicOn) _playRandom(announce: false);
    });
    final prefs = await SharedPreferences.getInstance();
    final on = prefs.getBool('music_on') ?? true;
    if (mounted) setState(() => _musicOn = on);
    if (on) _playRandom(announce: false);
  }

  Future<void> _playRandom({bool announce = true}) async {
    var i = math.Random().nextInt(kMusicChannels.length);
    if (kMusicChannels.length > 1) {
      while (i == _channelIdx) {
        i = math.Random().nextInt(kMusicChannels.length);
      }
    }
    _channelIdx = i;
    try {
      await _player.stop();
      await _player.play(UrlSource(kMusicChannels[i].url));
      await _player.setVolume(0.45);
    } catch (_) {
      _channelIdx = (i + 1) % kMusicChannels.length;
      try {
        await _player.play(UrlSource(kMusicChannels[_channelIdx].url));
        await _player.setVolume(0.45);
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _channelName = kMusicChannels[_channelIdx].name;
        _channelMood = kMusicChannels[_channelIdx].mood;
      });
      if (announce) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Now playing: $_channelName - $_channelMood')));
      }
    }
  }

  Future<void> _toggleMusic() async {
    final prefs = await SharedPreferences.getInstance();
    if (_musicOn) {
      await _player.stop();
      if (mounted) setState(() => _musicOn = false);
      await prefs.setBool('music_on', false);
    } else {
      if (mounted) setState(() => _musicOn = true);
      await prefs.setBool('music_on', true);
      _playRandom();
    }
  }

  Future<void> _restoreOverlay() async {
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool('overlay_on') ?? false)) return;
    if (!await FlutterOverlayWindow.isPermissionGranted()) return;
    if (await FlutterOverlayWindow.isActive()) return;
    if (mounted) await showShieldOverlay(context);
  }

  void _initSharing() {
    ReceiveSharingIntent.instance.getInitialMedia().then((files) async {
      if (files.isEmpty) return;
      final f = files.first;
      if (f.type == SharedMediaType.image) {
        final text = await _ocrFile(File(f.path));
        _openClaim(prefill: text);
      } else if (f.path.trim().startsWith('http')) {
        _openBait(prefill: f.path.trim());
      } else {
        _openClaim(prefill: f.path);
      }
      ReceiveSharingIntent.instance.reset();
    });
    _shareSub =
        ReceiveSharingIntent.instance.getMediaStream().listen((files) async {
      if (files.isEmpty) return;
      final f = files.first;
      if (f.type == SharedMediaType.image) {
        final text = await _ocrFile(File(f.path));
        _openClaim(prefill: text);
      } else if (f.path.trim().startsWith('http')) {
        _openBait(prefill: f.path.trim());
      } else {
        _openClaim(prefill: f.path);
      }
    });
  }

  Future<String> _ocrFile(File image) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final result = await recognizer.processImage(InputImage.fromFile(image));
      return result.text.trim();
    } catch (_) {
      return '';
    } finally {
      recognizer.close();
    }
  }

  void _openBait({String prefill = ''}) {
    setState(() {
      _tab = 3;
      if (prefill.isNotEmpty) _sharedLink = prefill;
    });
  }

  void _openClaim({String prefill = ''}) {
    setState(() {
      _tab = 1;
      if (prefill.isNotEmpty) _sharedText = prefill;
    });
  }

  Future<void> _fileRequest(String claim) async {
    if (_musicOn) _playRandom();
    setState(() => _requests.insert(0,
        FiledRequest(claim, DateTime.now().toIso8601String().substring(0, 10))));
    await _saveRequests();
  }

  @override
  void dispose() {
    _shareSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      LibraryPage(checks: _checks),
      ClaimPage(
        prefill: _sharedText,
        onPrefillConsumed: () => _sharedText = null,
        onFiled: _fileRequest,
      ),
      RequestsPage(requests: _requests),
      ClickbaitPage(
        summaries: _summaries,
        prefill: _sharedLink,
        onPrefillConsumed: () => _sharedLink = null,
        onFiled: () {
          if (_musicOn) _playRandom();
        },
      ),
      const SupportPage(),
    ];
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            icon: Icon(_musicOn ? Icons.music_note : Icons.music_off,
                color: _musicOn ? kGold : kMuted),
            tooltip: _musicOn
                ? 'Music on - tap to stop'
                : 'Music off - tap to play',
            onPressed: _toggleMusic,
          ),
        ],
        bottom: _musicOn && _channelName.isNotEmpty
            ? PreferredSize(
                preferredSize: const Size.fromHeight(20),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('Now playing: $_channelName - $_channelMood',
                      style: const TextStyle(color: kMuted, fontSize: 11)),
                ),
              )
            : null,
        title: const Row(children: [
          ShieldEmblem(size: 30, rays: false),
          SizedBox(width: 8),
          Text('Shield of Light',
              style: TextStyle(color: kCream, fontWeight: FontWeight.w600)),
        ]),
      ),
      body: Stack(children: [
        const Positioned.fill(child: DustField()),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 320),
          child: KeyedSubtree(key: ValueKey<int>(_tab), child: pages[_tab]),
        ),
      ]),
      bottomNavigationBar: NavigationBar(
        backgroundColor: kPanel,
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.menu_book), label: 'Library'),
          NavigationDestination(
              icon: Icon(Icons.fact_check), label: 'Hold to light'),
          NavigationDestination(
              icon: Icon(Icons.list_alt), label: 'Illuminated'),
          NavigationDestination(icon: Icon(Icons.search), label: 'Clickbait'),
          NavigationDestination(
              icon: Icon(Icons.volunteer_activism), label: 'Support'),
        ],
      ),
    );
  }
}

// ---------- Library ----------

class LibraryPage extends StatefulWidget {
  final List<Check> checks;
  const LibraryPage({super.key, required this.checks});
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final shown = widget.checks
        .where((c) => _q.isEmpty || c.haystack.contains(_q.toLowerCase()))
        .toList();
    return Column(children: [
      const SizedBox(height: 10),
      const ShieldEmblem(size: 118),
      const SizedBox(height: 2),
      const Text('Every claim, held to the light.',
          style: TextStyle(color: kMuted, fontStyle: FontStyle.italic)),
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          onChanged: (v) => setState(() => _q = v),
          decoration: InputDecoration(
            hintText: 'Search the record…',
            prefixIcon: const Icon(Icons.search, color: kGold),
            filled: true,
            fillColor: kPanel,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none),
          ),
        ),
      ),
      Expanded(
        child: shown.isEmpty
            ? const Center(
                child: Text('No checks match your search.',
                    style: TextStyle(color: kMuted)))
            : ListView.builder(
                itemCount: shown.length,
                itemBuilder: (_, i) => FadeIn(
                    delayMs: i * 70, child: _CheckCard(check: shown[i])),
              ),
      ),
    ]);
  }
}

Color verdictColor(String v) {
  switch (v) {
    case 'TRUE':
    case 'MOSTLY TRUE':
      return const Color(0xFF7FB069);
    case 'MIXED':
      return const Color(0xFFD9A441);
    case 'FALSE':
      return const Color(0xFFC1666B);
    case 'MOSTLY FALSE':
      return const Color(0xFFD08C60);
    default:
      return kMuted;
  }
}

class _CheckCard extends StatelessWidget {
  final Check check;
  const _CheckCard({required this.check});
  @override
  Widget build(BuildContext context) {
    return Card(
      color: kPanel,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: InkWell(
        onTap: () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => CheckDetailPage(check: check))),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('Check #${check.number.toString().padLeft(3, '0')}',
                  style: const TextStyle(color: kMuted, fontSize: 12)),
              const Spacer(),
              Text(check.checkedDate,
                  style: const TextStyle(color: kMuted, fontSize: 12)),
            ]),
            const SizedBox(height: 6),
            Text(check.claim,
                style: const TextStyle(
                    color: kCream, fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Row(children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: verdictColor(check.verdict).withOpacity(0.18),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(check.verdict,
                    style: TextStyle(
                        color: verdictColor(check.verdict),
                        fontWeight: FontWeight.bold,
                        fontSize: 13)),
              ),
              const SizedBox(width: 10),
              Text('${check.confidenceLabel} · ${check.confidencePct}%',
                  style: const TextStyle(color: kMuted, fontSize: 13)),
            ]),
          ]),
        ),
      ),
    );
  }
}

class CheckDetailPage extends StatelessWidget {
  final Check check;
  const CheckDetailPage({super.key, required this.check});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar:
          AppBar(title: Text('Check #${check.number.toString().padLeft(3, '0')}')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(check.claim,
            style: const TextStyle(
                color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: verdictColor(check.verdict).withOpacity(0.18),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(check.verdict,
                style: TextStyle(
                    color: verdictColor(check.verdict),
                    fontWeight: FontWeight.bold)),
          ),
          const SizedBox(width: 10),
          Text('Confidence: ${check.confidenceLabel} (${check.confidencePct}%)',
              style: const TextStyle(color: kMuted)),
        ]),
        const SizedBox(height: 16),
        const _H('Precisely stated'),
        Text(check.restatement, style: const TextStyle(color: kCream)),
        const SizedBox(height: 16),
        const _H('Evidence — five angles'),
        ...check.evidence.map((e) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e['angle']!,
                        style: const TextStyle(
                            color: kGold, fontWeight: FontWeight.w600)),
                    Text(e['text']!, style: const TextStyle(color: kCream)),
                  ]),
            )),
        const _H('Strongest evidence against this verdict'),
        Text(check.counterEvidence, style: const TextStyle(color: kCream)),
        const SizedBox(height: 16),
        const _H('Caveats'),
        Text(check.caveats, style: const TextStyle(color: kCream)),
        const SizedBox(height: 16),
        const _H('Sources'),
        ...check.sources.map((s) => InkWell(
              onTap: () => launchUrl(Uri.parse(s['url']!),
                  mode: LaunchMode.externalApplication),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(s['label']!,
                    style: const TextStyle(
                        color: kGold, decoration: TextDecoration.underline)),
              ),
            )),
      ]),
    );
  }
}

class _H extends StatelessWidget {
  final String text;
  const _H(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text,
            style: const TextStyle(
                color: kGold, fontSize: 15, fontWeight: FontWeight.bold)),
      );
}

// ---------- Hold it to the light ----------

class ClaimPage extends StatefulWidget {
  final String? prefill;
  final VoidCallback onPrefillConsumed;
  final Future<void> Function(String) onFiled;
  const ClaimPage(
      {super.key,
      required this.prefill,
      required this.onPrefillConsumed,
      required this.onFiled});
  @override
  State<ClaimPage> createState() => _ClaimPageState();
}

class _ClaimPageState extends State<ClaimPage> {
  final _controller = TextEditingController();
  final _emailController = TextEditingController();
  bool _notify = true;
  bool _ocrBusy = false;
  bool _sending = false;

  @override
  void didUpdateWidget(ClaimPage old) {
    super.didUpdateWidget(old);
    if (widget.prefill != null && widget.prefill!.isNotEmpty) {
      _controller.text = widget.prefill!;
      widget.onPrefillConsumed();
    }
  }

  Future<void> _pickScreenshot() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    setState(() => _ocrBusy = true);
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final result =
          await recognizer.processImage(InputImage.fromFile(File(picked.path)));
      if (result.text.trim().isNotEmpty) {
        _controller.text = result.text.trim();
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('No text found in that image. Try typing the claim.')));
      }
    } finally {
      recognizer.close();
      if (mounted) setState(() => _ocrBusy = false);
    }
  }

  Future<void> _submit() async {
    final claim = _controller.text.trim();
    if (claim.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter or share a claim first.')));
      return;
    }
    setState(() => _sending = true);
    final email = _notify ? _emailController.text.trim() : '';
    final ok = await postToIntake('claim', claim, email);
    if (ok) {
      await widget.onFiled(claim);
      _controller.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Held to the light — the Shield has it now. No email needed.')));
      }
    } else {
      final subject =
          Uri.encodeComponent('Shield of Light — hold this to the light');
      final body = Uri.encodeComponent(
          'Claim:\n$claim\n\nNotify me when the verdict is ready: ${_notify ? 'yes' : 'no'}\n(Sent from the Shield of Light Android app)');
      final uri = Uri.parse('mailto:$kNodeEmail?subject=$subject&body=$body');
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
        await widget.onFiled(claim);
        _controller.clear();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'The direct route is unreachable, so your mail app is the backup — press send there.')));
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('No mail app found. Send it to $kNodeEmail instead.')));
      }
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Hold it to the light',
          style: TextStyle(
              color: kCream, fontSize: 22, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text(
          'However it arrives — typed, pasted, shared from another app, or read from a screenshot. No account. The full five-angle check takes minutes to hours; early signals are not a verdict.',
          style: TextStyle(color: kMuted)),
      const SizedBox(height: 16),
      TextField(
        controller: _controller,
        maxLines: 6,
        decoration: InputDecoration(
          hintText: 'Paste the claim, the post, or the link…',
          filled: true,
          fillColor: kPanel,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none),
        ),
      ),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: _ocrBusy ? null : _pickScreenshot,
        icon: _ocrBusy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.image_search, color: kGold),
        label: const Text('Read a screenshot (text stays on your phone)',
            style: TextStyle(color: kCream)),
      ),
      SwitchListTile(
        value: _notify,
        onChanged: (v) => setState(() => _notify = v),
        title: const Text('Notify me when the verdict is ready',
            style: TextStyle(color: kCream)),
        subtitle: const Text(
            'The verdict is emailed to the address below when it is ready.',
            style: TextStyle(color: kMuted)),
        activeColor: kGold,
        contentPadding: EdgeInsets.zero,
      ),
      if (_notify)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: TextField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            style: const TextStyle(color: kCream),
            decoration: InputDecoration(
              hintText: 'Your email for the verdict (optional)',
              hintStyle: const TextStyle(color: kMuted),
              filled: true,
              fillColor: kPanel,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none),
            ),
          ),
        ),
      const SizedBox(height: 8),
      GlowButton(
        child: FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: kGold,
              foregroundColor: kInk,
              padding: const EdgeInsets.symmetric(vertical: 14)),
          onPressed: _submit,
          child: const Text('Hold it to the light',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        ),
      ),
    ]);
  }
}

// ---------- Illuminated ----------

class RequestsPage extends StatefulWidget {
  final List<FiledRequest> requests;
  const RequestsPage({super.key, required this.requests});
  @override
  State<RequestsPage> createState() => _RequestsPageState();
}

class _RequestsPageState extends State<RequestsPage> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final shown = widget.requests
        .where(
            (r) => _q.isEmpty || r.claim.toLowerCase().contains(_q.toLowerCase()))
        .toList();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          onChanged: (v) => setState(() => _q = v),
          decoration: InputDecoration(
            hintText: 'Search the illuminated…',
            prefixIcon: const Icon(Icons.search, color: kGold),
            filled: true,
            fillColor: kPanel,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none),
          ),
        ),
      ),
      Expanded(
        child: shown.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                      'Nothing here yet. What you hold to the light is kept on this device; once illuminated, the verdict arrives by email and joins the public library.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: kMuted)),
                ),
              )
            : ListView.builder(
                itemCount: shown.length,
                itemBuilder: (_, i) => Card(
                  color: kPanel,
                  margin:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: ListTile(
                    title:
                        Text(shown[i].claim, style: const TextStyle(color: kCream)),
                    subtitle: Text('Held to the light ${shown[i].filedAt} · awaiting its verdict',
                        style: const TextStyle(color: kMuted)),
                  ),
                ),
              ),
      ),
    ]);
  }
}


// ---------- Clickbait Summary ----------

class ClickbaitPage extends StatefulWidget {
  final List<BaitSummary> summaries;
  final String? prefill;
  final VoidCallback onPrefillConsumed;
  final VoidCallback? onFiled;
  const ClickbaitPage(
      {super.key,
      required this.summaries,
      required this.prefill,
      required this.onPrefillConsumed,
      this.onFiled});
  @override
  State<ClickbaitPage> createState() => _ClickbaitPageState();
}

class _ClickbaitPageState extends State<ClickbaitPage> {
  final _controller = TextEditingController();
  final _emailController = TextEditingController();
  bool _sending = false;

  @override
  void didUpdateWidget(ClickbaitPage old) {
    super.didUpdateWidget(old);
    if (widget.prefill != null && widget.prefill!.isNotEmpty) {
      _controller.text = widget.prefill!;
      widget.onPrefillConsumed();
    }
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null && data!.text!.trim().isNotEmpty) {
      setState(() => _controller.text = data.text!.trim());
    }
  }

  Future<void> _submit() async {
    final link = _controller.text.trim();
    if (link.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Paste a link first.')));
      return;
    }
    setState(() => _sending = true);
    final ok =
        await postToIntake('clickbait', link, _emailController.text.trim());
    if (ok) {
      widget.onFiled?.call();
      _controller.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'The Shield has it — the summary will be emailed to you when it is ready.')));
      }
    } else {
      final subject =
          Uri.encodeComponent('Shield of Light — clickbait summary');
      final body = Uri.encodeComponent(
          'Link:\n$link\n\n(Sent from the Shield of Light Android app)');
      final uri = Uri.parse('mailto:$kNodeEmail?subject=$subject&body=$body');
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
        widget.onFiled?.call();
        _controller.clear();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'The direct route is unreachable, so your mail app is the backup — press send there.')));
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text('No mail app found. Send the link to $kNodeEmail instead.')));
      }
    }
    if (mounted) setState(() => _sending = false);
  }

  Color _verdictColor(String v) {
    switch (v) {
      case 'DELIVERS':
        return const Color(0xFF7FB069);
      case 'EMPTY':
        return const Color(0xFFC1666B);
      case 'REAL, BUT INFLATED':
        return const Color(0xFFD9A441);
      default:
        return kMuted;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Clickbait Summary 🔍',
          style: TextStyle(
              color: kCream, fontSize: 22, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text(
          'Paste the link everyone is teasing. The Shield reads it for you, pulls out the answer the headline is hiding, and writes a short summary you can copy-paste — so nobody has to waste the click.',
          style: TextStyle(color: kMuted)),
      const SizedBox(height: 14),
      TextField(
        controller: _controller,
        style: const TextStyle(color: kCream),
        decoration: InputDecoration(
          hintText: 'Paste the clickbait link…',
          hintStyle: const TextStyle(color: kMuted),
          filled: true,
          fillColor: kPanel,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none),
          suffixIcon: IconButton(
            icon: const Icon(Icons.content_paste, color: kGold),
            tooltip: 'Paste',
            onPressed: _paste,
          ),
        ),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _emailController,
        keyboardType: TextInputType.emailAddress,
        style: const TextStyle(color: kCream),
        decoration: InputDecoration(
          hintText: 'Your email for the summary (optional)',
          hintStyle: const TextStyle(color: kMuted),
          filled: true,
          fillColor: kPanel,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none),
        ),
      ),
      const SizedBox(height: 12),
      GlowButton(
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: kGold),
          onPressed: _sending ? null : _submit,
          icon: const Icon(Icons.search, color: Colors.black),
          label: const Text('Summarise the bait',
              style: TextStyle(color: Colors.black)),
        ),
      ),
      const SizedBox(height: 6),
      const Text(
          'The summary is emailed back to you when it is ready, and joins the public shelf below.',
          style: TextStyle(color: kMuted, fontSize: 12)),
      const SizedBox(height: 24),
      const Text('Bait, summarised',
          style: TextStyle(
              color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      ...widget.summaries.map((b) => Card(
            color: kPanel,
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(b.headline,
                        style: const TextStyle(
                            color: kCream, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(
                        b.date.isEmpty ? b.source : '${b.source} · ${b.date}',
                        style:
                            const TextStyle(color: kMuted, fontSize: 12)),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                          color: _verdictColor(b.verdict).withOpacity(0.2),
                          borderRadius: BorderRadius.circular(6)),
                      child: Text('🔍 ${b.verdict}',
                          style: TextStyle(
                              color: _verdictColor(b.verdict),
                              fontSize: 12,
                              fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 8),
                    Text(b.comment,
                        style: const TextStyle(color: kCream, height: 1.4)),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(
                              ClipboardData(text: b.comment));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text('Summary copied.')));
                          }
                        },
                        icon: const Icon(Icons.copy, color: kGold, size: 18),
                        label: const Text('Copy',
                            style: TextStyle(color: kGold)),
                      ),
                    ),
                  ]),
            ),
          )),
    ]);
  }
}

// ---------- Hovering icons: shield + magnifier over other apps ----------

Future<void> showShieldOverlay(BuildContext context) async {
  final dpr = MediaQuery.of(context).devicePixelRatio;
  await FlutterOverlayWindow.showOverlay(
    width: (64 * dpr).round(),
    height: (158 * dpr).round(),
    alignment: OverlayAlignment.centerRight,
    flag: OverlayFlag.defaultFlag,
    overlayTitle: 'Shield of Light',
    overlayContent: 'Hovering icons are on',
    enableDrag: true,
    positionGravity: PositionGravity.auto,
  );
}

@pragma('vm:entry-point')
void overlayMain() {
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark()
        .copyWith(scaffoldBackgroundColor: Colors.transparent),
    home: const OverlayWidget(),
  ));
}

class OverlayWidget extends StatefulWidget {
  const OverlayWidget({super.key});
  @override
  State<OverlayWidget> createState() => _OverlayWidgetState();
}

class _OverlayWidgetState extends State<OverlayWidget> {
  String _mode = 'bubbles'; // bubbles | claim | bait | done
  final _controller = TextEditingController();
  bool _sending = false;
  String _note = '';

  double get _dpr => MediaQuery.of(context).devicePixelRatio;

  Future<void> _expand(String mode) async {
    setState(() => _mode = mode);
    await FlutterOverlayWindow.updateFlag(OverlayFlag.focusPointer);
    await FlutterOverlayWindow.resizeOverlay(
        (330 * _dpr).round(), (300 * _dpr).round(), true);
  }

  Future<void> _collapse() async {
    _controller.clear();
    setState(() {
      _mode = 'bubbles';
      _note = '';
    });
    await FlutterOverlayWindow.updateFlag(OverlayFlag.defaultFlag);
    await FlutterOverlayWindow.resizeOverlay(
        (64 * _dpr).round(), (158 * _dpr).round(), true);
  }

  Future<void> _close() async {
    await FlutterOverlayWindow.shareData('overlay_off');
    await FlutterOverlayWindow.closeOverlay();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null && data!.text!.trim().isNotEmpty) {
      _controller.text = data.text!.trim();
    }
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _note = 'Type or paste something first.');
      return;
    }
    setState(() {
      _sending = true;
      _note = '';
    });
    final ok = await postToIntake(
        _mode == 'claim' ? 'claim' : 'clickbait', text, '');
    if (!mounted) return;
    if (ok) {
      setState(() {
        _sending = false;
        _mode = 'done';
      });
      await Future.delayed(const Duration(seconds: 2));
      if (mounted) _collapse();
    } else {
      setState(() {
        _sending = false;
        _note = 'Could not reach the Shield. Open the app to file it.';
      });
    }
  }

  Widget _bubble(IconData icon, Color bg, Color fg, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: bg,
          shape: BoxShape.circle,
          border: Border.all(color: kGold, width: 1.5),
          boxShadow: [
            BoxShadow(
                color: kGold.withOpacity(0.45),
                blurRadius: 12,
                spreadRadius: 1),
          ],
        ),
        child: Icon(icon, color: fg, size: 28),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_mode == 'bubbles') {
      return Material(
        type: MaterialType.transparency,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _bubble(Icons.shield, kGold, kInk, () => _expand('claim')),
          const SizedBox(height: 10),
          _bubble(Icons.search, kPanel, kGold, () => _expand('bait')),
          const SizedBox(height: 2),
          IconButton(
            icon: const Icon(Icons.close, color: kMuted, size: 18),
            onPressed: _close,
            tooltip: 'Hide the hovering icons',
          ),
        ]),
      );
    }
    final isClaim = _mode == 'claim';
    return Material(
      type: MaterialType.transparency,
      child: Container(
        margin: const EdgeInsets.all(6),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: kPanel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kGold.withOpacity(0.55)),
        ),
        child: _mode == 'done'
            ? const Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.check_circle, color: kGold, size: 40),
                SizedBox(height: 8),
                Text('Held to the light. The Shield has it now.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: kCream)),
              ])
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Icon(isClaim ? Icons.shield : Icons.search,
                        color: kGold, size: 18),
                    const SizedBox(width: 6),
                    Text(isClaim ? 'Hold it to the light' : 'Clickbait Summary',
                        style: const TextStyle(
                            color: kCream, fontWeight: FontWeight.bold)),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close, color: kMuted, size: 18),
                      onPressed: _collapse,
                    ),
                  ]),
                  TextField(
                    controller: _controller,
                    maxLines: isClaim ? 4 : 2,
                    style: const TextStyle(color: kCream),
                    decoration: InputDecoration(
                      hintText: isClaim
                          ? 'Paste the claim, the post, or the link...'
                          : 'Paste the clickbait link...',
                      hintStyle: const TextStyle(color: kMuted),
                    ),
                  ),
                  if (!isClaim)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: _paste,
                        icon: const Icon(Icons.content_paste,
                            color: kGold, size: 16),
                        label: const Text('Paste',
                            style: TextStyle(color: kGold)),
                      ),
                    ),
                  if (_note.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(_note,
                          style:
                              const TextStyle(color: kMuted, fontSize: 12)),
                    ),
                  const SizedBox(height: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: kGold, foregroundColor: kInk),
                    onPressed: _sending ? null : _submit,
                    child: Text(_sending
                        ? 'Sending...'
                        : (isClaim
                            ? 'Hold it to the light'
                            : 'Summarise the bait')),
                  ),
                ],
              ),
      ),
    );
  }
}

class OverlayToggle extends StatefulWidget {
  const OverlayToggle({super.key});
  @override
  State<OverlayToggle> createState() => _OverlayToggleState();
}

class _OverlayToggleState extends State<OverlayToggle> {
  bool _on = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  Future<void> _sync() async {
    final active = await FlutterOverlayWindow.isActive();
    if (mounted) setState(() => _on = active);
  }

  Future<void> _set(bool v) async {
    setState(() => _busy = true);
    final prefs = await SharedPreferences.getInstance();
    if (v) {
      var granted = await FlutterOverlayWindow.isPermissionGranted();
      if (!granted) {
        await FlutterOverlayWindow.requestPermission();
        granted = await FlutterOverlayWindow.isPermissionGranted();
      }
      if (granted && mounted) {
        await showShieldOverlay(context);
        await prefs.setBool('overlay_on', true);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Overlay permission was not granted.')));
      }
    } else {
      await FlutterOverlayWindow.closeOverlay();
      await prefs.setBool('overlay_on', false);
    }
    await _sync();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      value: _on,
      onChanged: _busy ? null : _set,
      title: const Text('Hovering icons',
          style: TextStyle(color: kCream)),
      subtitle: const Text(
          'A shield and a magnifier that float over other apps. Tap the shield to hold a claim to the light, the magnifier to summarise a link - without leaving the app you are in. Drag them anywhere; the small x hides them. Needs Android\u2019s \u201cdisplay over other apps\u201d permission.',
          style: TextStyle(color: kMuted)),
      activeColor: kGold,
      contentPadding: EdgeInsets.zero,
    );
  }
}

// ---------- Support ----------

class SupportPage extends StatelessWidget {
  const SupportPage({super.key});
  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Contact the Shield',
          style: TextStyle(
              color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text(
          'Feedback, corrections, and questions. Corrections sent here feed the public corrections record.',
          style: TextStyle(color: kMuted)),
      const SizedBox(height: 8),
      InkWell(
        onTap: () => launchUrl(Uri.parse('mailto:$kNodeEmail')),
        child: const Text(kNodeEmail,
            style: TextStyle(
                color: kGold,
                fontSize: 16,
                decoration: TextDecoration.underline)),
      ),
      const SizedBox(height: 28),
      const Text('Hovering icons',
          style: TextStyle(
              color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const OverlayToggle(),
      const SizedBox(height: 28),
      const Text('Music credits',
          style: TextStyle(
              color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text(
          'The background music is by Kevin MacLeod (incompetech.com), licensed under Creative Commons: By Attribution 4.0 (creativecommons.org/licenses/by/4.0). Twenty-nine tracks rotate at random; a new one is dealt on every request you file.',
          style: TextStyle(color: kMuted)),
      const SizedBox(height: 28),
      const Text('Support the Shield',
          style: TextStyle(
              color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text(
          'Shield of Light is free, with no ads and no token. It runs on donations, applied transparently in this strict order:',
          style: TextStyle(color: kMuted)),
      const SizedBox(height: 10),
      const _Priority('1',
          'Keep the Shield running — one year of compute in advance for this task and other social initiatives, plus app store fees and app maintenance.'),
      const _Priority('2', 'A college fund for the founder\u2019s daughter.'),
      const _Priority('3', 'An emergency family fund.'),
      const SizedBox(height: 14),
      const Text('BTC donation address',
          style: TextStyle(color: kGold, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: kPanel, borderRadius: BorderRadius.circular(10)),
        child: const SelectableText(kBtcAddress,
            style: TextStyle(color: kCream, fontFamily: 'monospace')),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () async {
          await Clipboard.setData(const ClipboardData(text: kBtcAddress));
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Donation address copied.')));
          }
        },
        icon: const Icon(Icons.copy, color: kGold),
        label: const Text('Copy address', style: TextStyle(color: kCream)),
      ),
      const SizedBox(height: 16),
      const Text(
          'Donations go to a dedicated BlueWallet wallet held in self-custody by the founder and monitored view-only, with a public transparency ledger.',
          style: TextStyle(color: kMuted, fontSize: 13)),
      const SizedBox(height: 28),
      const Text('Support the compute',
          style: TextStyle(
              color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text(
          'Shield of Light runs on Muse. If you are joining Muse, use the founder\u2019s referral code when you sign up \u2014 the credit it earns goes to the compute that keeps the Shield running (priority 1 above), at no extra cost to you.',
          style: TextStyle(color: kMuted)),
      const SizedBox(height: 10),
      const Text('Muse referral code',
          style: TextStyle(color: kGold, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: kPanel, borderRadius: BorderRadius.circular(10)),
        child: const SelectableText(kReferralCode,
            style: TextStyle(
                color: kCream, fontFamily: 'monospace', fontSize: 18)),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () async {
          await Clipboard.setData(const ClipboardData(text: kReferralCode));
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Referral code copied.')));
          }
        },
        icon: const Icon(Icons.copy, color: kGold),
        label: const Text('Copy code', style: TextStyle(color: kCream)),
      ),
    ]);
  }
}

class _Priority extends StatelessWidget {
  final String n, text;
  const _Priority(this.n, this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(
              radius: 11,
              backgroundColor: kGold,
              child: Text(n,
                  style: const TextStyle(
                      color: kInk, fontSize: 12, fontWeight: FontWeight.bold))),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(color: kCream))),
        ]),
      );
}
