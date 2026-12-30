import 'dart:async';
import 'dart:math' as math;
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:clipboard_bridge/clipboard_bridge.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';

const kInk = Color(0xFF0B0E13);
const kPanel = Color(0xFF141922);
const kGold = Color(0xFFD9A441);
const kCream = Color(0xFFF3EAD3);
const kMuted = Color(0xFF9AA3AF);
const kNodeEmail = 'shieldoflight@muse.ai';
const kIntakeUrl = 'https://intake.shieldoflight.net/submit';
const kLibraryUrl = 'https://shieldoflight.net/library.json';
const kLibraryIndexUrl = 'https://shieldoflight.net/library/index.json';
const kLibraryClaimBase = 'https://shieldoflight.net/library/claim/';
// The app version, read from the installed package itself
// (PackageManager versionName, via the shield/appinfo channel) so the
// Support line and the X-App-Version header can never lag the build
// again — the .52 build displayed 0.9.51 because this was a hand-kept
// constant. The fallback is only for a channel failure; keep it at the
// staging version when bumping pubspec.yaml.
String kAppVersion = '0.9.55';
const _appInfoChannel = MethodChannel('shield/appinfo');
Future<void> loadAppVersion() async {
  try {
    final v = await _appInfoChannel.invokeMethod<String>('getVersionName');
    if (v != null && v.isNotEmpty) kAppVersion = v;
  } catch (_) {}
}
const kAppKey = 'sk-app-fbb38022232cc6af1452b267';

// Returns (status, serverError): 200 = filed; 0 = network failure (the
// device is offline or the Shield is unreachable); anything else = the
// Shield refused it, with its message when it sent one.
Future<(int, String?, String?)> postIntakeStatus(
    String kind, String text, String email) async {
  try {
    final resp = await http
        .post(
          Uri.parse(kIntakeUrl),
          headers: {
            'Content-Type': 'application/json',
            'X-App-Key': kAppKey,
            // Version gate (Tam, 2026-12-17): the endpoint can refuse
            // filings from app versions too old to trust (e.g. v0.9.1,
            // whose Your requests could never show a verdict).
            'X-App-Version': kAppVersion,
          },
          body: jsonEncode({'kind': kind, 'text': text, 'email': email}),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode == 200) {
      // The filing id (2026-12-21): every row keeps it so it
      // can ask after its outcome — see _pollScreenshotOutcomes.
      try {
        final j = jsonDecode(resp.body) as Map<String, dynamic>;
        final id = (j['id'] ?? '').toString();
        return (200, null, id.isEmpty ? null : id);
      } catch (_) {
        return (200, null, null);
      }
    }
    try {
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      final err = (j['error'] ?? '').toString();
      return (resp.statusCode, err.isEmpty ? null : err, null);
    } catch (_) {
      return (resp.statusCode, null, null);
    }
  } catch (_) {
    return (0, null, null);
  }
}

Future<bool> postToIntake(String kind, String text, String email) async =>
    (await postIntakeStatus(kind, text, email)).$1 == 200;

// Screenshot filing (v0.9.29): the image itself goes to the node,
// which reads the claim out of it \u2014 the server-side sibling of the
// on-device OCR button on the filing page. Returns (status,
// serverError) like postIntakeStatus. The payload is base64 kept
// under ~1.5 MB by the picker's downscale options at the call site.
Future<(int, String?, String?)> postScreenshotStatus(
    String imageB64, String email) async {
  try {
    final resp = await http
        .post(
          Uri.parse(kIntakeUrl),
          headers: {
            'Content-Type': 'application/json',
            'X-App-Key': kAppKey,
            'X-App-Version': kAppVersion,
          },
          body: jsonEncode(
              {'kind': 'screenshot', 'image': imageB64, 'email': email}),
        )
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode == 200) {
      // The filing id (2026-12-20): the row keeps it so it can
      // ask after its outcome — see _pollScreenshotOutcomes.
      try {
        final j = jsonDecode(resp.body) as Map<String, dynamic>;
        final id = (j['id'] ?? '').toString();
        return (200, null, id.isEmpty ? null : id);
      } catch (_) {
        return (200, null, null);
      }
    }
    try {
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      final err = (j['error'] ?? '').toString();
      return (resp.statusCode, err.isEmpty ? null : err, null);
    } catch (_) {
      return (resp.statusCode, null, null);
    }
  } catch (_) {
    return (0, null, null);
  }
}

// "Watch this" (Tam, 2026-12-17): follow one check for refresh/correction
// updates — the notify registry, joined from the library rather than by
// filing. Returns (status, error message?) like postIntakeStatus.
Future<(int, String?)> postWatchStatus(
    int checkNumber, String email, String action) async {
  try {
    final resp = await http
        .post(
          Uri.parse(kIntakeUrl),
          headers: {
            'Content-Type': 'application/json',
            'X-App-Key': kAppKey,
            'X-App-Version': kAppVersion,
          },
          body: jsonEncode({
            'kind': 'watch',
            'action': action,
            'checkNumber': checkNumber,
            'email': email,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode == 200) return (200, null);
    try {
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      final err = (j['error'] ?? '').toString();
      return (resp.statusCode, err.isEmpty ? null : err);
    } catch (_) {
      return (resp.statusCode, null);
    }
  } catch (_) {
    return (0, null);
  }
}

// Report this claim/summary (Tam, 2026-12-22): policy reporting only,
// the app twin of the web report button. Structured reasons; there is
// deliberately no disagreement reason — that road is Challenge this
// verdict, with evidence. A report changes nothing by itself.
// Returns (status, error, alreadyReported).
Future<(int, String?, bool)> postReportStatus(
    String recordType, int number, String reason) async {
  try {
    final resp = await http
        .post(
          Uri.parse('https://intake.shieldoflight.net/report'),
          headers: {
            'Content-Type': 'application/json',
            'X-App-Key': kAppKey,
            'X-App-Version': kAppVersion,
          },
          body: jsonEncode(
              {'recordType': recordType, 'number': number, 'reason': reason}),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode == 200) {
      var already = false;
      try {
        final j = jsonDecode(resp.body) as Map<String, dynamic>;
        already = j['already'] == true;
      } catch (_) {}
      return (200, null, already);
    }
    try {
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      final err = (j['error'] ?? '').toString();
      return (resp.statusCode, err.isEmpty ? null : err, false);
    } catch (_) {
      return (resp.statusCode, null, false);
    }
  } catch (_) {
    return (0, null, false);
  }
}

const kReportReasons = <(String, String)>[
  ('unmasked-abuse', 'Contains unmasked abuse or a slur'),
  ('targets-private-person', 'Targets a private person'),
  ('personal-info', 'Personal information exposed'),
  ('spam-manipulation', 'Spam or manipulation'),
  ('legal', 'Legal concern'),
];

// The quiet report affordance, identical on claims and summaries.
class ReportRecordButton extends StatelessWidget {
  final String recordType; // 'claim' | 'summary'
  final int number;
  const ReportRecordButton(
      {super.key, required this.recordType, required this.number});
  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => _showReportSheet(context),
        icon: const Icon(Icons.flag_outlined, color: kMuted, size: 18),
        label: Text(
            recordType == 'claim' ? 'Report this claim' : 'Report this summary',
            style: const TextStyle(color: kMuted)),
      ),
    );
  }

  void _showReportSheet(BuildContext context) {
    String? selected;
    var sending = false;
    String? message;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: kPanel,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  recordType == 'claim'
                      ? 'Report this claim'
                      : 'Report this summary',
                  style: const TextStyle(
                      color: kCream,
                      fontSize: 17,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text(
                  'Reports are reviewed against our policy rules only \u2014 abuse, privacy, spam, legal concerns. A report never changes a verdict by itself. To dispute a verdict, use Challenge this verdict, with evidence.',
                  style: TextStyle(color: kMuted)),
              const SizedBox(height: 8),
              for (final r in kReportReasons)
                RadioListTile<String>(
                  value: r.$1,
                  groupValue: selected,
                  onChanged: sending
                      ? null
                      : (v) => setSheetState(() => selected = v),
                  title: Text(r.$2, style: const TextStyle(color: kCream)),
                  activeColor: kGold,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                ),
              if (message != null) ...[
                const SizedBox(height: 8),
                Text(message!, style: const TextStyle(color: kGold)),
              ],
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: sending
                    ? null
                    : () async {
                        if (selected == null) {
                          setSheetState(
                              () => message = 'Pick a reason first.');
                          return;
                        }
                        setSheetState(() {
                          sending = true;
                          message = 'Sending your report\u2026';
                        });
                        final (status, err, already) =
                            await postReportStatus(
                                recordType, number, selected!);
                        if (!sheetContext.mounted) return;
                        setSheetState(() {
                          sending = false;
                          message = status == 200
                              ? (already
                                  ? 'Already received from you \u2713 \u2014 one report per record is enough; it will be reviewed against our policy rules.'
                                  : 'Received \u2713 \u2014 reports are reviewed against our policy rules; they never change a verdict by themselves. To dispute a verdict, use Challenge this verdict, with evidence.')
                              : (err ??
                                  'That did not reach the Shield \u2014 please try again in a moment.');
                        });
                      },
                child: const Text('Send report',
                    style: TextStyle(color: kGold)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


// Challenge this verdict (Tam, 2026-12-22; promoted 2026-12-23 to
// replace the File-a-correction button — same room, this is the door
// that stays): the disagreement road on every claim and summary,
// beside the report button — the app twin of the web challenge button.
// Disagreement must bring evidence (text and/or a link); an email for
// the outcome is optional. Reviewed on evidence alone.
// Returns (status, error, alreadyChallenged).
Future<(int, String?, bool)> postChallengeStatus(String recordType, int number,
    String evidence, String link, String email) async {
  try {
    final resp = await http
        .post(
          Uri.parse('https://intake.shieldoflight.net/challenge'),
          headers: {
            'Content-Type': 'application/json',
            'X-App-Key': kAppKey,
            'X-App-Version': kAppVersion,
          },
          body: jsonEncode({
            'recordType': recordType,
            'number': number,
            'evidence': evidence,
            'link': link,
            'email': email,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode == 200) {
      var already = false;
      try {
        final j = jsonDecode(resp.body) as Map<String, dynamic>;
        already = j['already'] == true;
      } catch (_) {}
      return (200, null, already);
    }
    try {
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      final err = (j['error'] ?? '').toString();
      return (resp.statusCode, err.isEmpty ? null : err, false);
    } catch (_) {
      return (resp.statusCode, null, false);
    }
  } catch (_) {
    return (0, null, false);
  }
}

// The challenge affordance, identical on claims and summaries: gold
// everywhere; on the claim detail page (prominent) it wears the
// gold-outlined button the old File-a-correction door had.
class ChallengeVerdictButton extends StatelessWidget {
  final String recordType; // 'claim' | 'summary'
  final int number;
  final bool prominent;
  const ChallengeVerdictButton(
      {super.key,
      required this.recordType,
      required this.number,
      this.prominent = false});
  @override
  Widget build(BuildContext context) {
    if (prominent) {
      return Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: () => _showChallengeSheet(context),
          icon: const Icon(Icons.balance_outlined, color: kGold, size: 18),
          label: const Text('Challenge this verdict',
              style: TextStyle(color: kCream)),
          style:
              OutlinedButton.styleFrom(side: const BorderSide(color: kGold)),
        ),
      );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => _showChallengeSheet(context),
        icon: const Icon(Icons.balance_outlined, color: kGold, size: 18),
        label: const Text('Challenge this verdict',
            style: TextStyle(color: kGold)),
      ),
    );
  }

  void _showChallengeSheet(BuildContext context) {
    final evidenceCtrl = TextEditingController();
    final linkCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    var sending = false;
    String? message;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: kPanel,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
              20, 16, 20, 28 + MediaQuery.of(sheetContext).viewInsets.bottom),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Challenge this verdict',
                    style: TextStyle(
                        color: kCream,
                        fontSize: 17,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text(
                    'Disagreement is welcome here \u2014 but it must bring evidence. Tell us what evidence contradicts this verdict: a source, a link, or the fact we got wrong and how you know. Opinion alone will not move a verdict; evidence can.',
                    style: TextStyle(color: kMuted)),
                const SizedBox(height: 12),
                TextField(
                  controller: evidenceCtrl,
                  maxLines: 4,
                  style: const TextStyle(color: kCream),
                  decoration: const InputDecoration(
                    labelText: 'What evidence contradicts this verdict?',
                    labelStyle: TextStyle(color: kMuted),
                  ),
                ),
                TextField(
                  controller: linkCtrl,
                  keyboardType: TextInputType.url,
                  style: const TextStyle(color: kCream),
                  decoration: const InputDecoration(
                    labelText: 'Link to the evidence (optional)',
                    labelStyle: TextStyle(color: kMuted),
                  ),
                ),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  style: const TextStyle(color: kCream),
                  decoration: const InputDecoration(
                    labelText: 'Email for the outcome (optional)',
                    labelStyle: TextStyle(color: kMuted),
                  ),
                ),
                if (message != null) ...[
                  const SizedBox(height: 8),
                  Text(message!, style: const TextStyle(color: kGold)),
                ],
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: sending
                      ? null
                      : () async {
                          final evidence = evidenceCtrl.text.trim();
                          final link = linkCtrl.text.trim();
                          final email = emailCtrl.text.trim();
                          if (evidence.isEmpty && link.isEmpty) {
                            setSheetState(() => message =
                                'Disagreement must bring evidence \u2014 say what contradicts this verdict, or link to it.');
                            return;
                          }
                          setSheetState(() {
                            sending = true;
                            message = 'Sending your challenge\u2026';
                          });
                          final (status, err, already) =
                              await postChallengeStatus(
                                  recordType, number, evidence, link, email);
                          if (!sheetContext.mounted) return;
                          setSheetState(() {
                            sending = false;
                            message = status == 200
                                ? (already
                                    ? 'Already received from you \u2713 \u2014 one challenge per record is enough; it will be reviewed on its evidence.'
                                    : 'Received \u2713 \u2014 your challenge will be reviewed on its evidence alone, never on volume. The verdict will either stand, be corrected on the record, or be refreshed under a new number. Nothing is ever edited silently.')
                                : (err ??
                                    'That did not reach the Shield \u2014 please try again in a moment.');
                          });
                        },
                  child: const Text('Send challenge',
                      style: TextStyle(color: kGold)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Prior-check instant answers (2026-12-20, .37 \u2014 the app twin of
// the web panel): a claim filing that sends priorChoice asks the
// intake to hold the filing when it strongly matches a check that
// already exists \u2014 ours, or another fact-checker's \u2014 and to
// say so in the response. Returns (status, serverError, decodedBody).
Future<(int, String?, Map<String, dynamic>?)> postClaimPriorStatus(
    String text, String email) async {
  try {
    final resp = await http
        .post(
          Uri.parse(kIntakeUrl),
          headers: {
            'Content-Type': 'application/json',
            'X-App-Key': kAppKey,
            'X-App-Version': kAppVersion,
          },
          body: jsonEncode({
            'kind': 'claim',
            'text': text,
            'email': email,
            'priorChoice': true
          }),
        )
        .timeout(const Duration(seconds: 15));
    Map<String, dynamic>? j;
    try {
      j = jsonDecode(resp.body) as Map<String, dynamic>;
    } catch (_) {}
    if (resp.statusCode == 200) return (200, null, j);
    final err = (j?['error'] ?? '').toString();
    return (resp.statusCode, err.isEmpty ? null : err, j);
  } catch (_) {
    return (0, null, null);
  }
}

// The filer's answer to an instant-answer match: record (publish the
// prior check as a record), full (run a full Shield check anyway), or
// none (let the held filing go). The filing id is the capability.
// Returns 'ok', 'recheck_too_soon' (the 24h rule refused a full
// check), or 'error'. The refusal is a policy answer, not a
// failure, and the filing page words it differently (2026-12-20).
Future<String> postPriorDecide(String id, String choice) async {
  try {
    final resp = await http
        .post(
          Uri.parse('https://intake.shieldoflight.net/prior-decide'),
          headers: {
            'Content-Type': 'application/json',
            'X-App-Key': kAppKey,
            'X-App-Version': kAppVersion,
          },
          body: jsonEncode({'id': id, 'choice': choice}),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode == 200) return 'ok';
    if (resp.statusCode == 429) {
      try {
        final j = jsonDecode(resp.body);
        if (j is Map && j['code'] == 'recheck_too_soon') {
          return 'recheck_too_soon';
        }
      } catch (_) {}
    }
    return 'error';
  } catch (_) {
    return 'error';
  }
}

// The instant-answer sheet: the matched verdict, credited to whoever
// made it, and the filer's three choices \u2014 the same words as the
// web. Not dismissible: the filing is held until a choice is made.
Future<String?> showPriorMatchSheet(
    BuildContext context, Map<String, dynamic> pm) {
  final own = pm['kind'] == 'own';
  final rating = (pm['rating'] ?? '').toString();
  final String headline;
  if (own) {
    final n = (pm['number'] as num?)?.toInt() ?? 0;
    headline =
        'The Shield has already checked this claim \u2014 Claim #${n.toString().padLeft(3, '0')}: $rating.';
  } else {
    final source = (pm['source'] ?? 'Another fact-checker').toString();
    final date = (pm['date'] ?? '').toString();
    headline =
        'This claim was already checked by $source \u2014 their verdict: $rating${date.isEmpty ? '' : ' ($date)'}.';
  }
  final title = (pm['title'] ?? '').toString();
  final url = (pm['url'] ?? '').toString();
  return showModalBottomSheet<String>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: kPanel,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(headline,
                  style: const TextStyle(
                      color: kCream,
                      fontSize: 16,
                      fontWeight: FontWeight.w600)),
              if (!own && title.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Their summary: \u201C$title\u201D',
                    style: const TextStyle(color: kMuted)),
              ],
              if (url.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => launchUrl(Uri.parse(url),
                        mode: LaunchMode.externalApplication),
                    child: Text(own ? 'See the check' : 'Read their check',
                        style: const TextStyle(
                            color: kGold,
                            decoration: TextDecoration.underline)),
                  ),
                ),
              const SizedBox(height: 10),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: kGold),
                onPressed: () => Navigator.of(ctx).pop('none'),
                child: const Text('That\u2019s all I needed',
                    style:
                        TextStyle(color: kInk, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 8),
              // The record choice exists only for an outside
              // check not yet in the library (2026-12-20, .40):
              // when the match is the Shield's own record there
              // is nothing to add, so the sheet offers the exit
              // and the re-check only.
              if (!own)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: kGold)),
                  onPressed: () => Navigator.of(ctx).pop('record'),
                  child: const Text('Add to the record as is',
                      style: TextStyle(color: kGold)),
                ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: kMuted)),
                onPressed: () => Navigator.of(ctx).pop('full'),
                child: const Text('Run a full Shield check',
                    style: TextStyle(color: kMuted)),
              ),
            ]),
      ),
    ),
  );
}

// The offline outbox: a filing that cannot reach the Shield waits on the
// device and is sent when the connection returns (Tam approved
// 2026-12-15). Entries are {kind, text, email, label} where label is the
// text the filing carries in the Your requests list.
Future<void> queueOutbox(
    String kind, String text, String email, String label) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  final raw = prefs.getStringList('outbox') ?? [];
  raw.add(jsonEncode(
      {'kind': kind, 'text': text, 'email': email, 'label': label}));
  await prefs.setStringList('outbox', raw);
}
// Filing screen shared by every surface (mirrors the intake endpoint's
// own validation): test filings and random garbage are shown an error and
// never filed. A bare link is always valid; short real claims pass.
// A bare link to something that is not a webpage is not a claim
// (Tam's ruling, 2026-12-20) — the on-device mirror of the intake
// endpoint's screen, so the refusal lands before the network.
// Judged on the URL's shape alone, exactly like the server.
final _nonWebpageExt = RegExp(
    r'\.(apk|aab|zip|tar|tgz|gz|bz2|xz|7z|rar|exe|msi|dmg|pkg|deb|rpm|bin|iso|img|jar|pdf|mp3|wav|ogg|m4a|mp4|mov|avi|mkv|webm|png|jpe?g|gif|webp|svg|avif|bmp|ico|doc|docx|xls|xlsx|ppt|pptx|csv)$',
    caseSensitive: false);
bool _nonWebpageLink(String t) =>
    _nonWebpageExt.hasMatch(t.split(RegExp(r'[?#]'))[0]);
const _nonWebpageRefusal =
    "That's a link to a file, not a webpage, so it wasn't filed. The Shield checks claims \u2014 paste the claim itself, or a link to a page that states it.";
const _baitNonWebpageRefusal =
    "That's a link to a file, not a webpage, so it wasn't filed. The bait summary reads the page itself \u2014 paste a link to the webpage.";

String? filingProblem(String text, String kind) {
  final t = text.trim();
  if (kind == 'clickbait') {
    final isLink = RegExp(r'^https?://\S+$', caseSensitive: false).hasMatch(t) ||
        RegExp(r'^\S+\.\S{2,}(/\S*)?$').hasMatch(t);
    if (!isLink) {
      return "Paste a link for the clickbait summary \u2014 free text can't be summarised as bait.";
    }
    if (_nonWebpageLink(t)) return _baitNonWebpageRefusal;
    return null;
  }
  if (RegExp(r'^https?://\S+$', caseSensitive: false).hasMatch(t)) {
    if (_nonWebpageLink(t)) return _nonWebpageRefusal;
    return null;
  }
  const testPhrases = {
    'test', 'testing', 'just testing', 'this is a test', 'this is just a test',
    'a test', 'test test', 'test claim', 'testing testing', 'ceci est un test',
    'esto es una prueba', 'es solo una prueba', 'dies ist ein test',
    'nur ein test', 'isto e um teste', 'isto \u00e9 um teste',
    'questo \u00e8 un test', 'dit is een test', 'to jest test',
  };
  final norm = t
      .toLowerCase()
      .replaceAll(RegExp(r'[!?.,;:\u00a1\u00bf]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final words = norm.split(' ').where((w) => w.isNotEmpty).toList();
  if (testPhrases.contains(norm) ||
      (RegExp(r'^(this is )?(a |just )?(test|testing)\b').hasMatch(norm) &&
          words.length <= 5)) {
    return "That reads as a test, so it wasn't filed. Paste the actual claim, exactly as you saw it, or a link to it.";
  }
  if (words.isEmpty) return 'Nothing to check \u2014 paste a claim or a link first.';
  const mash = ['asdf', 'qwer', 'zxcv', '1234', 'aaaa', 'qqqq', 'hjkl', 'fdsa'];
  bool garb(String x) =>
      mash.any((k) => x.contains(k)) ||
      (x.length >= 4 && !RegExp(r'[aeiouy\u00e0-\u00ff]', caseSensitive: false).hasMatch(x)) ||
      x.split('').toSet().length <= 2;
  const garbageMsg =
      "That looks like random text rather than a claim, so it wasn't filed. Paste the actual claim, exactly as you saw it, or a link to it.";
  if (words.length == 1 && garb(words[0])) return garbageMsg;
  if (words.length >= 2 && words.toSet().length == 1) return garbageMsg;
  if (words.length <= 3) {
    final content = words.where((x) => x.length >= 3).toList();
    if (content.isNotEmpty && content.every(garb)) return garbageMsg;
  }
  if (RegExp(r'^\S+\.\S{2,}(/\S*)?$').hasMatch(t)) {
    if (_nonWebpageLink(t)) return _nonWebpageRefusal;
    return null;
  }
  const incompleteMsg =
      "That isn't a checkable claim yet, so it wasn't filed. A single word, an unfinished sentence, or a claim missing key details \u2014 who, about what, or when \u2014 leaves nothing that can be true or false. Paste the whole claim exactly as you saw it, or a link to it, and the Shield will check it.";
  if (words.length == 1) return incompleteMsg;
  const trailing = {
    'the', 'a', 'an', 'that', 'because', 'and', 'but', 'or', 'to', 'of',
    'with', 'for', 'said', 'says', 'will', 'would', 'is', 'are', 'was',
    'were', 'has', 'have', 'than', 'then', 'when', 'if'
  };
  if (trailing.contains(words.last) ||
      t.endsWith('...') ||
      t.endsWith('\u2026')) {
    return incompleteMsg;
  }
  return null;
}

// Ask the Shield to re-check a claim (at most once per check per 24h,
// enforced by the endpoint). Returns (ok, message to show the user).
Future<(int, String)> postRefresh(int checkNumber, String claim,
    {required String email}) async {
  try {
    final resp = await http
        .post(
          Uri.parse(kIntakeUrl),
          headers: {
            'Content-Type': 'application/json',
            'X-App-Key': kAppKey,
            'X-App-Version': kAppVersion,
          },
          body: jsonEncode({
            'kind': 'refresh',
            'checkNumber': checkNumber,
            'text': claim,
            'email': email,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode == 200) {
      return (
        200,
        email.isNotEmpty
            ? 'Refresh requested \u2014 the refreshed verdict will be added as a new record; the original stays. It will be emailed to you when ready.'
            : 'Refresh requested \u2014 the refreshed verdict will be added as a new record; the original stays.'
      );
    }
    try {
      final j = jsonDecode(resp.body) as Map<String, dynamic>;
      final err = (j['error'] ?? 'The Shield could not take that request.').toString();
      return (resp.statusCode, err);
    } catch (_) {
      return (resp.statusCode, 'The Shield could not take that request.');
    }
  } catch (_) {
    return (0, 'Could not reach the Shield.');
  }
}

// Version gate (v0.9.29): when the intake answers 426, this app
// version has been retired by the node. Filings get a friendly
// explanation and a path to the update instead of the generic
// failure message. The dialog serves the main app; the overlay
// panels, whose only message surface is their note line, show the
// short note instead.
const kVersionRetiredNote =
    'This version of the Shield has been retired \u2014 please update to the latest version from shieldoflight.net to keep filing.';

Future<void> showVersionRetiredDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: kPanel,
      title: const Text('This version has been retired',
          style: TextStyle(color: kCream, fontSize: 17)),
      content: const Text(
          'This version of the Shield of Light has been retired, so it can no longer file. Please update to the latest version to keep filing \u2014 it is available from shieldoflight.net.',
          style: TextStyle(color: kCream)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Not now', style: TextStyle(color: kMuted)),
        ),
        TextButton(
          onPressed: () {
            Navigator.of(dialogContext).pop();
            launchUrl(Uri.parse('https://shieldoflight.net'),
                mode: LaunchMode.externalApplication);
          },
          child:
              const Text('Get the update', style: TextStyle(color: kGold)),
        ),
      ],
    ),
  );
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
];
// Montreal time (America/Toronto), daylight saving respected
// — Tam's convention (2026-12-19): every surface shows
// Montreal time with its true abbreviation. No timezone
// package: the offset follows the legislated rule — EDT
// (UTC-4) from the second Sunday of March, 07:00 UTC, to the
// first Sunday of November, 06:00 UTC; EST (UTC-5) otherwise.
bool _montrealIsDst(DateTime utc) {
  DateTime nthSunday(int year, int month, int nth) {
    final first = DateTime.utc(year, month, 1);
    final untilSunday = (7 - first.weekday) % 7;
    return first.add(Duration(days: untilSunday + 7 * (nth - 1)));
  }

  final start = nthSunday(utc.year, 3, 2).add(const Duration(hours: 7));
  final end = nthSunday(utc.year, 11, 1).add(const Duration(hours: 6));
  return !utc.isBefore(start) && utc.isBefore(end);
}

String fmtCheckedAt(String iso) {
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return '';
  final utc = parsed.toUtc();
  final dst = _montrealIsDst(utc);
  final d = utc.add(Duration(hours: dst ? -4 : -5));
  var h = d.hour % 12;
  if (h == 0) h = 12;
  final ap = d.hour < 12 ? 'AM' : 'PM';
  final mm = d.minute.toString().padLeft(2, '0');
  return '${_months[d.month - 1]} ${d.day}, ${d.year} \u00b7 $h:$mm $ap ${dst ? 'EDT' : 'EST'}';
}

// The notify email a user leaves once is remembered on-device, so the
// hovering icons can file in one tap and still get the verdict back.
Future<void> rememberNotifyEmail(String email) async {
  if (email.trim().isEmpty) return;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('notify_email', email.trim());
}

bool looksLikeEmail(String e) =>
    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e);

Future<String> savedNotifyEmail() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  return prefs.getString('notify_email') ?? '';
}

// Record a filing in the on-device Your requests list. Used by the overlay
// engine, which cannot reach the main app's in-memory list.
Future<void> recordFiledRequest(String label,
    {bool queued = false, String? fid}) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  var raw = prefs.getStringList('my_requests') ?? [];
  if (raw.isEmpty) {
    raw = prefs.getStringList('my_requests_backup') ?? [];
  }
  raw.insert(
      0,
      jsonEncode(FiledRequest(
              label, DateTime.now().toIso8601String().substring(0, 10),
              queued: queued, fid: fid)
          .toJson()));
  await prefs.setStringList('my_requests', raw);
  if (raw.isNotEmpty) {
    await prefs.setStringList('my_requests_backup', raw);
  }
}

// Record a re-check request in Your requests (Tam, 2026-12-17): asking
// to hold a check up again is a request like any other, so it is kept
// on this device and closes its loop when the refreshed check lands.
// One open entry per target check is enough.
Future<void> recordRefreshRequest(String claim, int targetNumber) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  var raw = prefs.getStringList('my_requests') ?? [];
  if (raw.isEmpty) {
    raw = prefs.getStringList('my_requests_backup') ?? [];
  }
  final already = raw.any((e) {
    try {
      final j = jsonDecode(e) as Map<String, dynamic>;
      return j['refreshOf'] == targetNumber && j['checkNumber'] == null;
    } catch (_) {
      return false;
    }
  });
  if (already) return;
  raw.insert(
      0,
      jsonEncode(FiledRequest(
              claim, DateTime.now().toIso8601String().substring(0, 10),
              refreshOf: targetNumber)
          .toJson()));
  await prefs.setStringList('my_requests', raw);
  if (raw.isNotEmpty) {
    await prefs.setStringList('my_requests_backup', raw);
  }
}


Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadAppVersion();
  runApp(const ShieldApp());
}

// ---------- The filing panel as a real app screen ----------
// PanelActivity (a translucent FlutterActivity) runs this entrypoint.
// As a genuine foreground activity it may read the clipboard directly,
// holds real input focus, and gets a normal keyboard - everything the
// overlay window is denied on modern Android.

@pragma('vm:entry-point')
void panelMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadAppVersion();
  var mode = 'claim';
  try {
    mode = await ClipboardBridge.panelMode();
  } catch (_) {}
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
        'panel_opened_ts', DateTime.now().millisecondsSinceEpoch);
  } catch (_) {}
  runApp(PanelApp(mode: mode));
}

class PanelApp extends StatelessWidget {
  final String mode;
  const PanelApp({super.key, required this.mode});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.transparent,
        colorScheme: const ColorScheme.dark(
            primary: kGold, surface: kPanel, onSurface: kCream),
      ),
      builder: (context, child) =>
          _StaleKeyboardInsetGuard(child: child ?? const SizedBox.shrink()),
      home: PanelCard(mode: mode),
    );
  }
}

class PanelCard extends StatefulWidget {
  final String mode;
  const PanelCard({super.key, required this.mode});
  @override
  State<PanelCard> createState() => _PanelCardState();
}

class _PanelCardState extends State<PanelCard> {
  final _controller = TextEditingController();
  String _note = '';
  bool _sending = false;
  bool _done = false;

  bool get isClaim => widget.mode == 'claim';

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    // A real activity in the foreground may read the clipboard - but
    // only once its window actually holds focus, which lands a beat
    // after the first frame (the bridge's onResume read was too early
    // on Samsung). Wait for the frame, then read; retry once.
    for (final wait in [250, 600]) {
      await Future.delayed(Duration(milliseconds: wait));
      if (!mounted || _controller.text.trim().isNotEmpty) return;
      try {
        final data = await Clipboard.getData(Clipboard.kTextPlain);
        final clip = (data?.text ?? '').trim();
        if (clip.isNotEmpty && mounted) {
          setState(() => _controller.text = clip);
          return;
        }
      } catch (_) {}
    }
  }

  void _close() => SystemNavigator.pop();

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _note = 'Type or paste something first.');
      return;
    }
    final kind = isClaim ? 'claim' : 'clickbait';
    final problem = filingProblem(text, kind);
    if (problem != null) {
      setState(() => _note = problem);
      return;
    }
    setState(() {
      _sending = true;
      _note = '';
    });
    // The hovering panel files without an email (Tam,
    // 2026-12-20): the verdict surfaces in the app's Your
    // requests, never in an inbox.
    final (status, serverError, filingId) =
        await postIntakeStatus(kind, text, '');
    if (!mounted) return;
    final label =
        kind == 'claim' ? text : '\u{1F50D} Clickbait summary: $text';
    if (status == 200) {
      await recordFiledRequest(label, fid: filingId);
      setState(() {
        _sending = false;
        _done = true;
      });
      await Future.delayed(const Duration(milliseconds: 900));
      if (mounted) _close();
    } else if (status == 0) {
      await queueOutbox(kind, text, '', label);
      await recordFiledRequest(label, queued: true);
      setState(() {
        _sending = false;
        _done = true;
      });
      await Future.delayed(const Duration(milliseconds: 900));
      if (mounted) _close();
    } else if (status == 426) {
      setState(() {
        _sending = false;
        _note = kVersionRetiredNote;
      });
    } else {
      setState(() {
        _sending = false;
        _note =
            serverError ?? 'The Shield could not take that claim just now.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GestureDetector(
        onTap: _close,
        child: Container(
          color: kInk.withValues(alpha: 0.55),
          alignment: Alignment.center,
          child: GestureDetector(
            onTap: () {}, // taps on the card itself must not close it
            child: Container(
              width: 330,
              margin: const EdgeInsets.symmetric(horizontal: 20),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: kPanel,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: kGold.withValues(alpha: 0.5)),
                boxShadow: const [
                  BoxShadow(
                      color: Colors.black87,
                      blurRadius: 24,
                      offset: Offset(0, 10))
                ],
              ),
              child: _done
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 26),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Image.asset(
                            isClaim
                                ? 'assets/icons/nav_shield.png'
                                : 'assets/icons/nav_magnifier.png',
                            width: 54,
                            height: 54),
                        const SizedBox(height: 10),
                        Text(
                            isClaim
                                ? 'Held to the light \u2713'
                                : 'Bait received \u2713',
                            style: const TextStyle(
                                color: kCream,
                                fontSize: 16,
                                fontWeight: FontWeight.bold)),
                      ]),
                    )
                  : Column(mainAxisSize: MainAxisSize.min, children: [
                      Row(children: [
                        Image.asset(
                            isClaim
                                ? 'assets/icons/nav_shield.png'
                                : 'assets/icons/nav_magnifier.png',
                            width: 24,
                            height: 24),
                        const SizedBox(width: 7),
                        Text(
                            isClaim
                                ? 'Into the light'
                                : 'Clickbait Summary',
                            style: const TextStyle(
                                color: kCream, fontWeight: FontWeight.bold)),
                        const Spacer(),
                        Semantics(
                          button: true,
                          label: 'Close',
                          child: GestureDetector(
                            onTap: _close,
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Icon(Icons.close,
                                  color: kMuted, size: 18),
                            ),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _controller,
                        autofocus: true,
                        maxLines: isClaim ? 4 : 3,
                        style:
                            const TextStyle(color: kCream, fontSize: 14),
                        decoration: InputDecoration(
                          isDense: true,
                          contentPadding:
                              const EdgeInsets.symmetric(vertical: 6),
                          hintText: isClaim
                              ? 'Paste the claim, the post, or the link...'
                              : 'Paste the clickbait link...',
                          hintStyle: const TextStyle(color: kMuted),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton.icon(
                            onPressed: () => _controller.clear(),
                            icon: const Icon(Icons.clear,
                                color: kMuted, size: 15),
                            label: const Text('Clear',
                                style:
                                    TextStyle(color: kMuted, fontSize: 12)),
                          ),
                        ],
                      ),
                      SizedBox(
                        height: 16,
                        child: _note.isEmpty
                            ? null
                            : Text(_note,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: kGold, fontSize: 11)),
                      ),
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _close,
                            child: const Text('Cancel',
                                style: TextStyle(color: kMuted)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: _sending ? null : _submit,
                            style: FilledButton.styleFrom(
                                backgroundColor: kGold,
                                foregroundColor: Colors.black),
                            child: Text(
                                _sending
                                    ? 'Sending...'
                                    : (isClaim
                                        ? 'Hold it to the light'
                                        : 'Spoil the bait'),
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ]),
                    ]),
            ),
          ),
        ),
      ),
    );
  }
}


// ---------- Ambient music: free endless streams, shuffled per request ----------

class MusicChannel {
  final String name, mood, url;
  // Two channels also ship inside the app (Tam, 2026-12-17), so the
  // music plays with no network at all; [asset] is the audioplayers
  // AssetSource path for those, null for the streamed rest.
  final String? asset;
  // Beat for the emblem's pulse. Every channel declares the same
  // 100 BPM heartbeat for now; measured per-track values drop in here.
  final double bpm;
  const MusicChannel(this.name, this.mood, this.url,
      {this.asset, this.bpm = 100});
}

const kMusicChannels = [
  MusicChannel('Night Cave', 'mystery - Kevin MacLeod',
      'https://shieldoflight.net/music/Night%20Cave.mp3',
      asset: 'music/night-cave.mp3', bpm: 102),
  MusicChannel('Crypto', 'mystery - Kevin MacLeod',
      'https://shieldoflight.net/music/Crypto.mp3', bpm: 80),
  MusicChannel('Ice Demon', 'mystery - Kevin MacLeod',
      'https://shieldoflight.net/music/Ice%20Demon.mp3', bpm: 128),
  MusicChannel('Mystery Bazaar', 'mystery - Kevin MacLeod',
      'https://shieldoflight.net/music/Mystery%20Bazaar.mp3', bpm: 75),
  MusicChannel('Covert Affair', 'mystery - Kevin MacLeod',
      'https://shieldoflight.net/music/Covert%20Affair.mp3', bpm: 68),
  MusicChannel('Mesmerize', 'mystery - Kevin MacLeod',
      'https://shieldoflight.net/music/Mesmerize.mp3', bpm: 137),
  MusicChannel('Darkest Child', 'mystery - Kevin MacLeod',
      'https://shieldoflight.net/music/Darkest%20Child.mp3', bpm: 134),
  MusicChannel('The Descent', 'mystery - Kevin MacLeod',
      'https://shieldoflight.net/music/The%20Descent.mp3', bpm: 103),
  MusicChannel('Lightless Dawn', 'mystery - Kevin MacLeod',
      'https://shieldoflight.net/music/Lightless%20Dawn.mp3', bpm: 106),
  MusicChannel('Floating Cities', 'discovery - Kevin MacLeod',
      'https://shieldoflight.net/music/Floating%20Cities.mp3',
      asset: 'music/floating-cities.mp3', bpm: 120),
  MusicChannel('Expeditionary', 'discovery - Kevin MacLeod',
      'https://shieldoflight.net/music/Expeditionary.mp3', bpm: 114),
  MusicChannel('Enchanted Journey', 'discovery - Kevin MacLeod',
      'https://shieldoflight.net/music/Enchanted%20Journey.mp3', bpm: 96),
  MusicChannel('Perspectives', 'discovery - Kevin MacLeod',
      'https://shieldoflight.net/music/Perspectives.mp3', bpm: 59),
  MusicChannel('Wisps of Whorls', 'discovery - Kevin MacLeod',
      'https://shieldoflight.net/music/Wisps%20of%20Whorls.mp3', bpm: 134),
  MusicChannel('Water Prelude', 'discovery - Kevin MacLeod',
      'https://shieldoflight.net/music/Water%20Prelude.mp3', bpm: 134),
  MusicChannel('Ambiment', 'focus - Kevin MacLeod',
      'https://shieldoflight.net/music/Ambiment.mp3', bpm: 125),
  MusicChannel('Long Note One', 'focus - Kevin MacLeod',
      'https://shieldoflight.net/music/Long%20Note%20One.mp3', bpm: 126),
  MusicChannel('Long Note Two', 'focus - Kevin MacLeod',
      'https://shieldoflight.net/music/Long%20Note%20Two.mp3', bpm: 122),
  MusicChannel('Long Note Three', 'focus - Kevin MacLeod',
      'https://shieldoflight.net/music/Long%20Note%20Three.mp3', bpm: 121),
  MusicChannel('Long Note Four', 'focus - Kevin MacLeod',
      'https://shieldoflight.net/music/Long%20Note%20Four.mp3', bpm: 126),
  MusicChannel('Healing', 'focus - Kevin MacLeod',
      'https://shieldoflight.net/music/Healing.mp3', bpm: 124),
  MusicChannel('Music for Manatees', 'focus - Kevin MacLeod',
      'https://shieldoflight.net/music/Music%20for%20Manatees.mp3', bpm: 128),
  MusicChannel('Peace of Mind', 'focus - Kevin MacLeod',
      'https://shieldoflight.net/music/Peace%20of%20Mind.mp3', bpm: 117),
  MusicChannel('Meditation Impromptu 01', 'focus - Kevin MacLeod',
      'https://shieldoflight.net/music/Meditation%20Impromptu%2001.mp3', bpm: 67),
  MusicChannel('Satiate', 'focus - Kevin MacLeod',
      'https://shieldoflight.net/music/Satiate.mp3', bpm: 90),
  MusicChannel('Deep Haze', 'focus - Kevin MacLeod',
      'https://shieldoflight.net/music/Deep%20Haze.mp3', bpm: 124),
  MusicChannel('Blue Feather', 'focus - Kevin MacLeod',
      'https://shieldoflight.net/music/Blue%20Feather.mp3', bpm: 120),
  MusicChannel('Immersed', 'focus - Kevin MacLeod',
      'https://shieldoflight.net/music/Immersed.mp3', bpm: 64),
  MusicChannel('Quasi Motion', 'focus - Kevin MacLeod',
      'https://shieldoflight.net/music/Quasi%20Motion.mp3', bpm: 100),
];

/// A slow light source that wanders the whole app on a pseudo-random
/// orbit. The background glow follows it, and the bottom-row icons are
/// lit by it - their specular highlights track its position.
final orbitLight = ValueNotifier<Offset>(const Offset(0.5, 0.25));

/// The emblem's view of the music: whether it plays, and at what tempo.
/// The home state updates these whenever the music starts, stops or
/// changes track.
final emblemMusicOn = ValueNotifier<bool>(true);
final emblemBpm = ValueNotifier<double>(100);

/// Incremented by the home state each time a fresh verdict lands, so
/// the emblem can run its landing ceremony.
final verdictLandings = ValueNotifier<int>(0);

// Set by _HomeShellState: resolves a claim's FULL record by number
// (on-device cache first, then /library/claim/<n>.json). The detail
// page uses it when it opens on a light index entry (2026-12-19).
// expectTranslation (2026-12-23, Claim #066 device miss): the light
// index said this filing was non-English, so a cached full record
// WITHOUT a translation is stale (fetched/bundled before the
// translation was backfilled) and must be re-fetched, not served.
Future<Check?> Function(int number, {bool expectTranslation})?
    checkResolver;

/// Set by _HomeShellState: switch the home shell's tab (the claim
/// detail's "File it" line returns the filer to the filing tab).
void Function(int tab)? tabSwitcher;

// Set by _HomeShellState alongside checkResolver: the library as
// currently loaded (light entries once the index has applied). The
// detail view reads it for the filing-heat count, and the Library
// tab's Going Around section groups the same list (v0.9.30 staging).
List<Check> Function()? libraryProvider;

// Set alongside libraryProvider: the summaries currently loaded (the
// calibration scoreboard reads them, Tam 2026-12-22).
List<BaitSummary> Function()? summariesProvider;

// Report/challenge outcome counts from the index's outcomes block
// (2026-12-22): set whenever an index applies — bundled seed, cache
// or live — so the scoreboard's honest zeros stay honest offline.
Map<String, dynamic>? calibrationOutcomes;

// Set alongside libraryProvider: the corrections currently loaded.
// The claim detail reads it to mention a correction on the claim it
// belongs to (the shelf itself lives in Support, Tam 2026-12-19).
List<CorrectionEntry> Function()? correctionsProvider;

// ---------- Living light: animated emblem, dust, glow, entrances ----------

// Accessibility (A2, 2026-12-17): ambient animations honour the OS
// "remove animations" setting. Each ambient controller calls this from
// didChangeDependencies: parked at [rest] when the setting is on,
// running when it is off.
void gateAmbient(AnimationController c, bool still, double rest,
    {bool reverse = false}) {
  if (still) {
    c.stop();
    c.value = rest;
  } else if (!c.isAnimating) {
    if (reverse) {
      c.repeat(reverse: true);
    } else {
      c.repeat();
    }
  }
}

class ShieldEmblem extends StatefulWidget {
  final double size;
  final bool rays;
  const ShieldEmblem({super.key, this.size = 120, this.rays = true});
  @override
  State<ShieldEmblem> createState() => _ShieldEmblemState();
}

class _ShieldEmblemState extends State<ShieldEmblem>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<double> _wallMs = ValueNotifier<double>(0);
  double _lastTickMs = 0;
  double _angle = 0;
  double _beatMs = 0;
  int _seenLandings = 0;
  double _landingStartMs = -1;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A2: honour the OS "remove animations" setting — park the emblem.
    if (MediaQuery.of(context).disableAnimations) {
      if (_ticker.isActive) _ticker.stop();
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final nowMs = elapsed.inMicroseconds / 1000.0;
    final dt = _lastTickMs == 0 ? 0.0 : nowMs - _lastTickMs;
    _lastTickMs = nowMs;
    final playing = emblemMusicOn.value;
    // Rays turn slowly: a full revolution a minute under music, four
    // minutes at rest. The angle integrates, so toggling never snaps.
    _angle += dt * 360.0 / (playing ? 60000.0 : 240000.0);
    if (playing) _beatMs += dt;
    if (verdictLandings.value != _seenLandings) {
      _seenLandings = verdictLandings.value;
      _landingStartMs = nowMs;
    }
    if (_landingStartMs >= 0 && nowMs - _landingStartMs > 2600) {
      _landingStartMs = -1;
      _beatMs = 0; // after a landing, the weighing starts fresh
    }
    _wallMs.value = nowMs;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _wallMs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(
          [_wallMs, emblemMusicOn, emblemBpm, verdictLandings]),
      builder: (_, __) => CustomPaint(
        size: Size.square(widget.size),
        painter: _EmblemPainter(
          wallMs: _wallMs.value,
          angleDeg: _angle,
          beatMs: _beatMs,
          playing: emblemMusicOn.value,
          bpm: emblemBpm.value,
          landingMs:
              _landingStartMs < 0 ? -1 : _wallMs.value - _landingStartMs,
          still: MediaQuery.of(context).disableAnimations,
          rays: widget.rays,
        ),
      ),
    );
  }
}

/// The Scales emblem, drawn exactly as the favicon, the web header and
/// the verdict cards carry it (Tam, 2026-12-18): gold rays, a metallic
/// gold rim, silver scales on ink. The scales tip once per four beats —
/// the weights almost equal, never settled — the rays pulse with the
/// music, and a landing locks the beam level under a flash of light.
class _EmblemPainter extends CustomPainter {
  final double wallMs;
  final double angleDeg;
  final double beatMs;
  final bool playing;
  final double bpm;
  final double landingMs;
  final bool still;
  final bool rays;
  _EmblemPainter({
    required this.wallMs,
    required this.angleDeg,
    required this.beatMs,
    required this.playing,
    required this.bpm,
    required this.landingMs,
    required this.still,
    this.rays = true,
  });

  static const _silver = Color(0xFFC7CED8);
  static const _panel = Color(0xFF0D121C);
  static const _sun = Color(0xFFFFE29B);
  static const _sunCore = Color(0xFFFFF6DA);
  static const _ray = Color(0xFFC8963C);
  static const _flashGold = Color(0xFFFFE9B0);

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 100.0;
    Offset p(double x, double y) => Offset(x * u, y * u);
    const cx = 50.0, cy = 49.2;

    // ---- envelopes ----
    double env, theta = 0, flare = 0, flash = 0;
    if (still) {
      env = 0.14;
    } else if (playing) {
      final beatLen = 60000.0 / bpm;
      final beatIdx = (beatMs / beatLen).floor();
      final phase = (beatMs % beatLen) / beatLen;
      env = math.exp(-phase * 4.2) * (beatIdx % 4 == 0 ? 1.4 : 1.0);
      final tipSpan = beatLen * 4;
      final tipIdx = (beatMs / tipSpan).floor();
      final tipPhase = (beatMs % tipSpan) / tipSpan;
      flare = math.exp(-(beatMs % tipSpan) / 300.0);
      final dir = tipIdx % 2 == 0 ? 1.0 : -1.0;
      final amp = 3.0 * (0.85 + 0.15 * math.sin(tipIdx * 2.39));
      theta = dir * amp * math.sin(math.pi * tipPhase) +
          0.5 * math.sin(2 * math.pi * tipPhase * 2) * (1 - tipPhase);
    } else {
      env = 0.14 + 0.10 * math.sin(wallMs / 1900.0);
      theta = 0.8 * math.sin(wallMs / 2600.0);
    }
    if (landingMs >= 0) {
      final ft = landingMs / 1000.0;
      if (ft < 0.12) {
        flash = ft / 0.12;
      } else if (ft < 0.65) {
        flash = 1;
      } else if (ft < 2.6) {
        flash = math.pow(1 - (ft - 0.65) / 1.95, 1.6).toDouble();
      }
      if (ft > 0.9) {
        final k = math.min(1.0, (ft - 0.9) / 0.5);
        theta *= (1 - k * k);
      }
      flare = math.max(flare, flash * 0.9);
      env = math.max(env, flash);
    }

    // ---- halo ----
    final haloA = math.min(0.97, 0.30 + 0.45 * env + 0.35 * flare);
    final halo = Paint()
      ..shader = RadialGradient(colors: [
        kGold.withValues(alpha: haloA * 0.55),
        kGold.withValues(alpha: 0.0),
      ]).createShader(Rect.fromCircle(center: p(cx, cy), radius: 49 * u));
    canvas.drawCircle(p(cx, cy), 49 * u, halo);

    // ---- rays ----
    if (rays) {
      void rayPass(Color col, double alpha) {
        if (alpha <= 0.01) return;
        final paint = Paint()..color = col.withValues(alpha: alpha);
        canvas.save();
        canvas.translate(cx * u, cy * u);
        canvas.rotate(angleDeg * math.pi / 180.0);
        for (var k = 0; k < 12; k++) {
          canvas.save();
          canvas.rotate(k * math.pi / 6);
          final len = (k % 2 == 0 ? 67.0 : 57.0) * u;
          final path = Path()
            ..moveTo(-6.1 * u, -12.5 * u)
            ..lineTo(0, -len)
            ..lineTo(6.1 * u, -12.5 * u)
            ..close();
          canvas.drawPath(path, paint);
          canvas.restore();
        }
        canvas.restore();
      }

      rayPass(_ray, 1.0);
      rayPass(_sun, math.min(0.92, 0.75 * env + 0.35 * flare));
    }

    // ---- shield ----
    final outer = Path()
      ..moveTo(14.8 * u, 16.4 * u)
      ..lineTo(85.2 * u, 16.4 * u)
      ..lineTo(85.2 * u, 52.3 * u)
      ..lineTo(50.0 * u, 88.3 * u)
      ..lineTo(14.8 * u, 52.3 * u)
      ..close();
    final rim = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFFFECB0),
          Color(0xFFF2C14E),
          Color(0xFFC9962E),
          Color(0xFFFFE9A8),
          Color(0xFF8A6414),
        ],
        stops: [0.0, 0.30, 0.55, 0.78, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(outer, rim);
    final inner = Path()
      ..moveTo(18.2 * u, 19.7 * u)
      ..lineTo(81.8 * u, 19.7 * u)
      ..lineTo(81.8 * u, 51.0 * u)
      ..lineTo(50.0 * u, 83.4 * u)
      ..lineTo(18.2 * u, 51.0 * u)
      ..close();
    canvas.drawPath(inner, Paint()..color = _panel);
    if (flare > 0.02) {
      canvas.drawPath(
          outer,
          Paint()
            ..color = const Color(0xFFFFF3C4).withValues(alpha: flare * 0.95)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6 * u);
    }

    // ---- dust: six faint motes rising inside the shield ----
    canvas.save();
    canvas.clipPath(inner);
    for (var i = 0; i < 6; i++) {
      final seed = i * 2.399963; // golden-angle spread
      final mx = 26.0 +
          (math.sin(seed * 7.0) * 0.5 + 0.5) * 48.0 +
          0.9 * math.sin(wallMs / 2800.0 + seed);
      final rise = (wallMs / 1000.0 * (2.2 + (i % 3)) + i * 11.0) % 56.0;
      final my = 80.0 - rise;
      final tw = 0.30 + 0.22 * math.sin(wallMs / 900.0 + seed * 3.0);
      canvas.drawCircle(
          p(mx, my),
          (0.35 + (i % 4) * 0.11) * u,
          Paint()
            ..color = const Color(0xFFE8C97A).withValues(
                alpha:
                    math.max(0.03, tw * 0.5 * (playing ? 1.0 : 0.55))));
    }
    canvas.restore();

    // ---- sun ----
    canvas.drawCircle(p(cx, 16.4), 7.8 * u, Paint()..color = _sun);
    final hotA = math.min(0.97, 0.8 * env + 0.6 * flare);
    if (hotA > 0.02) {
      canvas.drawCircle(p(cx, 16.4), 7.8 * u,
          Paint()..color = _sunCore.withValues(alpha: hotA));
    }
    canvas.drawCircle(p(cx, 16.4), 4.3 * u, Paint()..color = _sunCore);

    // ---- scales ----
    final silverFill = Paint()..color = _silver;
    final silverLine = Paint()
      ..color = _silver
      ..strokeWidth = 1.4 * u
      ..strokeCap = StrokeCap.round;
    final silverThin = Paint()
      ..color = _silver
      ..strokeWidth = 1.0 * u
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(p(50, 38.3), p(50, 59), silverLine);
    canvas.drawLine(p(44.5, 59), p(55.5, 59), silverLine);
    canvas.drawCircle(p(50, 32.8), 1.4 * u, silverFill);
    if (env > 0.02) {
      canvas.drawCircle(p(50, 32.8), 2.4 * u,
          Paint()..color = _sunCore.withValues(alpha: math.min(0.9, 0.85 * env)));
    }
    final th = theta * math.pi / 180.0;
    final co = math.cos(th), si = math.sin(th);
    canvas.drawLine(p(50 - 15.6 * co, 38.3 - 15.6 * si),
        p(50 + 15.6 * co, 38.3 + 15.6 * si), silverLine);
    canvas.drawCircle(p(50, 38.3), 1.1 * u, silverFill);
    for (final dir in [-1.0, 1.0]) {
      final ax = 50 + dir * 14.1 * co, ay = 38.3 + dir * 14.1 * si;
      final dx = ax - (50 + dir * 14.1), dy = ay - 38.3;
      final bx = 50 + dir * 14.1 + dx, by = 52.3 + dy;
      canvas.drawLine(p(ax, ay), p(bx - 4.65, by), silverThin);
      canvas.drawLine(p(ax, ay), p(bx + 4.7, by), silverThin);
      final bowl = Path()
        ..arcTo(
            Rect.fromCenter(
                center: p(bx, by), width: 9.4 * u, height: 5.8 * u),
            0,
            math.pi,
            true)
        ..close();
      canvas.drawPath(bowl, silverFill);
      // sparkle on the sinking pan at its lowest point
      final sink = dir < 0 ? theta / 3.0 : -theta / 3.0;
      final ga = math.min(1.0, math.pow(math.max(0.0, sink), 1.3).toDouble());
      if (ga > 0.03) {
        final gx = dir < 0 ? 39.8 : 60.2;
        final star = Path();
        for (var k = 0; k < 8; k++) {
          final a = k * math.pi / 4 - math.pi / 2;
          final rr = (k % 2 == 0 ? 2.7 : 0.95) * u;
          final pt = Offset(
              gx * u + rr * math.cos(a), 51.6 * u + rr * math.sin(a));
          if (k == 0) {
            star.moveTo(pt.dx, pt.dy);
          } else {
            star.lineTo(pt.dx, pt.dy);
          }
        }
        star.close();
        canvas.drawPath(
            star, Paint()..color = _sunCore.withValues(alpha: ga));
      }
    }

    // ---- landing shockwave ----
    if (landingMs >= 0 && landingMs < 1400) {
      final ft = landingMs / 1000.0;
      final rr = (8 + 62 * math.min(1.0, ft / 1.1)) * u;
      canvas.drawCircle(
          p(cx, cy),
          rr,
          Paint()
            ..color = _flashGold
                .withValues(alpha: math.max(0.0, 0.85 * (1 - ft / 1.4)))
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6 * u);
    }
  }

  @override
  bool shouldRepaint(_EmblemPainter old) =>
      old.wallMs != wallMs ||
      old.angleDeg != angleDeg ||
      old.beatMs != beatMs ||
      old.playing != playing ||
      old.landingMs != landingMs ||
      old.still != still;
}

class DustField extends StatefulWidget {
  const DustField({super.key});
  @override
  State<DustField> createState() => _DustFieldState();
}

class _DustFieldState extends State<DustField>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 24));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    gateAmbient(_c, MediaQuery.of(context).disableAnimations, 0);
  }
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
          Paint()..color = kGold.withValues(alpha: 0.05 + 0.10 * tw));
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
      vsync: this, duration: const Duration(milliseconds: 1700));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    gateAmbient(_c, MediaQuery.of(context).disableAnimations, 0.5,
        reverse: true);
  }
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
              color: kGold.withValues(alpha: 0.16 + 0.30 * _c.value),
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
  bool _started = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Remove-animations: appear at once, fully opaque, no slide.
    if (MediaQuery.of(context).disableAnimations) {
      _c.value = 1.0;
      return;
    }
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


// Ghost, convicted (2026-12-30): the black lower half is not a paint
// failure at all. It is a stale keyboard inset. Flutter 3.50.3 (the
// toolchain this app builds with) can restore viewInsets.bottom to
// the keyboard's height after the app returns from the background
// with no keyboard on screen and no field focused — flutter#191156,
// fixed upstream in the 3.52 beta, not in any stable yet (checked
// 2026-12-30; latest stable 3.50.4 lacks the fix). Every Scaffold
// with resizeToAvoidBottomInset then lays its body out short by a
// keyboard, and the void below is pure black. Tam's 2026-12-30
// screenshot shows exactly that: the pinned gold button stranded
// mid-screen, the screenshot button clipped by it, black below.
// The verdict ceremony starting on the same return was coincidence
// of timing — a verdict had landed while he was in Instagram, and
// _onResume's refresh played it; it neither caused nor cured this.
//
// Defence, in two layers until a stable Flutter carries the fix:
// (1) this guard — when the app is backgrounded, any editable focus
// is dropped, and from then until the next edit a bottom inset with
// no editable focused is treated as the ghost and zeroed (with the
// nav-bar padding the stale inset had swallowed put back);
// (2) KeyboardInsetsFix.kt asks Android to re-apply the real insets
// after each IME animation ends and on resume, repairing the
// engine's value itself. Remove both once the build toolchain is a
// stable Flutter containing flutter#191453, and re-run Tam's exact
// sequence: file a claim, switch apps, type in another app, return.
class _StaleKeyboardInsetGuard extends StatefulWidget {
  const _StaleKeyboardInsetGuard({required this.child});
  final Widget child;
  @override
  State<_StaleKeyboardInsetGuard> createState() =>
      _StaleKeyboardInsetGuardState();
}

class _StaleKeyboardInsetGuardState extends State<_StaleKeyboardInsetGuard>
    with WidgetsBindingObserver {
  bool _backgrounded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FocusManager.instance.removeListener(_onFocusChanged);
    super.dispose();
  }

  bool get _editableFocused {
    final focus = FocusManager.instance.primaryFocus;
    return focus != null &&
        focus.hasPrimaryFocus &&
        focus.context?.findAncestorStateOfType<EditableTextState>() != null;
  }

  void _onFocusChanged() {
    // The next real edit ends the guard: from here a bottom inset is
    // a keyboard the user actually asked for.
    if (_backgrounded && _editableFocused && mounted) {
      setState(() => _backgrounded = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _backgrounded = true;
      // Leaving with a field focused is the trigger condition: drop
      // the focus so the return does not ask for the keyboard again
      // and then get handed its height without it. Typed text is in
      // the controllers and survives untouched.
      if (_editableFocused) {
        FocusManager.instance.primaryFocus?.unfocus();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final suppress = _backgrounded &&
        !_editableFocused &&
        media.viewInsets.bottom > 0;
    if (!suppress) return widget.child;
    return MediaQuery(
      data: media.copyWith(
        viewInsets: media.viewInsets.copyWith(bottom: 0),
        padding: media.padding.copyWith(
            bottom: math.max(media.padding.bottom, media.viewPadding.bottom)),
      ),
      child: widget.child,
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
      builder: (context, child) =>
          _StaleKeyboardInsetGuard(child: child ?? const SizedBox.shrink()),
      home: const HomeShell(),
    );
  }
}

// ---------- Data ----------

class Check {
  final int number;
  final String claim, verdict, confidenceLabel, checkedDate, restatement,
      counterEvidence, caveats;
  final String checkedAt, aiConsensus, form, hash;
  final String filedUrl;
  final int? aiAgreementPct, refreshOf;
  // Blind-panel counts (2026-12-22, native scoreboard): how many
  // panellists matched the verdict exactly, of how many. Derived
  // into the light index by the read model; parsed from aiConsensus
  // on full records. Null when no panel score is stated.
  final int? panelMatched, panelTotal;
  final int confidencePct;
  // Time-sensitive record (v0.9.30 staging): the facts underneath can
  // move, so the detail view dates the verdict out loud. Absent in
  // older records — parses to false.
  final bool volatile;
  final List<Map<String, String>> evidence;
  final List<Map<String, String>> sources;
  // "What changed" highlights on a refresh or after a correction
  // (Tam, 2026-12-17); empty on a first-time check.
  final List<String> changes;
  // Evidence layer (2026-12-20, .37): a compound claim's
  // decomposition \u2014 the questions it turns on, each with its own
  // answer and tag \u2014 and the sensitivity line naming what would
  // change the verdict. Absent on older records; both parse empty.
  final List<Map<String, String>> questions;
  final String sensitivity;
  // A prior-check record (2026-12-20, .37): another fact-checker's
  // verdict recorded at the filer's request \u2014 {publisher, rating,
  // date, url}. Null on the Shield's own checks.
  final Map<String, String>? priorCheck;
  // Language of the record (Tam, 2026-12-22): the record is English;
  // a non-English filing carries originalLanguage + a precomputed
  // full-record translation, toggled by a button labelled in that
  // language. Absent on English filings.
  final String originalLanguage;
  final Map<String, dynamic>? translation;
  // Whether the record carries a confidence of its own (2026-12-20,
  // .38). Prior-check records do not \u2014 another checker's verdict
  // has no Shield confidence. This drives the confidence displays
  // (never invent one) and the fingerprint recipe, where an absent
  // confidence contributes "" exactly as the node's hasher does.
  final bool hasConfidence;
  Check.fromJson(Map<String, dynamic> j)
      : number = j['number'],
        claim = j['claim'],
        verdict = j['verdict'],
        confidenceLabel = (j['confidenceLabel'] ?? '') as String,
        confidencePct = (j['confidencePct'] ?? 0) as int,
        checkedDate = (j['checkedDate'] ?? '') as String,
        checkedAt = (j['checkedAt'] ?? '') as String,
        aiConsensus = (j['aiConsensus'] ?? '') as String,
        form = (j['form'] ?? '') as String,
        hash = (j['hash'] ?? '') as String,
        filedUrl = _filedUrlOf(j),
        aiAgreementPct = (j['aiAgreementPct'] as num?)?.toInt(),
        panelMatched = _panelCount(j, true),
        panelTotal = _panelCount(j, false),
        refreshOf = j['refreshOf'] as int?,
        volatile = j['volatile'] == true,
        restatement = (j['restatement'] ?? '') as String,
        counterEvidence = (j['counterEvidence'] ?? '') as String,
        caveats = (j['caveats'] ?? '') as String,
        evidence = ((j['evidence'] ?? []) as List)
            .map((e) =>
                {'angle': e['angle'] as String, 'text': e['text'] as String})
            .toList(),
        sources = ((j['sources'] ?? []) as List)
            .map((e) => e is String
                ? {'label': e, 'url': e}
                : {'label': e['label'] as String, 'url': e['url'] as String})
            .toList(),
        changes = ((j['changes'] ?? []) as List)
            .map((e) => e as String)
            .toList(),
        questions = ((j['questions'] ?? []) as List)
            .map((e) => {
                  'q': (e['q'] ?? '') as String,
                  'a': (e['a'] ?? '') as String,
                  'tag': (e['tag'] ?? '') as String
                })
            .toList(),
        sensitivity = (j['sensitivity'] ?? '') as String,
        priorCheck = j['priorCheck'] is Map
            ? {
                'publisher': (j['priorCheck']['publisher'] ?? '') as String,
                'rating': (j['priorCheck']['rating'] ?? '') as String,
                'date': (j['priorCheck']['date'] ?? '') as String,
                'url': (j['priorCheck']['url'] ?? '') as String
              }
            : null,
        originalLanguage = (j['originalLanguage'] ?? '') as String,
        translation = j['translation'] is Map
            ? Map<String, dynamic>.from(j['translation'] as Map)
            : null,
        hasConfidence = j['confidencePct'] != null;
  static int? _panelCount(Map<String, dynamic> j, bool matched) {
    final direct = j[matched ? 'panelMatched' : 'panelTotal'];
    if (direct is num) return direct.toInt();
    if (j['aiAgreementPct'] == null) return null;
    final m =
        RegExp(r'(\d+)\s+of\s+(\d+)').firstMatch(j['aiConsensus'] ?? '');
    if (m == null) return null;
    return int.parse(m.group(matched ? 1 : 2)!);
  }

  // One misshaped record must never empty the whole library: parse
  // tolerantly and drop the single bad entry instead of everything.
  static Check? tryFromJson(Map<String, dynamic> j) {
    try {
      return Check.fromJson(j);
    } catch (_) {
      return null;
    }
  }

  // The one source the pipeline labelled "as filed" — the link the
  // filer themselves submitted. The light index carries it as a plain
  // field so a link-filed request can find its check without the full
  // record (see _reconcileRequests).
  static String _filedUrlOf(Map<String, dynamic> j) {
    final direct = j['filedUrl'];
    if (direct is String && direct.isNotEmpty) return direct;
    final srcs = j['sources'];
    if (srcs is List) {
      for (final e in srcs) {
        if (e is Map) {
          final label = (e['label'] ?? '') as String;
          if (label.toLowerCase().contains('as filed')) {
            return (e['url'] ?? '') as String;
          }
        }
      }
    }
    return '';
  }

  // Light entries from /library/index.json (paged refactor, 2026-12-19):
  // headline fields only. The list, the search and the request
  // reconciliation run off these; the full record is fetched on open.
  Check._light(Map<String, dynamic> j)
      : number = j['number'],
        claim = j['claim'],
        verdict = j['verdict'],
        confidenceLabel = (j['confidenceLabel'] ?? '') as String,
        confidencePct = (j['confidencePct'] ?? 0) as int,
        checkedDate = (j['checkedDate'] ?? '') as String,
        checkedAt = (j['checkedAt'] ?? '') as String,
        aiConsensus = '',
        form = (j['form'] ?? '') as String,
        hash = '',
        filedUrl = (j['filedUrl'] ?? '') as String,
        aiAgreementPct = (j['aiAgreementPct'] as num?)?.toInt(),
        panelMatched = (j['panelMatched'] as num?)?.toInt(),
        panelTotal = (j['panelTotal'] as num?)?.toInt(),
        refreshOf = j['refreshOf'] as int?,
        volatile = j['volatile'] == true,
        restatement = '',
        counterEvidence = '',
        caveats = '',
        evidence = const <Map<String, String>>[],
        sources = const <Map<String, String>>[],
        changes = const <String>[],
        questions = const <Map<String, String>>[],
        sensitivity = '',
        priorCheck = j['priorCheck'] is Map
            ? {
                'publisher': (j['priorCheck']['publisher'] ?? '') as String,
                'rating': (j['priorCheck']['rating'] ?? '') as String,
                'date': (j['priorCheck']['date'] ?? '') as String,
                'url': (j['priorCheck']['url'] ?? '') as String
              }
            : null,
        originalLanguage = (j['originalLanguage'] ?? '') as String,
        // The light index does not carry the translation today (it
        // rides the full record); parse it if it ever does, so the
        // toggle cannot silently depend on which payload arrived.
        translation = j['translation'] is Map
            ? Map<String, dynamic>.from(j['translation'] as Map)
            : null,
        hasConfidence = j['confidencePct'] != null;

  static Check? tryLightFromJson(Map<String, dynamic> j) {
    try {
      return Check._light(j);
    } catch (_) {
      return null;
    }
  }

  bool get isLight => hash.isEmpty;

  // On-device integrity check (Tam, 2026-12-17 — the substitute for
  // certificate pinning): recompute this record's SHA-256 over the same
  // canonical string the node's hash_library.py uses, and compare it
  // with the published hash. True means the record in hand matches its
  // published fingerprint; it says nothing about server identity.
  bool get hashMatches {
    if (hash.isEmpty) return false;
    final parts = <String>[
      claim,
      verdict,
      confidenceLabel,
      hasConfidence ? '$confidencePct' : '',
      checkedDate,
      restatement,
      ...evidence.map((e) => "${e['angle']}: ${e['text']}"),
      counterEvidence,
      caveats,
    ];
    return sha256.convert(utf8.encode(parts.join('\n'))).toString() == hash;
  }
  // Precomputed once (ceilings batch, 2026-12-19): this was a
  // getter, rebuilt for every record on every keystroke.
  late final String haystack = [
        claim,
        verdict,
        // Number forms + headline fields, matching the web index
        // haystack: typing "42" or "#042" must find Claim #042
        // (device regression on v0.9.30, 2026-12-19).
        '#${number.toString().padLeft(3, '0')}',
        '$number',
        '$confidencePct%',
        confidenceLabel,
        checkedDate,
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
  final String? verdict;
  final int? confidencePct;
  final int? checkNumber;
  final int? summaryId;
  // For a re-check request: the number of the check it asked to hold
  // up again. The entry closes its loop when a check whose refreshOf
  // equals this number publishes.
  final int? refreshOf;
  // The standing record a filing was deduped against (2026-12-20):
  // the row closes provisionally on that record and still upgrades
  // to the filer's own check if one later publishes.
  final int? dedupedNumber;
  final bool queued;
  // A filing the Shield refused on an outbox retry (2026-12-20):
  // the server's refusal sentence. The row's loop is closed — it
  // must not sit at "awaiting its verdict" forever, and
  // reconciliation never resurrects it.
  final String? refused;
  // The filing status signal (2026-12-20; generalized to every
  // filing 2026-12-21): the filing's intake id, and the outcome
  // the node recorded against it ('published' with
  // outcomeNumber — outcomeKind 'summary' when the record is a
  // clickbait summary — 'no-claim' for an image with no claim,
  // 'not-a-claim' for a filing that stated no checkable claim,
  // or 'gone' when no outcome was ever recorded). statusAt
  // throttles the asks.
  final String? fid;
  final String? outcome;
  final int? outcomeNumber;
  final String? outcomeKind;
  final int statusAt;
  FiledRequest(this.claim, this.filedAt,
      {this.verdict,
      this.confidencePct,
      this.checkNumber,
      this.summaryId,
      this.refreshOf,
      this.dedupedNumber,
      this.queued = false,
      this.refused,
      this.fid,
      this.outcome,
      this.outcomeNumber,
      this.outcomeKind,
      this.statusAt = 0});
  FiledRequest copyWith(
          {String? verdict,
          int? confidencePct,
          int? checkNumber,
          int? summaryId,
          int? refreshOf,
          int? dedupedNumber,
          bool clearConfidence = false,
          bool clearDeduped = false,
          bool clearSummary = false,
          bool? queued,
          String? refused,
          String? fid,
          String? outcome,
          int? outcomeNumber,
          String? outcomeKind,
          int? statusAt}) =>
      FiledRequest(claim, filedAt,
          verdict: clearSummary ? null : (verdict ?? this.verdict),
          confidencePct:
              clearConfidence ? null : (confidencePct ?? this.confidencePct),
          checkNumber: checkNumber ?? this.checkNumber,
          summaryId: clearSummary ? null : (summaryId ?? this.summaryId),
          refreshOf: refreshOf ?? this.refreshOf,
          dedupedNumber:
              clearDeduped ? null : (dedupedNumber ?? this.dedupedNumber),
          queued: queued ?? this.queued,
          refused: refused ?? this.refused,
          fid: fid ?? this.fid,
          outcome: outcome ?? this.outcome,
          outcomeNumber: outcomeNumber ?? this.outcomeNumber,
          outcomeKind: outcomeKind ?? this.outcomeKind,
          statusAt: statusAt ?? this.statusAt);
  Map<String, dynamic> toJson() => {
        'claim': claim,
        'filedAt': filedAt,
        'verdict': verdict,
        'confidencePct': confidencePct,
        'checkNumber': checkNumber,
        'summaryId': summaryId,
        'refreshOf': refreshOf,
        'dedupedNumber': dedupedNumber,
        'queued': queued,
        'refused': refused,
        'fid': fid,
        'outcome': outcome,
        'outcomeNumber': outcomeNumber,
        'outcomeKind': outcomeKind,
        'statusAt': statusAt,
      };
  // Tolerant parse (2026-12-23, empty-lists incident): a single
  // malformed entry must never throw and take the whole personal
  // list down with it. Numbers may arrive as num, strings coerced.
  static FiledRequest fromJson(Map<String, dynamic> j) => FiledRequest(
        (j['claim'] ?? '').toString(),
        (j['filedAt'] ?? '').toString(),
        verdict: j['verdict']?.toString(),
        confidencePct: (j['confidencePct'] as num?)?.toInt(),
        checkNumber: (j['checkNumber'] as num?)?.toInt(),
        summaryId: (j['summaryId'] as num?)?.toInt(),
        refreshOf: (j['refreshOf'] as num?)?.toInt(),
        dedupedNumber: (j['dedupedNumber'] as num?)?.toInt(),
        queued: j['queued'] == true,
        refused: j['refused']?.toString(),
        fid: j['fid']?.toString(),
        outcome: j['outcome']?.toString(),
        outcomeNumber: (j['outcomeNumber'] as num?)?.toInt(),
        outcomeKind: j['outcomeKind']?.toString(),
        statusAt: (j['statusAt'] as num?)?.toInt() ?? 0,
      );
}

// ---------- Shell ----------

Future<void> confirmRemoveRequest(BuildContext context, FiledRequest r,
    ValueChanged<FiledRequest>? onRemove) async {
  if (onRemove == null) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      backgroundColor: kPanel,
      title: const Text('Remove this request?',
          style: TextStyle(color: kCream, fontSize: 17)),
      content: const Text(
          'It leaves this device\u2019s list. The public record is unchanged.',
          style: TextStyle(color: kCream, height: 1.4)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Keep it', style: TextStyle(color: kGold)),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Remove',
              style: TextStyle(color: Color(0xFFC1666B))),
        ),
      ],
    ),
  );
  if (ok == true) onRemove(r);
}

class CorrectionEntry {
  final String date;
  final String text;
  final int? checkNumber;
  const CorrectionEntry(
      {required this.date, required this.text, this.checkNumber});
  factory CorrectionEntry.fromJson(Map<String, dynamic> j) =>
      CorrectionEntry(
        date: (j['date'] ?? '').toString(),
        text: (j['text'] ?? '').toString(),
        checkNumber: (j['checkNumber'] as num?)?.toInt(),
      );
}

// The correction record for one claim (v0.9.51, Tam 2026-12-22):
// tapping "Corrected — see the record" on a claim opens the
// correction entries themselves — dated, full text, as published on
// the shelf — instead of leaving the reader to hunt Support for
// them. When a correction's text points at another claim that the
// loaded library holds (Claim #069's correction sends the reader to
// Claim #070), the sheet offers that hop too. Offline with a stale
// bundle the banner simply doesn't appear (no correction loaded, no
// promise made); nothing here needs a connection.
void showCorrectionRecordSheet(
    BuildContext context, Check check, List<CorrectionEntry> entries) {
  final library = libraryProvider?.call() ?? const <Check>[];
  final referenced = <Check>[];
  final seen = <int>{check.number};
  for (final e in entries) {
    for (final m in RegExp(r'Claim #(\d+)').allMatches(e.text)) {
      final n = int.tryParse(m.group(1) ?? '');
      if (n == null || !seen.add(n)) continue;
      final target = library.where((c) => c.number == n).firstOrNull;
      if (target != null) referenced.add(target);
    }
  }
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: kPanel,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
        child: SingleChildScrollView(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    'Corrected \u2014 Claim #${check.number.toString().padLeft(3, '0')}',
                    style: const TextStyle(
                        color: kCream,
                        fontSize: 16,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                const Text(
                    'The correction, on the record \u2014 dated, and never quietly edited away.',
                    style: TextStyle(color: kMuted, fontSize: 13)),
                const SizedBox(height: 12),
                for (final e in entries) ...[
                  Text(e.text,
                      style: const TextStyle(color: kCream, height: 1.35)),
                  const SizedBox(height: 4),
                  Text(e.date,
                      style:
                          const TextStyle(color: kMuted, fontSize: 12.5)),
                  const SizedBox(height: 12),
                ],
                for (final target in referenced)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) =>
                                CheckDetailPage(check: target)));
                      },
                      child: Text(
                          'Open Claim #${target.number.toString().padLeft(3, '0')}',
                          style: const TextStyle(
                              color: kGold,
                              decoration: TextDecoration.underline)),
                    ),
                  ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child:
                        const Text('Close', style: TextStyle(color: kGold)),
                  ),
                ),
              ]),
        ),
      ),
    ),
  );
}

// The corrections shelf (moved from the Library to Support,
// Tam 2026-12-19): every upheld correction, on the record — paged
// at five per page, like the web shelf, so the record can grow
// without crowding Support.
class CorrectionsShelf extends StatefulWidget {
  final List<CorrectionEntry> corrections;
  const CorrectionsShelf({super.key, required this.corrections});
  @override
  State<CorrectionsShelf> createState() => _CorrectionsShelfState();
}

class _CorrectionsShelfState extends State<CorrectionsShelf> {
  int _page = 0;
  bool _open = false;
  static const int _pageSize = 5;

  @override
  Widget build(BuildContext context) {
    final corrections = widget.corrections;
    final pages = (corrections.length / _pageSize).ceil();
    final page = pages == 0 ? 0 : _page.clamp(0, pages - 1);
    final start = page * _pageSize;
    final shown = corrections.isEmpty
        ? const <CorrectionEntry>[]
        : corrections.sublist(
            start,
            start + _pageSize > corrections.length
                ? corrections.length
                : start + _pageSize);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      InkWell(
        onTap: () => setState(() => _open = !_open),
        child: Row(children: [
          const Text('Corrections \u2014 on the record',
              style: TextStyle(
                  color: kCream, fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(width: 6),
          Icon(_open ? Icons.expand_less : Icons.expand_more,
              color: kGold, size: 20),
        ]),
      ),
      const SizedBox(height: 6),
      const Text(
          'Every correction we receive is itself checked against the evidence. When one holds, the fix is published here \u2014 dated, linked to its claim, and never quietly edited away.',
          style: TextStyle(color: kCream)),
      const SizedBox(height: 6),
      if (!_open)
        const SizedBox.shrink()
      else if (corrections.isEmpty)
        const Text(
            'No corrections yet. When we get something wrong, the fix is published here \u2014 dated, linked to its claim, and never quietly edited away.',
            style: TextStyle(color: kCream))
      else ...[
        for (final c in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.text,
                      style: const TextStyle(color: kCream, height: 1.35)),
                  const SizedBox(height: 4),
                  Text(
                      c.checkNumber != null
                          ? '${c.date} \u00b7 Claim #${c.checkNumber!.toString().padLeft(3, '0')}'
                          : c.date,
                      style:
                          const TextStyle(color: kMuted, fontSize: 12.5)),
                ]),
          ),
        if (pages > 1)
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            TextButton(
              onPressed: page > 0
                  ? () => setState(() => _page = page - 1)
                  : null,
              child: const Text('← Previous',
                  style: TextStyle(color: kGold)),
            ),
            Text('Page ${page + 1} of $pages',
                style: const TextStyle(color: kMuted)),
            TextButton(
              onPressed: page < pages - 1
                  ? () => setState(() => _page = page + 1)
                  : null,
              child:
                  const Text('Next →', style: TextStyle(color: kGold)),
            ),
          ]),
      ],
    ]);
  }
}

class BaitSummary {
  final int id;
  final String headline;
  final String source;
  final String date;
  final String verdict;
  final String comment;
  // Language of the record (Tam, 2026-12-22): as on Check.
  final String originalLanguage;
  final Map<String, dynamic>? translation;
  // The link as filed, when the pipeline recorded it — the app matches
  // a filer's Your requests entry to its summary by this URL.
  final String url;
  BaitSummary(this.id, this.headline, this.source, this.date, this.verdict,
      this.comment, this.url,
      [this.originalLanguage = '', this.translation]);
  factory BaitSummary.fromJson(Map<String, dynamic> j) => BaitSummary(
      j['id'] as int,
      j['headline'] as String,
      j['source'] as String,
      (j['date'] ?? '') as String,
      j['verdict'] as String,
      j['comment'] as String,
      (j['url'] ?? '') as String,
      (j['originalLanguage'] ?? '') as String,
      j['translation'] is Map
          ? Map<String, dynamic>.from(j['translation'] as Map)
          : null);
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  int _tab = 0;
  List<Check> _checks = [];
  // Full claim records by number (paged library, 2026-12-19): the
  // bundled snapshot seeds them, detail-page fetches add to them, and
  // the newest 50 persist in the on-device cache. Once the index has
  // applied, _checks itself holds light entries.
  final Map<int, Check> _full = {};
  final Map<int, String> _fullBodies = {};
  // The highest check/summary numbers the app has ever shown. When a
  // live library refresh brings a higher one, a verdict has landed —
  // and that, not filing, is what deals a new music track (Tam,
  // 2026-12-15).
  int _maxCheckSeen = 0;
  int _maxSummarySeen = 0;
  bool _libraryPrimed = false;
  List<FiledRequest> _requests = [];
  List<BaitSummary> _summaries = [];
  List<CorrectionEntry> _corrections = [];
  String? _sharedText;
  String? _sharedLink;
  StreamSubscription? _shareSub;
  final AudioPlayer _player = AudioPlayer();
  int _streamFails = 0;
  bool _musicOn = true;
  final AudioPlayer _sfxPlayer = AudioPlayer();
  late final AnimationController _flashC = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600));
  bool _sfxOn = true;
  bool _emblemOn = true;
  int _channelIdx = -1;
  bool _streamDown = false;
  String _channelName = '';
  String _channelMood = '';

  @override
  void initState() {
    super.initState();
    checkResolver = _resolveFullCheck;
    tabSwitcher = (i) {
      if (mounted) setState(() => _tab = i);
    };
    libraryProvider = () => _checks;
    summariesProvider = () => _summaries;
    correctionsProvider = () => _corrections;
    _loadChecks();
    _loadSummaries();
    _loadCorrections();
    _flushOutbox();
    _loadRequests();
    _lightTicker = createTicker(_tickLight)..start();
    WidgetsBinding.instance.addObserver(this);
    _cacheClipboard();
    _initSharing();
    _initDeepLinks();
    _initMusic();
    _restoreOverlay();
    FlutterOverlayWindow.overlayListener.listen((event) async {
      if (event == 'heal_resized') {
        // The overlay's size heal just resized its window; a resize
        // can re-anchor the window to centre-right gravity and
        // discard the spot (the intermittent wrong wake on the
        // toggle path, v0.9.30). Answer with a fresh assertion so
        // the placement move is the last write.
        if (mounted) {
          final dpr = MediaQuery.of(context).devicePixelRatio;
          final screenHeight = MediaQuery.of(context).size.height;
          final screenWidth = MediaQuery.of(context).size.width;
          await assertShieldOverlaySpot(
              dpr: dpr, screenWidth: screenWidth, screenHeight: screenHeight);
        }
      } else if (event == 'overlay_off') {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('overlay_on', false);
      } else if (event == 'overlay_filed') {
        _loadRequests();
      }
    });
  }

  // App Links (v0.9.29): a shieldoflight.net/check/<n> or /bait/<n>
  // link that opens the app should land on the record it names, not
  // on the front door. MainActivity hands over the launching link and
  // forwards later ones (the activity is singleTop); the manifest
  // carries the autoVerify intent-filter. Two honest caveats: this is
  // staged and device-unverified, and until the site publishes
  // /.well-known/assetlinks.json with the release certificate's
  // fingerprint, Android shows an app chooser for these links instead
  // of opening the Shield directly.
  static const _deepLinkChannel = MethodChannel('shield/deeplinks');

  // Home-screen widget (v0.9.30, device-proven in the .30 pass;
  // latest-verdict block added v0.9.32): after each library refresh
  // the Dart side hands the live counts line and the latest claim —
  // its text, display verdict, confidence and number — to
  // MainActivity over this channel; the activity writes them as
  // JSON into the app's files directory, where
  // ShieldWidgetProvider reads them.
  static const _widgetChannel = MethodChannel('shield/widget');

  Future<void> _syncWidgetData() async {
    try {
      final counts =
          '${_checks.length} claims checked \u00b7 ${_summaries.length} spoils \u00b7 ${_corrections.length} correction${_corrections.length == 1 ? '' : 's'} on the record';
      var latest = '';
      var latestClaim = '';
      var latestMeta = '';
      var latestNumber = 0;
      if (_checks.isNotEmpty) {
        var top = _checks.first;
        for (final c in _checks) {
          if (c.number > top.number) top = c;
        }
        latest =
            'Claim #${top.number} \u2014 ${displayVerdict(top.verdict, top.form)}';
        latestClaim = top.claim;
        latestMeta =
            'Claim #${top.number} \u00b7 ${displayVerdict(top.verdict, top.form)} \u00b7 ${top.confidencePct}% confidence';
        latestNumber = top.number;
      }
      await _widgetChannel.invokeMethod(
          'updateWidget',
          jsonEncode({
            'counts': counts,
            'latest': latest,
            'latestClaim': latestClaim,
            'latestMeta': latestMeta,
            'latestNumber': latestNumber
          }));
    } catch (_) {
      // No native side answering (an older build, or the channel not
      // wired): the widget simply keeps whatever it last showed.
    }
  }

  Future<void> _initDeepLinks() async {
    _deepLinkChannel.setMethodCallHandler((call) async {
      if (call.method == 'onLink') {
        final link = call.arguments as String?;
        if (link != null && link.isNotEmpty) _openDeepLink(link);
      }
    });
    try {
      final initial =
          await _deepLinkChannel.invokeMethod<String>('getInitialLink');
      if (initial != null && initial.isNotEmpty) _openDeepLink(initial);
    } catch (_) {
      // No native side answering (an older build): links just open
      // the app, as they always have.
    }
  }

  Future<void> _openDeepLink(String link) async {
    final uri = Uri.tryParse(link);
    if (uri == null || uri.host != 'shieldoflight.net') return;
    final seg = uri.pathSegments;
    if (seg.length != 2) return;
    final n = int.tryParse(seg[1]);
    if (n == null) return;
    // Give the library a brief chance to arrive (bundled snapshot
    // first, then the index). If it never does, the app opens
    // normally and the link is simply dropped.
    for (var i = 0; i < 16 && mounted; i++) {
      if (_libraryPrimed && (_checks.isNotEmpty || _summaries.isNotEmpty)) {
        break;
      }
      await Future.delayed(const Duration(milliseconds: 250));
    }
    if (!mounted) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    if (seg[0] == 'check') {
      Check? target;
      for (final c in _checks) {
        if (c.number == n) {
          target = c;
          break;
        }
      }
      if (target == null) {
        final r = checkResolver;
        if (r != null) target = await r(n);
      }
      final t = target;
      if (t == null || !mounted) return;
      if (_tab != 0) setState(() => _tab = 0);
      await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => CheckDetailPage(check: t)));
    } else if (seg[0] == 'bait') {
      BaitSummary? target;
      for (final sm in _summaries) {
        if (sm.id == n) {
          target = sm;
          break;
        }
      }
      final t = target;
      if (t == null || !mounted) return;
      if (_tab != 0) setState(() => _tab = 0);
      await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => _SummaryDetailPage(summary: t)));
    }
  }

  Ticker? _lightTicker;
  int _lastLightMs = 0;

  // Ghost mitigation (staged 0.9.53, 2026-12-23): the filing
  // page's black lower half recurred on 0.9.52 after long pocket
  // idle with the app already open, then resume; rotation
  // repaints whole. First sighting 0.9.47 (2026-12-21), absent
  // .48-.51. Tam, 2026-12-23 01:02 EST: "the ghost, black
  // portion seems to match keyboard footprint." Mechanism is a
  // GUESS until device proof: keyboard was likely up when the
  // app was backgrounded; on resume the surface is recreated
  // but the old keyboard/inset region is left unpainted (pure
  // black, nav dimmed with it — content intact), or viewInsets
  // goes stale across the backgrounding. Mitigation: force a
  // full rebuild + repaint of the shell (a) on resume, once
  // post-frame and again after the recreated surface settles,
  // and (b) whenever the keyboard inset collapses to zero
  // (didChangeMetrics), which covers dismiss-after-resume.
  // State is preserved (no key change — filing text survives).
  // Proof needed, both variants: (1) filing page, tap field so
  // keyboard is up, pocket/background 30+ min, resume, dismiss
  // keyboard, check paint; (2) keyboard already dismissed
  // before pocketing, same idle, resume, check paint. Repeat.
  // UPDATE 2026-12-30: the ghost survived this in full active use
  // (file, switch apps, type in Instagram, return) and the guess
  // was wrong — it is Flutter's stale keyboard inset
  // (flutter#191156), not paint damage. The real defence is
  // _StaleKeyboardInsetGuard + KeyboardInsetsFix.kt; this repaint
  // stays as harmless belt-and-braces until that is device-proven,
  // then it can go.
  double _lastKeyboardInset = 0;

  @override
  void didChangeMetrics() {
    final view = View.of(context);
    final inset = view.viewInsets.bottom / view.devicePixelRatio;
    final collapsed = _lastKeyboardInset > 0 && inset == 0;
    _lastKeyboardInset = inset;
    if (collapsed) _forceFullRepaint();
  }

  void _forceFullRepaint() {
    void repaint() {
      if (!mounted) return;
      setState(() {});
      context.findRenderObject()?.markNeedsPaint();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => repaint());
    Future<void>.delayed(const Duration(milliseconds: 400), repaint);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _forceFullRepaint();
      _cacheClipboard();
      _onResume();
      _rescueOverlaySpot();
    }
    if (state == AppLifecycleState.paused) {
      _captureOverlaySpot();
    }
    if (state == AppLifecycleState.detached) {
      // The main app is closing, so the hovering icons close with it
      // (Tam, 2026-12-15). The persisted toggle is deliberately left
      // on: the icons return the next time the app is opened.
      _captureOverlaySpot();
      FlutterOverlayWindow.closeOverlay();
    }
  }

  /// Android lets an app read the clipboard only while it is in the
  /// foreground - the overlay can never do it reliably. So the app
  /// remembers the latest copied text whenever it is foregrounded, and
  /// the overlay pre-fills from that memory (same private storage).
  Future<void> _cacheClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = (data?.text ?? '').trim();
      if (text.isNotEmpty && text.length <= 2000) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('clip_cache', text);
        await prefs.setInt(
            'clip_cache_ts', DateTime.now().millisecondsSinceEpoch);
      }
    } catch (_) {}
  }

  void _tickLight(Duration elapsed) {
    if (elapsed.inMilliseconds - _lastLightMs < 33) return;
    _lastLightMs = elapsed.inMilliseconds;
    final t = elapsed.inMilliseconds / 1000.0;
    final x = 0.5 + 0.42 * math.sin(t * 0.10 + 1.3 * math.sin(t * 0.023));
    final y = 0.38 + 0.30 * math.sin(t * 0.073 + 2.1 * math.sin(t * 0.019));
    orbitLight.value =
        Offset(x.clamp(0.03, 0.97).toDouble(), y.clamp(0.04, 0.96).toDouble());
  }

  // Stale-enrichment guard (2026-12-23, Claim #066 device miss): a
  // full record cached on device BEFORE a translation was backfilled
  // must never overwrite a copy that carries one. Install-over keeps
  // SharedPreferences, and _saveFullCache persists bundled bodies
  // alongside fetched ones — so without this, the .51-era body of
  // #066 (no translation) silently replaced the .52 bundled body
  // (with translation) at startup, and the "Lire en français" toggle
  // never appeared even though the APK carried it. Summaries were
  // immune: they travel whole in the fresh index.
  bool _wouldLoseTranslation(Check? existing, Check incoming) =>
      existing?.translation != null && incoming.translation == null;

  Future<void> _loadChecks() async {
    final raw = await rootBundle.loadString('assets/checks.json');
    final decoded = jsonDecode(raw) as List;
    final list = decoded
        .map((j) => Check.tryFromJson(j as Map<String, dynamic>))
        .whereType<Check>()
        .toList();
    for (final c in list) {
      if (c.number > _maxCheckSeen) _maxCheckSeen = c.number;
      _full[c.number] = c;
    }
    for (final j in decoded) {
      final m = j as Map<String, dynamic>;
      final n = m['number'];
      if (n is int) _fullBodies[n] = jsonEncode(m);
    }
    if (mounted) setState(() => _checks = list);
    // The bundled light index is the offline seed (v0.9.33; device
    // finding D14 on the v0.9.32 pass): every claim's headline rides
    // in assets/index.json, so a fresh offline install lists the
    // whole library. The full records above cover the newest 50;
    // older claims list as light entries and their full records
    // resolve on open when a connection allows. Before this, the
    // bundled index was never applied at startup, so claims beyond
    // the full-record cap were simply absent offline.
    try {
      final bundledIndex =
          await rootBundle.loadString('assets/index.json');
      _applyIndex(bundledIndex);
    } catch (_) {}
    // Then the freshest copies we have: the cached index and any full
    // records fetched on earlier opens, then a live refresh.
    final prefs = await SharedPreferences.getInstance();
    final cachedIndex = prefs.getString('library_index_cache');
    if (cachedIndex != null) {
      _applyIndex(cachedIndex);
    } else {
      final cached = prefs.getString('library_cache');
      if (cached != null) _applyLibrary(cached);
    }
    final cachedFulls = prefs.getString('library_full_cache');
    if (cachedFulls != null) {
      try {
        final map = jsonDecode(cachedFulls) as Map<String, dynamic>;
        map.forEach((k, v) {
          final n = int.tryParse(k);
          if (n != null && v is String) {
            final c =
                Check.tryFromJson(jsonDecode(v) as Map<String, dynamic>);
            if (c != null && !_wouldLoseTranslation(_full[n], c)) {
              _fullBodies[n] = v;
              _full[n] = c;
            }
          }
        });
      } catch (_) {}
    }
    _refreshLibrary();
  }

  Future<void> _loadSummaries() async {
    final raw = await rootBundle.loadString('assets/summaries.json');
    final list = (jsonDecode(raw) as List)
        .map((j) => BaitSummary.fromJson(j as Map<String, dynamic>))
        .toList();
    for (final s in list) {
      if (s.id > _maxSummarySeen) _maxSummarySeen = s.id;
    }
    if (mounted) setState(() => _summaries = list);
  }

  Future<void> _loadCorrections() async {
    try {
      final raw = await rootBundle.loadString('assets/corrections.json');
      final list = (jsonDecode(raw) as List)
          .map((j) => CorrectionEntry.fromJson(j as Map<String, dynamic>))
          .toList();
      if (mounted) setState(() => _corrections = list);
    } catch (_) {}
  }

  // The library lives on the Shield's public data feed: new checks and
  // refreshed verdicts appear in the app on their own. The bundled copy
  // (and the on-device cache) keep the app whole when offline.
  void _applyLibrary(String raw, {bool live = false}) {
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final checks = (j['checks'] as List)
          .map((e) => Check.tryFromJson(e as Map<String, dynamic>))
          .whereType<Check>()
          .toList();
      final summaries = (j['summaries'] as List)
          .map((e) => BaitSummary.fromJson(e as Map<String, dynamic>))
          .toList();
      final rawCorrections = j['corrections'];
      final corrections = rawCorrections is List
          ? rawCorrections
              .map((e) =>
                  CorrectionEntry.fromJson(e as Map<String, dynamic>))
              .toList()
          : null;
      var newVerdict = false;
      for (final c in checks) {
        if (c.number > _maxCheckSeen) {
          _maxCheckSeen = c.number;
          newVerdict = true;
        }
      }
      for (final s in summaries) {
        if (s.id > _maxSummarySeen) {
          _maxSummarySeen = s.id;
          newVerdict = true;
        }
      }
      // Same stale-enrichment guard as the cached-fulls load: a
      // cached whole-library copy from before a translation existed
      // must not replace a bundled copy that carries it (the live
      // fallback fetch always carries it, so this only bites cache).
      for (var i = 0; i < checks.length; i++) {
        final c = checks[i];
        if (_wouldLoseTranslation(_full[c.number], c)) {
          checks[i] = _full[c.number]!;
        } else {
          _full[c.number] = c;
        }
      }
      if (mounted) {
        setState(() {
          _checks = checks;
          _summaries = summaries;
          if (corrections != null) _corrections = corrections;
        });
      }
      // A verdict landing is the music's cue — but never during the
      // startup sequence, which already deals its own fresh track.
      if (live && _libraryPrimed && newVerdict && _musicOn) {
        _playRandom(announce: false);
      }
      if (live && _libraryPrimed && newVerdict && _sfxOn) {
        _playVerdictSound();
      }
      if (live && _libraryPrimed && newVerdict) {
        verdictLandings.value++;
        _runVerdictFlash();
      }
      _reconcileRequests();
    } catch (_) {}
  }

  // Paged library (2026-12-19): the refresh reads the light index —
  // every claim's headline fields, the full summaries, the corrections
  // — instead of the whole library. Full claim records are fetched one
  // at a time when a reader opens them (_resolveFullCheck).
  void _applyIndex(String raw, {bool live = false}) {
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      if (j['outcomes'] is Map) {
        calibrationOutcomes =
            Map<String, dynamic>.from(j['outcomes'] as Map);
      }
      final claims = (j['claims'] as List)
          .map((e) => Check.tryLightFromJson(e as Map<String, dynamic>))
          .whereType<Check>()
          .toList();
      final summaries = (j['summaries'] as List)
          .map((e) => BaitSummary.fromJson(e as Map<String, dynamic>))
          .toList();
      final rawCorrections = j['corrections'];
      final corrections = rawCorrections is List
          ? rawCorrections
              .map((e) =>
                  CorrectionEntry.fromJson(e as Map<String, dynamic>))
              .toList()
          : null;
      var newVerdict = false;
      for (final c in claims) {
        if (c.number > _maxCheckSeen) {
          _maxCheckSeen = c.number;
          newVerdict = true;
        }
      }
      for (final s in summaries) {
        if (s.id > _maxSummarySeen) {
          _maxSummarySeen = s.id;
          newVerdict = true;
        }
      }
      if (mounted) {
        setState(() {
          _checks = claims;
          _summaries = summaries;
          if (corrections != null) _corrections = corrections;
        });
      }
      // The landing ceremony keys off the index's max numbers exactly
      // as it did off the whole library's.
      if (live && _libraryPrimed && newVerdict && _musicOn) {
        _playRandom(announce: false);
      }
      if (live && _libraryPrimed && newVerdict && _sfxOn) {
        _playVerdictSound();
      }
      if (live && _libraryPrimed && newVerdict) {
        verdictLandings.value++;
        _runVerdictFlash();
      }
      _reconcileRequests();
    } catch (_) {}
  }

  Future<Check?> _resolveFullCheck(int number,
      {bool expectTranslation = false}) async {
    final have = _full[number];
    // A cached full record is served as-is EXCEPT when the index
    // says this filing was non-English and the cached copy carries
    // no translation: that copy predates the backfill (Claim #066,
    // 2026-12-23) and is re-fetched. This also covers a future
    // genuinely-French claim older than the bundled newest-50,
    // whose only on-device copy could be a stale cache entry.
    if (have != null &&
        (!expectTranslation || have.translation != null)) {
      return have;
    }
    try {
      final resp = await http
          .get(Uri.parse('$kLibraryClaimBase$number.json'))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return have;
      final c =
          Check.tryFromJson(jsonDecode(resp.body) as Map<String, dynamic>);
      if (c == null) return have;
      if (!_wouldLoseTranslation(have, c)) {
        _full[number] = c;
        _fullBodies[number] = resp.body;
        _saveFullCache();
        return c;
      }
      return have;
    } catch (_) {
      return have;
    }
  }

  Future<void> _saveFullCache() async {
    try {
      final nums = _fullBodies.keys.toList()..sort();
      final keep = nums.length > 50 ? nums.sublist(nums.length - 50) : nums;
      final out = <String, String>{for (final n in keep) '$n': _fullBodies[n]!};
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('library_full_cache', jsonEncode(out));
    } catch (_) {}
  }

  Future<bool> _refreshLibrary() async {
    var applied = false;
    try {
      final resp = await http
          .get(Uri.parse(kLibraryIndexUrl))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        _applyIndex(resp.body, live: true);
        applied = true;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('library_index_cache', resp.body);
      }
    } catch (_) {}
    if (!applied) {
      // Fallback: if the read-model routes are unreachable, the
      // canonical whole library still serves — the path every version
      // up to 0.9.27 used.
      try {
        final resp = await http
            .get(Uri.parse(kLibraryUrl))
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode == 200) {
          _applyLibrary(resp.body, live: true);
          applied = true;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('library_cache', resp.body);
        }
      } catch (_) {}
    }
    _libraryPrimed = true;
    _syncWidgetData();
    return applied;
  }

  // Personal-list armour (2026-12-23, empty-lists incident: Your
  // requests + Your catches empty since .52; storage key/shape were
  // unchanged, so the suspect paths are a parse throw leaving
  // _requests empty followed by a save overwriting the stored list,
  // or a data wipe). Rules now: parse per-entry tolerantly, keep a
  // last-non-empty backup, restore from it if the main key is
  // empty, and never overwrite a non-empty stored list with an
  // empty in-memory one except on explicit user removal.
  List<FiledRequest> _parseRequests(List<String> raw) {
    final out = <FiledRequest>[];
    for (final e in raw) {
      try {
        final j = jsonDecode(e);
        if (j is Map<String, dynamic>) out.add(FiledRequest.fromJson(j));
      } catch (_) {
        // One bad entry is skipped, never fatal to the list.
      }
    }
    return out;
  }

  Future<void> _loadRequests() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    var raw = prefs.getStringList('my_requests') ?? [];
    if (raw.isEmpty) {
      final backup = prefs.getStringList('my_requests_backup') ?? [];
      if (backup.isNotEmpty) {
        raw = backup;
        await prefs.setStringList('my_requests', raw);
      }
    } else {
      await prefs.setStringList('my_requests_backup', raw);
    }
    final parsed = _parseRequests(raw);
    if (mounted) {
      setState(() => _requests = parsed);
      _reconcileRequests();
    }
  }

  Future<void> _saveRequests({bool allowEmpty = false}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final stored = prefs.getStringList('my_requests') ?? [];
    if (_requests.isEmpty && stored.isNotEmpty && !allowEmpty) {
      // Refuse to erase: reload instead of overwriting.
      _requests = _parseRequests(stored);
      if (mounted) setState(() {});
      return;
    }
    final encoded =
        _requests.map((r) => jsonEncode(r.toJson())).toList();
    await prefs.setStringList('my_requests', encoded);
    if (encoded.isNotEmpty) {
      await prefs.setStringList('my_requests_backup', encoded);
    }
  }

  Future<void> _initMusic() async {
    _player.onPlayerComplete.listen((_) {
      if (_musicOn) _playRandom(announce: false);
    });
    final prefs = await SharedPreferences.getInstance();
    final on = prefs.getBool('music_on') ?? true;
    _sfxOn = prefs.getBool('verdict_sfx_on') ?? true;
    final emblemOn = prefs.getBool('emblem_on') ?? true;
    // A fresh random track on every app start: seed the exclusion with
    // the track that was playing when the app was last closed, so the
    // first pick of a new session is never that one again.
    final last = prefs.getInt('last_track_idx');
    if (last != null && last >= 0 && last < kMusicChannels.length) {
      _channelIdx = last;
    }
    if (mounted) {
      setState(() {
        _musicOn = on;
        _emblemOn = emblemOn;
      });
    }
    emblemMusicOn.value = on;
    if (on) _playRandom(announce: false);
  }

  Future<void> _playChannel(int i) async {
    final ch = kMusicChannels[i];
    emblemBpm.value = ch.bpm;
    if (ch.asset != null) {
      await _player.play(AssetSource(ch.asset!));
    } else {
      // Streams come from the Shield's own music shelf
      // (shieldoflight.net/music, 2026-12-20, .36): incompetech's
      // slow server could not start a track inside the old 2.5 s
      // window, so one stall latched the whole session onto the two
      // bundled tracks even online. The window is 8 s now, and only
      // three consecutive stalls mark streams down for the session.
      try {
        await _player.play(UrlSource(ch.url)).timeout(
            const Duration(seconds: 8),
            onTimeout: () => throw Exception('stream stalled'));
        _streamFails = 0;
      } catch (_) {
        _streamFails++;
        if (_streamFails >= 3) _streamDown = true;
        rethrow;
      }
    }
    await _player.setVolume(0.45);
  }

  // Shelf reachability (2026-12-20, .38 \u2014 the G10 fix): the
  // stream latch used to survive connectivity changes both ways, so
  // after an offline stretch the rotation stayed on the bundled pair
  // until music was toggled off and on, and an offline skip could
  // stall on a dead stream. A tiny probe (cached 20 s) now decides
  // the pool on every pick: unreachable means the bundled pair only,
  // and reachable clears the latch, so the full shelf comes back on
  // its own when the connection does.
  bool? _shelfOk;
  DateTime? _shelfProbedAt;

  Future<bool> _shelfReachable() async {
    final at = _shelfProbedAt;
    if (_shelfOk != null &&
        at != null &&
        DateTime.now().difference(at) < const Duration(seconds: 20)) {
      return _shelfOk!;
    }
    var ok = false;
    try {
      final resp = await http
          .get(Uri.parse(kLibraryIndexUrl))
          .timeout(const Duration(seconds: 3));
      ok = resp.statusCode == 200;
    } catch (_) {}
    _shelfOk = ok;
    _shelfProbedAt = DateTime.now();
    return ok;
  }

  Future<void> _playRandom({bool announce = true}) async {
    final reachable = await _shelfReachable();
    if (reachable && _streamDown) {
      _streamDown = false;
      _streamFails = 0;
    }
    final pool = <int>[
      for (var j = 0; j < kMusicChannels.length; j++)
        if ((reachable && !_streamDown) || kMusicChannels[j].asset != null) j
    ];
    var i = pool[math.Random().nextInt(pool.length)];
    if (pool.length > 1) {
      while (i == _channelIdx) {
        i = pool[math.Random().nextInt(pool.length)];
      }
    }
    _channelIdx = i;
    try {
      await _player.stop();
      await _playChannel(i);
    } catch (_) {
      // The stream failed - offline, most likely. Fall back to one of
      // the bundled channels: they live inside the app, so the music
      // never depends on the network (Tam, 2026-12-17).
      final bundled = <int>[
        for (var j = 0; j < kMusicChannels.length; j++)
          if (kMusicChannels[j].asset != null && j != i) j
      ];
      if (bundled.isNotEmpty) {
        _channelIdx = bundled[math.Random().nextInt(bundled.length)];
        try {
          await _playChannel(_channelIdx);
        } catch (_) {}
      }
    }
    if (mounted) {
      setState(() {
        _channelName = kMusicChannels[_channelIdx].name;
        _channelMood = kMusicChannels[_channelIdx].mood;
      });
      SharedPreferences.getInstance()
          .then((p) => p.setInt('last_track_idx', _channelIdx));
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
      emblemMusicOn.value = false;
      await prefs.setBool('music_on', false);
    } else {
      if (mounted) setState(() => _musicOn = true);
      emblemMusicOn.value = true;
      await prefs.setBool('music_on', true);
      _streamDown = false; // a fresh start re-tries the streams
      _playRandom();
    }
  }

  void _runVerdictFlash() {
    if (!mounted) return;
    _flashC.forward(from: 0);
  }

  Future<void> _playVerdictSound() async {
    try {
      await _sfxPlayer.stop();
      await _sfxPlayer.play(AssetSource('sounds/verdict-landing.mp3'));
      await _sfxPlayer.setVolume(0.9);
    } catch (_) {}
  }

  Future<void> _toggleSfx() async {
    final prefs = await SharedPreferences.getInstance();
    if (_sfxOn) {
      if (mounted) setState(() => _sfxOn = false);
      await prefs.setBool('verdict_sfx_on', false);
    } else {
      if (mounted) setState(() => _sfxOn = true);
      await prefs.setBool('verdict_sfx_on', true);
      // Switching the sound on previews the whole landing ceremony,
      // not just the audio (Tam, 2026-12-18).
      _playVerdictSound();
      verdictLandings.value++;
      _runVerdictFlash();
    }
  }

  // Animation toggle (Tam, 2026-12-19): hide/show the Library
  // header's living emblem, for screen estate. Sits in the AppBar
  // beside the sound controls; persisted like them.
  Future<void> _toggleEmblem() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) setState(() => _emblemOn = !_emblemOn);
    await prefs.setBool('emblem_on', _emblemOn);
  }

  /// Remember where the bubble is sitting right now, so the
  /// next show - above all the first show after an install-over
  /// update recreates the window - puts it back there instead of
  /// at the fixed spec spot (device finding, .41 session). The
  /// restore clamps what this saves, so even a spot captured
  /// mid-loss comes back grabbable.
  /// The spot rescue, run whenever the app comes to the front:
  /// if the bubble is supposed to be up and its window exists,
  /// capture where it sits, then move it to the clamped target.
  /// A bubble dragged off an edge (the plugin never clamps a
  /// drag vertically) is pulled back half-showing by this alone.
  /// Move-only, never a resize: an open overlay panel must not
  /// be shrunk by the app resuming. v0.9.42 ran the restore
  /// only at cold start, so a warm reopen never rescued a
  /// bubble lost off the top edge (device finding, .42 session).
  /// Lost = the icons are gone, not merely the window's
  /// edge. The first band test (|y| past half the screen)
  /// read a fully-lost bubble as in band on device - the
  /// field record showed (0, -383) on a 360x780 screen,
  /// where the icons had already left while the window's
  /// empty tail still overlapped (v0.9.44 session,
  /// 2026-12-20). Lost now means the window's centre is
  /// within one bubble height (64) of the edge; the spec
  /// spot and a corner-parked bubble stay in band.
  bool _spotLost(OverlayPosition pos, Size size) =>
      pos.y < -size.height / 2 + 64 ||
      pos.y > size.height / 2 - 64 ||
      pos.x < -32 ||
      pos.x > size.width - 32;

  Future<void> _rescueOverlaySpot() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool('overlay_on') ?? false)) return;
      if (!await FlutterOverlayWindow.isActive()) return;
      final pos = await _captureOverlaySpot();
      if (!mounted) return;
      final dpr = MediaQuery.of(context).devicePixelRatio;
      final size = MediaQuery.of(context).size;
      if (pos != null) {
        if (_spotLost(pos, size)) {
          // Do not negotiate with the wedged window: close
          // it and let a fresh one be born at the clamped
          // target through the creation path.
          try {
            await FlutterOverlayWindow.closeOverlay();
          } catch (_) {}
          await Future.delayed(const Duration(milliseconds: 250));
          if (!mounted) return;
          await showShieldOverlay(context);
          return;
        }
      }
      await FlutterOverlayWindow.moveOverlay(
          await overlaySpotTarget(size.width, size.height, dpr));
      // v0.9.47: no delayed repeat — a timed re-assert fights
      // the user's first drag after a rescue (.46 finding 2).
    } catch (_) {}
  }

  Future<OverlayPosition?> _captureOverlaySpot() => captureOverlaySpot();

  Future<void> _restoreOverlay() async {
    // Captured before any await, for the spot re-assertion below.
    final dpr = MediaQuery.of(context).devicePixelRatio;
    final screenHeight = MediaQuery.of(context).size.height;
    final screenWidth = MediaQuery.of(context).size.width;
    final prefs = await SharedPreferences.getInstance();
    // The overlay isolate writes overlay_on itself now (see
    // _close()); this isolate's cached store may predate that
    // write, so re-read from disk before judging the toggle.
    await prefs.reload();
    if (!(prefs.getBool('overlay_on') ?? false)) return;
    if (!await FlutterOverlayWindow.isPermissionGranted()) return;
    if (!mounted) return;
    if (await FlutterOverlayWindow.isActive()) {
      // Already up — but possibly at a stale spot: after an
      // install-over update the window can survive or be recreated
      // where it last sat, hiding the Settings toggle, and this
      // early return meant nothing ever re-asserted the spot
      // until an off/on cycle (device FAIL, v0.9.30, 2026-12-19).
      // Capture the spot it already sits at BEFORE the
      // re-assert below - that spot is the user's, and the
      // assert now targets the saved spot, so the pair keeps
      // the bubble exactly where it was left.
      final pos = await _captureOverlaySpot();
      if (pos != null &&
          _spotLost(pos, Size(screenWidth, screenHeight))) {
        try {
          await FlutterOverlayWindow.closeOverlay();
        } catch (_) {}
        await Future.delayed(const Duration(milliseconds: 250));
        if (mounted) await showShieldOverlay(context);
        return;
      }
      // Re-assert size + spot in place; no toggle needed.
      await assertShieldOverlaySpot(
          dpr: dpr, screenWidth: screenWidth, screenHeight: screenHeight);
      return;
    }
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
      _tab = 2;
      if (prefill.isNotEmpty) _sharedLink = prefill;
    });
  }

  void _openClaim({String prefill = ''}) {
    setState(() {
      _tab = 1;
      if (prefill.isNotEmpty) _sharedText = prefill;
    });
  }

  Future<void> _onResume() async {
    await _loadRequests(); // pick up anything filed from the app panel
    await _flushOutbox(); // send anything queued while offline
    _refreshLibrary(); // a verdict may have landed while we were away
  }

  Future<void> _fileRequest(String claim,
      {bool queued = false, String? fid}) async {
    setState(() => _requests.insert(
        0,
        FiledRequest(claim, DateTime.now().toIso8601String().substring(0, 10),
            queued: queued, fid: fid)));
    await _saveRequests();
  }

  Future<void> _removeRequest(FiledRequest r) async {
    final i = _requests.indexWhere(
        (x) => x.claim == r.claim && x.filedAt == r.filedAt);
    if (i < 0) return;
    final wasQueued = _requests[i].queued;
    setState(() => _requests.removeAt(i));
    await _saveRequests(allowEmpty: true);
    if (wasQueued) {
      // A queued row is a promise the outbox still holds: removing
      // the row drops the unsent filing with it, so a removal made
      // before reconnecting is honoured (Tam, 2026-12-21). The
      // flush matches entries by label, so the drop does the same.
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final raw = prefs.getStringList('outbox') ?? [];
      final kept = <String>[];
      var dropped = false;
      for (final e in raw) {
        if (!dropped) {
          try {
            final j = jsonDecode(e) as Map<String, dynamic>;
            if (j['label'] == r.claim) {
              dropped = true;
              continue;
            }
          } catch (_) {}
        }
        kept.add(e);
      }
      if (dropped) await prefs.setStringList('outbox', kept);
    }
  }

  // Send whatever the offline outbox is holding; unmark the matching
  // Your requests entries either way (sent, or refused on retry — a
  // refusal closes the entry as not filed, with the server's reason).
  Future<void> _flushOutbox() async {
    if (_requests.isEmpty) await _loadRequests();
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getStringList('outbox') ?? [];
    if (raw.isEmpty) return;
    final remaining = <String>[];
    var touched = false;
    for (final e in raw) {
      Map<String, dynamic> j;
      try {
        j = jsonDecode(e) as Map<String, dynamic>;
      } catch (_) {
        continue;
      }
      final (status, serverError, filingId) =
          await postIntakeStatus(j['kind'], j['text'], j['email']);
      if (status == 0) {
        remaining.add(e);
        continue;
      }
      final label = j['label'] as String;
      for (var i = 0; i < _requests.length; i++) {
        if (_requests[i].claim == label && _requests[i].queued) {
          // A refusal on retry closes the row as not filed, with
          // the server's reason — never leave it awaiting a
          // verdict that will not come (2026-12-20).
          _requests[i] = status == 200
              ? _requests[i].copyWith(queued: false, fid: filingId)
              : _requests[i].copyWith(
                  queued: false,
                  refused: serverError ??
                      'The Shield could not take that filing.');
          touched = true;
          break;
        }
      }
    }
    await prefs.setStringList('outbox', remaining);
    if (touched) {
      await _saveRequests();
      if (mounted) setState(() {});
    }
  }

  // Close the filings loop: when a filed claim's check appears in
  // the library, the request itself shows the verdict (Tam approved
  // 2026-12-15).
  String _normClaim(String x) => x
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  String _normUrl(String u) {
    var x = u.trim().toLowerCase();
    x = x.replaceFirst(RegExp(r'^https?://'), '');
    x = x.replaceFirst(RegExp(r'^www\.'), '');
    final hash = x.indexOf('#');
    if (hash >= 0) x = x.substring(0, hash);
    if (x.endsWith('/')) x = x.substring(0, x.length - 1);
    return x;
  }

  bool _pollingOutcomes = false;

  // Filing outcomes (2026-12-20; generalized 2026-12-21): some
  // rows library reconciliation can never close — a screenshot
  // row holds no claim text or link, and any filing the node
  // resolves without a record (screened out as not-a-claim
  // above all) publishes nothing to match. The node records
  // the filing's outcome against its id; the row asks after it
  // here — at most one ask per row per minute — and closes
  // for good on the answer.
  Future<void> _pollScreenshotOutcomes() async {
    if (_pollingOutcomes) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final due = _requests
        .where((r) =>
            r.fid != null &&
            (r.outcome == null || r.outcome == 'gone') &&
            r.refused == null &&
            r.checkNumber == null &&
            now - r.statusAt > 60000)
        .toList();
    if (due.isEmpty) return;
    _pollingOutcomes = true;
    var changed = false;
    for (final r in due) {
      final i = _requests.indexOf(r);
      if (i < 0) continue;
      _requests[i] = r.copyWith(statusAt: now);
      changed = true;
      try {
        final resp = await http
            .get(
              Uri.parse(
                  'https://intake.shieldoflight.net/status/${r.fid}'),
              headers: {
                'X-App-Key': kAppKey,
                'X-App-Version': kAppVersion,
              },
            )
            .timeout(const Duration(seconds: 6));
        if (resp.statusCode != 200) continue;
        final j = jsonDecode(resp.body) as Map<String, dynamic>;
        if (j['state'] == 'done' && j['result'] == 'published') {
          _requests[i] = _requests[i].copyWith(
              outcome: 'published',
              outcomeNumber: (j['number'] as num?)?.toInt(),
              outcomeKind: j['kind'] as String?);
        } else if (j['state'] == 'done' && j['result'] == 'no-claim') {
          _requests[i] = _requests[i].copyWith(outcome: 'no-claim');
        } else if (j['state'] == 'done' && j['result'] == 'not-a-claim') {
          _requests[i] = _requests[i].copyWith(outcome: 'not-a-claim');
        } else if (j['state'] == 'unknown' && r.outcome == null) {
          // 'unknown' is not an ending (2026-12-20): a young
          // filing may simply be unrecorded yet — the first live
          // web row latched 'gone' three minutes before its
          // outcome was recorded. Only a filing at least two
          // calendar days old closes as 'gone'; a 'gone' row
          // keeps asking, so a late 'done' still upgrades it.
          final filedDay = DateTime.tryParse(r.filedAt);
          if (filedDay != null &&
              DateTime.now().difference(filedDay).inDays >= 2) {
            _requests[i] = _requests[i].copyWith(outcome: 'gone');
          }
        }
      } catch (_) {
        // A failed ask changes nothing; a later pass asks again.
      }
    }
    _pollingOutcomes = false;
    if (changed) {
      await _saveRequests();
      if (mounted) setState(() => _reconcileRequests());
    }
  }

  void _reconcileRequests() {
    if (_requests.isEmpty) return;
    _pollScreenshotOutcomes();
    final byNorm = {for (final c in _checks) _normClaim(c.claim): c};
    // A claim filed as a link only can never equal the check's claim
    // text — the library states the claim in prose. The pipeline lists
    // the filed link among the check's sources, so match on that too.
    final bySourceUrl = <String, Check>{};
    // The filed link itself (labelled "as filed") outranks an ordinary
    // citation: the same cited URL can appear in several checks, and
    // matching a filing to a check that merely cites it would flip the
    // entry to the wrong verdict. First writer wins within each tier,
    // so a shared citation keeps its newest check.
    for (final asFiled in [true, false]) {
      if (asFiled) {
        // Light entries carry the "as filed" source as filedUrl — the
        // tier that outranks ordinary citations (see the note above).
        for (final c in _checks) {
          if (c.filedUrl.isNotEmpty) {
            bySourceUrl.putIfAbsent(_normUrl(c.filedUrl), () => c);
          }
        }
      }
      for (final c in _full.values) {
        for (final s in c.sources) {
          final u = s['url'] ?? '';
          if (u.isEmpty) continue;
          if ((s['label'] ?? '').toLowerCase().contains('as filed') !=
              asFiled) {
            continue;
          }
          bySourceUrl.putIfAbsent(_normUrl(u), () => c);
        }
      }
    }
    final byUrl = {
      for (final b in _summaries)
        if (b.url.isNotEmpty) _normUrl(b.url): b
    };
    var changed = false;
    for (var i = 0; i < _requests.length; i++) {
      final r = _requests[i];
      if (r.refused != null) continue; // a refused filing's loop is closed
      if (r.outcome == 'not-a-claim' || r.outcome == 'no-claim') {
        continue; // closed by the status signal — no record is coming
      }
      if (r.outcome == 'published' &&
          r.outcomeKind == 'summary' &&
          r.outcomeNumber != null &&
          r.summaryId == null) {
        // The status signal said this clickbait filing published
        // as Summary #N; close the row against that summary.
        final self =
            _summaries.where((b) => b.id == r.outcomeNumber).toList();
        if (self.isNotEmpty) {
          _requests[i] = r.copyWith(
              verdict: self.first.verdict, summaryId: self.first.id);
          changed = true;
        }
        continue;
      }
      if (r.outcome == 'published' &&
          r.outcomeNumber != null &&
          r.checkNumber == null) {
        // The status signal said this screenshot published as
        // Claim #N; close the row with that record's own verdict
        // once the library carries it.
        final self =
            _checks.where((c) => c.number == r.outcomeNumber).toList();
        if (self.isNotEmpty) {
          final c = self.first;
          _requests[i] = r.copyWith(
              verdict: displayVerdict(c.verdict, c.form),
              confidencePct: c.hasConfidence ? c.confidencePct : null,
              clearConfidence: !c.hasConfidence,
              checkNumber: c.number);
          changed = true;
        }
        continue;
      }
      if (r.claim.startsWith('\u{1F50D}')) {
        // A clickbait filing closes its loop when its summary publishes:
        // matched by the link exactly as filed (Tam, 2026-12-15).
        final link = r.claim.replaceFirst('\u{1F50D} Clickbait summary: ', '');
        if (r.summaryId != null) {
          // A closed row trusts its stored number — but the shelf can
          // be renumbered (2026-12-21: a removal moved #014 to #013
          // and orphaned a closed row's label and tap, .49 case N2).
          // Healthy only if the summary at that number is this row's
          // own link; a summary with no recorded link cannot be
          // judged, so its number is trusted. Otherwise re-resolve
          // by link below; if the loaded shelf holds no such summary
          // at all, un-close the row — the web's rows never stored a
          // number, and they never point at a ghost.
          final at = _summaries.where((b) => b.id == r.summaryId).toList();
          if (at.isNotEmpty &&
              (at.first.url.isEmpty ||
                  _normUrl(at.first.url) == _normUrl(link))) {
            continue;
          }
          var healed = byUrl[_normUrl(link)];
          if (healed == null) {
            final host =
                Uri.tryParse(link)?.host.replaceFirst('www.', '') ?? '';
            if (host.isNotEmpty) {
              final same = _summaries
                  .where((x) =>
                      x.source.toLowerCase().replaceFirst('www.', '') == host)
                  .toList();
              if (same.length == 1) healed = same.first;
            }
          }
          if (healed != null) {
            _requests[i] =
                r.copyWith(verdict: healed.verdict, summaryId: healed.id);
            changed = true;
          } else if (_summaries.isNotEmpty) {
            _requests[i] = r.copyWith(clearSummary: true);
            changed = true;
          }
          continue;
        }
        var b = byUrl[_normUrl(link)];
        if (b == null) {
          // Fallback: a summary published without its filed link can
          // still close the loop when exactly one summary comes from
          // the filed link's host (its recorded source).
          final host =
              Uri.tryParse(link)?.host.replaceFirst('www.', '') ?? '';
          if (host.isNotEmpty) {
            final same = _summaries
                .where((x) =>
                    x.source.toLowerCase().replaceFirst('www.', '') == host)
                .toList();
            if (same.length == 1) b = same.first;
          }
        }
        if (b != null) {
          _requests[i] = r.copyWith(verdict: b.verdict, summaryId: b.id);
          changed = true;
        }
        continue;
      }
      if (r.checkNumber != null) {
        // Finding A repair (2026-12-20): a row closed against a
        // prior-check record may carry a stored 0% from before
        // hasConfidence reached this surface; the record has no
        // confidence, so the row must not print one.
        if (r.confidencePct != null) {
          final self =
              _checks.where((c) => c.number == r.checkNumber).toList();
          if (self.isNotEmpty && !self.first.hasConfidence) {
            _requests[i] = r.copyWith(clearConfidence: true);
            changed = true;
          }
        }
        continue;
      }
      if (r.refreshOf != null) {
        // A re-check request closes its loop only when the refreshed
        // check publishes — matched by refreshOf, never by the claim
        // text (the original check carries the identical text and
        // would steal the match). The refreshed check must also be
        // dated on or after the day the re-check was requested, so an
        // older refresh of the same check cannot close a newer entry.
        Check? rc;
        for (final c in _checks) {
          if (c.refreshOf == r.refreshOf &&
              c.checkedDate.compareTo(r.filedAt) >= 0) {
            rc = c;
            break;
          }
        }
        if (rc != null) {
          _requests[i] = r.copyWith(
              verdict: displayVerdict(rc.verdict, rc.form),
              confidencePct: rc.hasConfidence ? rc.confidencePct : null,
              clearConfidence: !rc.hasConfidence,
              checkNumber: rc.number);
          changed = true;
        }
        continue;
      }
      var c = byNorm[_normClaim(r.claim)];
      if (c == null) {
        final m = RegExp(r'https?://\S+').firstMatch(r.claim);
        if (m != null) {
          // Shared/pasted text often glues sentence punctuation onto
          // the link ("…/post/123)."); the recorded source has none.
          var link = m.group(0)!;
          while (link.isNotEmpty &&
              '.,;:!?'.contains(link[link.length - 1])) {
            link = link.substring(0, link.length - 1);
          }
          const openingFor = {')': '(', ']': '[', '}': '{', '>': '<'};
          while (link.isNotEmpty &&
              openingFor.containsKey(link[link.length - 1]) &&
              !link.contains(openingFor[link[link.length - 1]]!)) {
            link = link.substring(0, link.length - 1);
          }
          c = bySourceUrl[_normUrl(link)];
        }
      }
      if (c != null) {
        _requests[i] = r.copyWith(
            verdict: displayVerdict(c.verdict, c.form),
            confidencePct: c.hasConfidence ? c.confidencePct : null,
            clearConfidence: !c.hasConfidence,
            checkNumber: c.number,
            clearDeduped: true);
        changed = true;
      } else if (r.dedupedNumber == null) {
        // Dedupe closure (Finding B, 2026-12-20): the pipeline
        // dedupes paraphrases this exact matcher cannot see (word
        // order, "10%" vs "10 percent"), and without this the row
        // hangs at "awaiting its verdict" forever. A strong
        // word-set match against a standing record closes the row
        // provisionally; the exact match above still upgrades it
        // if the filer's own full check later publishes. Ties
        // prefer the node's own check over a prior record, then
        // the newest.
        final a =
            _normClaim(r.claim).split(' ').where((w) => w.length > 2).toSet();
        if (a.length >= 4) {
          Check? best;
          var bestScore = 0.0;
          for (final cand in _checks) {
            final b = _normClaim(cand.claim)
                .split(' ')
                .where((w) => w.length > 2)
                .toSet();
            if (b.length < 4) continue;
            final hit = a.intersection(b).length;
            final score = hit / (a.length < b.length ? a.length : b.length);
            if (score < 0.85) continue;
            if (score > bestScore ||
                (best != null &&
                    score == bestScore &&
                    ((cand.hasConfidence && !best.hasConfidence) ||
                        (cand.hasConfidence == best.hasConfidence &&
                            cand.number > best.number)))) {
              best = cand;
              bestScore = score;
            }
          }
          if (best != null) {
            _requests[i] = r.copyWith(
                verdict: displayVerdict(best.verdict, best.form),
                confidencePct: best.hasConfidence ? best.confidencePct : null,
                clearConfidence: !best.hasConfidence,
                dedupedNumber: best.number);
            changed = true;
          }
        }
      }
    }
    if (changed) {
      _saveRequests();
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lightTicker?.dispose();
    _shareSub?.cancel();
    FlutterOverlayWindow.closeOverlay();
    _flashC.dispose();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      LibraryPage(
          checks: _checks,
          summaries: _summaries,
          corrections: _corrections,
          emblemOn: _emblemOn,
          onRefresh: () async {
            final messenger = ScaffoldMessenger.of(context);
            final live = await _refreshLibrary();
            if (!live && mounted) {
              messenger.showSnackBar(const SnackBar(
                  content: Text(
                      'No connection \u2014 showing the library as it stands on this device.')));
            }
          }),
      ClaimPage(
        prefill: _sharedText,
        onPrefillConsumed: () => _sharedText = null,
        onFiled: _fileRequest,
        onRemove: _removeRequest,
        requests: _requests
            .where((r) => !r.claim.startsWith('\u{1F50D} Clickbait summary: '))
            .toList(),
        checks: _checks,
        summaries: _summaries,
      ),
      ClickbaitPage(
        onRemove: _removeRequest,
        requests: _requests
            .where((r) => r.claim.startsWith('\u{1F50D} Clickbait summary: '))
            .toList(),
        summaries: _summaries,
        prefill: _sharedLink,
        onPrefillConsumed: () => _sharedLink = null,
        onFiled: (link, {bool queued = false, String? fid}) =>
            _fileRequest('\u{1F50D} Clickbait summary: $link',
                queued: queued, fid: fid),
      ),
      SupportPage(corrections: _corrections),
      const SettingsPage(),
    ];
    // Landscape rail (N5 follow-up, Tam's tap 2026-12-19): in short
    // viewports the bottom bar becomes a side rail, returning its
    // height to the reading area. Same tabs, same handler.
    final railMode = MediaQuery.of(context).size.height < 460;
    void onTab(int i) {
      if (i == 1) _loadRequests();
      setState(() => _tab = i);
    }

    return Scaffold(
      // Explicit (was the default): body must shrink for the
      // keyboard and regrow on dismissal — see ghost note at
      // _forceFullRepaint.
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        actions: [
          IconButton(
            icon: Icon(_emblemOn ? Icons.visibility : Icons.visibility_off,
                color: _emblemOn ? kGold : kMuted),
            tooltip: _emblemOn
                ? 'Animation on - tap to hide'
                : 'Animation off - tap to show',
            onPressed: _toggleEmblem,
          ),
          IconButton(
            icon: Icon(_sfxOn ? Icons.volume_up : Icons.volume_off,
                color: _sfxOn ? kGold : kMuted),
            tooltip: _sfxOn
                ? 'Verdict sound on - tap to mute'
                : 'Verdict sound off - tap to enable',
            onPressed: _toggleSfx,
          ),
          IconButton(
            icon: Icon(_musicOn ? Icons.music_note : Icons.music_off,
                color: _musicOn ? kGold : kMuted),
            tooltip: _musicOn
                ? 'Music on - tap to stop'
                : 'Music off - tap to play',
            onPressed: _toggleMusic,
          ),
        ],
        bottom: _musicOn &&
                _channelName.isNotEmpty &&
                MediaQuery.of(context).size.height >= 460
            ? PreferredSize(
                preferredSize: const Size.fromHeight(34),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                          'Now playing: $_channelName - $_channelMood',
                          overflow: TextOverflow.ellipsis,
                          style:
                              const TextStyle(color: kMuted, fontSize: 11)),
                    ),
                    IconButton(
                      icon: const Text('\u23ed',
                          style: TextStyle(color: kGold, fontSize: 18)),
                      tooltip: 'Skip to the next track',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _playRandom(announce: true),
                    ),
                  ],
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
      body: Row(children: [
        if (railMode)
          SafeArea(
            top: false,
            right: false,
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    minHeight: MediaQuery.of(context).size.height),
                child: IntrinsicHeight(
                  child: NavigationRail(
                    backgroundColor: kPanel,
              indicatorColor: Colors.transparent,
              selectedIndex: _tab,
              onDestinationSelected: onTab,
              labelType: NavigationRailLabelType.selected,
              destinations: const [
                NavigationRailDestination(
                    icon: GameNavIcon(
                        asset: 'assets/icons/nav_book.png', index: 0),
                    selectedIcon: GameNavIcon(
                        asset: 'assets/icons/nav_book.png',
                        index: 0,
                        selected: true),
                    label: Text('Library')),
                NavigationRailDestination(
                    icon: GameNavIcon(
                        asset: 'assets/icons/nav_shield.png', index: 1),
                    selectedIcon: GameNavIcon(
                        asset: 'assets/icons/nav_shield.png',
                        index: 1,
                        selected: true),
                    label: Text('Shield me')),
                NavigationRailDestination(
                    icon: GameNavIcon(
                        asset: 'assets/icons/nav_magnifier.png', index: 2),
                    selectedIcon: GameNavIcon(
                        asset: 'assets/icons/nav_magnifier.png',
                        index: 2,
                        selected: true),
                    label: Text('Summarize')),
                NavigationRailDestination(
                    icon: GameNavIcon(
                        asset: 'assets/icons/nav_support.png', index: 3),
                    selectedIcon: GameNavIcon(
                        asset: 'assets/icons/nav_support.png',
                        index: 3,
                        selected: true),
                    label: Text('Support')),
                NavigationRailDestination(
                    icon: GameNavIcon(
                        asset: 'assets/icons/nav_gear.png', index: 4),
                    selectedIcon: GameNavIcon(
                        asset: 'assets/icons/nav_gear.png',
                        index: 4,
                        selected: true),
                    label: Text('Settings')),
              ],
                  ),
                ),
              ),
            ),
          ),
        Expanded(
          child: Stack(children: [
        const Positioned.fill(child: DustField()),
        // Landscape room (N5, 2026-12-19): pages keep clear of the
        // system nav rail and the gesture bar; the flash overlay
        // below stays full-bleed on purpose.
        SafeArea(
          top: false,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 320),
            child: KeyedSubtree(key: ValueKey<int>(_tab), child: pages[_tab]),
          ),
        ),
        AnimatedBuilder(
          animation: _flashC,
          builder: (context, __) {
            final ft = _flashC.value * 2.6;
            double o = 0;
            if (ft < 0.12) {
              o = ft / 0.12;
            } else if (ft < 0.65) {
              o = 1;
            } else if (ft < 2.6) {
              o = math.pow(1 - (ft - 0.65) / 1.95, 1.6).toDouble();
            }
            if (o <= 0 || !_flashC.isAnimating && _flashC.value == 0) {
              return const SizedBox.shrink();
            }
            // Reduced motion: a soft fade instead of the flashbang.
            final cap = MediaQuery.of(context).disableAnimations ? 0.30 : 0.97;
            return Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      colors: [
                        Colors.white.withValues(alpha: cap * o),
                        const Color(0xFFFFF6DC).withValues(alpha: cap * o),
                        const Color(0xFFFFE9B0)
                            .withValues(alpha: cap * 0.93 * o),
                      ],
                      stops: const [0.0, 0.42, 1.0],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        // The orbiting light, drawn OVER the page so it reads as light
        // falling across the app (v0.7.4 hid it under the page at 9%).
        ValueListenableBuilder<Offset>(
          valueListenable: orbitLight,
          builder: (context, light, _) {
            final size = MediaQuery.of(context).size;
            return Positioned(
              left: light.dx * size.width - 190,
              top: light.dy * size.height - 190,
              child: IgnorePointer(
                child: Container(
                  width: 380,
                  height: 380,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(stops: const [
                      0.0,
                      0.45,
                      1.0
                    ], colors: [
                      kGold.withValues(alpha: 0.30),
                      kGold.withValues(alpha: 0.12),
                      kGold.withValues(alpha: 0.0),
                    ]),
                  ),
                ),
              ),
            );
          },
        ),
          ]),
        ),
      ]),
      bottomNavigationBar: railMode
          ? null
          : NavigationBar(
        backgroundColor: kPanel,
        indicatorColor: Colors.transparent,
        selectedIndex: _tab,
        onDestinationSelected: onTab,
        destinations: const [
          NavigationDestination(
              icon: GameNavIcon(asset: 'assets/icons/nav_book.png', index: 0),
              selectedIcon: GameNavIcon(
                  asset: 'assets/icons/nav_book.png', index: 0, selected: true),
              label: 'Library'),
          NavigationDestination(
              icon:
                  GameNavIcon(asset: 'assets/icons/nav_shield.png', index: 1),
              selectedIcon: GameNavIcon(
                  asset: 'assets/icons/nav_shield.png',
                  index: 1,
                  selected: true),
              label: 'Shield me'),
          NavigationDestination(
              icon: GameNavIcon(
                  asset: 'assets/icons/nav_magnifier.png', index: 2),
              selectedIcon: GameNavIcon(
                  asset: 'assets/icons/nav_magnifier.png',
                  index: 2,
                  selected: true),
              label: 'Summarize'),
          NavigationDestination(
              icon: GameNavIcon(asset: 'assets/icons/nav_support.png', index: 3),
              selectedIcon: GameNavIcon(
                  asset: 'assets/icons/nav_support.png',
                  index: 3,
                  selected: true),
              label: 'Support'),
          NavigationDestination(
              icon: GameNavIcon(asset: 'assets/icons/nav_gear.png', index: 4),
              selectedIcon: GameNavIcon(
                  asset: 'assets/icons/nav_gear.png', index: 4, selected: true),
              label: 'Settings'),
        ],
      ),
    );
  }
}

// ---------- Bottom-row icons: forged 3D, lit by the orbiting light ----------

class GameNavIcon extends StatelessWidget {
  final String asset;
  final int index;
  final bool selected;
  const GameNavIcon(
      {super.key, required this.asset, required this.index, this.selected = false});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Offset>(
      valueListenable: orbitLight,
      builder: (context, light, _) {
        final fx = (index + 0.5) / 5;
        final vec = Offset(light.dx - fx, light.dy - 0.97);
        final glow = ((1.5 - vec.distance) / 1.5).clamp(0.0, 1.0);
        return SizedBox(
          width: 42,
          height: 42,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              // halo: steady for the selected tab, swelling as the
              // orbiting light passes over
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [
                    kGold.withValues(alpha: selected ? 0.40 : 0.28 * glow),
                    kGold.withValues(alpha: 0.0),
                  ]),
                ),
              ),
              // ground shadow leaning away from the light
              Positioned(
                bottom: 0,
                left: 8 - vec.dx * 7,
                child: Container(
                  width: 26,
                  height: 7,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(4),
                    boxShadow: const [
                      BoxShadow(color: Colors.black54, blurRadius: 4)
                    ],
                  ),
                ),
              ),
              // the game render itself (a pre-rendered image: zero GPU
              // cost, identical on every phone)
              Transform.scale(
                scale: selected ? 1.14 : 1.0,
                child: Image.asset(asset,
                    width: 35, height: 35, fit: BoxFit.contain),
              ),
              // travelling sheen from the orbiting light
              Positioned(
                left: 21 + vec.dx * 15 - 11,
                top: 21 + vec.dy * 15 - 11,
                child: IgnorePointer(
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(colors: [
                        Colors.white
                            .withValues(alpha: 0.22 * glow + (selected ? 0.05 : 0.0)),
                        Colors.white.withValues(alpha: 0.0),
                      ]),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}



// ---------- Library ----------

class LibraryPage extends StatefulWidget {
  final List<Check> checks;
  final List<BaitSummary> summaries;
  final List<CorrectionEntry> corrections;
  final bool emblemOn;
  // Pull-to-refresh (v0.9.30): the shell owns the library data, so
  // the page borrows its refresh.
  final Future<void> Function()? onRefresh;
  const LibraryPage(
      {super.key,
      required this.checks,
      required this.summaries,
      this.corrections = const [],
      this.emblemOn = true,
      this.onRefresh});
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  String _q = '';
  bool _spoils = false;
  // Going Around starts folded (v0.9.31): heading + intro only,
  // the family list appears on tap — the web fold's app half.
  bool _gaOpen = false;
  int _page = 0;
  static const int _pageSize = 10;
  // The search field keeps its own controller and focus node, held by
  // this State, so a rebuild can never tear its editing state down
  // mid-typing (keyboard fix, 2026-12-19).
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  List<T> _pageOf<T>(List<T> items) {
    // Search results page too (2026-12-19): every list that can
    // crowd gets the pager — no unpaged exceptions.
    final start = _page * _pageSize;
    if (start >= items.length) return const [];
    final end =
        start + _pageSize > items.length ? items.length : start + _pageSize;
    return items.sublist(start, end);
  }

  bool _navVisible(int total) => total > _pageSize;

  Future<void> _jumpDialog(int pages) async {
    final ctrl = TextEditingController(text: '${_page + 1}');
    final target = await showDialog<int>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: kPanel,
        title: const Text('Go to page',
            style: TextStyle(color: kCream, fontSize: 17)),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          style: const TextStyle(color: kCream),
          decoration: InputDecoration(
            hintText: '1 \u2013 $pages',
            hintStyle: const TextStyle(color: kMuted),
            filled: true,
            fillColor: kInk,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none),
          ),
          onSubmitted: (v) =>
              Navigator.of(context).pop(int.tryParse(v)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel', style: TextStyle(color: kGold)),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(int.tryParse(ctrl.text)),
            child: const Text('Go', style: TextStyle(color: kGold)),
          ),
        ],
      ),
    );
    if (target != null) {
      setState(() => _page = (target - 1).clamp(0, pages - 1));
    }
  }

  Widget _navBar(int total) {
    final pages = (total + _pageSize - 1) ~/ _pageSize;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          TextButton(
            onPressed:
                _page > 0 ? () => setState(() => _page--) : null,
            child: const Text('\u2190 Previous',
                style: TextStyle(color: kGold)),
          ),
          TextButton(
            onPressed: () => _jumpDialog(pages),
            child: Text('Page ${_page + 1} of $pages',
                style: const TextStyle(color: kCream, fontSize: 14)),
          ),
          TextButton(
            onPressed: _page < pages - 1
                ? () => setState(() => _page++)
                : null,
            child:
                const Text('Next \u2192', style: TextStyle(color: kGold)),
          ),
        ],
      ),
    );
  }
  // Corrections live in Support now (Tam, 2026-12-19) —
  // the shelf is the CorrectionsShelf widget, rendered
  // by SupportPage. The Library keeps Going Around.

  // One-line signpost (Tam, 2026-12-19): the corrections
  // shelf keeps its home in Support; the Library foot points
  // at it, with the live count.
  Widget _corrSignpost() {
    final n =
        (correctionsProvider?.call() ?? const <CorrectionEntry>[]).length;
    final text = n == 0
        ? 'No corrections yet \u2014 when one lands, it goes on the record in Support.'
        : n == 1
            ? '1 correction on the record \u2014 see it in Support.'
            : '$n corrections on the record \u2014 see them in Support.';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
      child: Text(text, style: const TextStyle(color: kMuted, fontSize: 13)),
    );
  }

  // Going around (v0.9.30; fold added v0.9.31): the top-50
  // refresh families, at the foot of the Library. Root claim
  // text, then one tappable row per member. The list is hidden
  // until the heading is tapped.
  Widget _goingAround() {
    final ordered = goingAroundRoots(widget.checks);
    if (ordered.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(
          onTap: () => setState(() => _gaOpen = !_gaOpen),
          child: Row(children: [
            const Text('Going around',
                style: TextStyle(
                    color: kCream,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            const SizedBox(width: 6),
            Icon(_gaOpen ? Icons.expand_less : Icons.expand_more,
                color: kGold, size: 20),
          ]),
        ),
        const SizedBox(height: 6),
        const Text('Some claims keep coming back.',
            style: TextStyle(color: kMuted)),
        const SizedBox(height: 10),
        for (final r in (_gaOpen ? ordered : const <int>[])) ...[
          Text(
              widget.checks.firstWhere((c) => c.number == r).claim,
              style: const TextStyle(
                  color: kCream, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          for (final m in familyMembers(r, widget.checks))
            InkWell(
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => CheckDetailPage(check: m))),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(
                    'Claim #${m.number.toString().padLeft(3, '0')} \u00b7 ${displayVerdict(m.verdict, m.form)} \u00b7 ${m.checkedDate}',
                    style: const TextStyle(color: kGold, fontSize: 13.5)),
              ),
            ),
          const SizedBox(height: 12),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    // '#42' jumps like '42' and '#042' (v0.9.33; device nit on the
    // v0.9.32 pass): a hash followed by digits, at any padding,
    // matches the claim by number, not just by substring.
    final q = _q.toLowerCase();
    final hashNum =
        q.startsWith('#') ? int.tryParse(q.substring(1).trim()) : null;
    final shown = widget.checks
        .where((c) =>
            q.isEmpty ||
            c.haystack.contains(q) ||
            (hashNum != null && c.number == hashNum))
        .toList();
    final shownSpoils = widget.summaries
        .where((b) =>
            _q.isEmpty ||
            '${b.headline} ${b.source} ${b.comment}'
                .toLowerCase()
                .contains(_q.toLowerCase()))
        .toList();

    // Landscape / short-viewport safety: the fixed header (emblem,
    // tagline, title, search) stands ~276dp tall; in landscape the tab
    // body can be shorter than that, which left the list zero height -
    // the header filled the screen and nothing could scroll (device
    // finding NT-D2, 2026-12-17; still failing on v0.9.25, where the
    // compact header alone was not enough). So in compact mode the
    // header joins the scroll: one ListView carries header and cards
    // together, and the list can never be starved. Portrait keeps the
    // pinned header exactly as before.
    return LayoutBuilder(builder: (context, constraints) {
      // Compact is judged by the screen's own height, never by the
      // keyboard-shrunk constraint: opening the keyboard collapses the
      // constraint height, flipping the layout mode remounts the
      // search field and kills its keyboard mid-open (device report
      // on v0.9.29, 2026-12-19). Screen height does not move when
      // the keyboard does.
      final compact = MediaQuery.of(context).size.height < 460;
      final header = Column(children: [
        SizedBox(height: compact ? 4 : 10),
        if (widget.emblemOn) ShieldEmblem(size: compact ? 54 : 118),
        const SizedBox(height: 2),
        Text(
            _spoils
                ? 'Clickbait, spoiled \u2014 so you don\u2019t have to click.'
                : 'Every claim, held to the light.',
            style: const TextStyle(color: kMuted, fontStyle: FontStyle.italic)),
        const SizedBox(height: 4),
        Text(
            '${widget.checks.length} claims checked \u00b7 ${widget.summaries.length} spoils \u00b7 ${widget.corrections.length} correction${widget.corrections.length == 1 ? '' : 's'} on the record',
            textAlign: TextAlign.center,
            style: const TextStyle(
                color: kGold, fontSize: 13, fontWeight: FontWeight.w600)),
        if (!compact) ...[
          const SizedBox(height: 2),
          InkWell(
            onTap: () => openCalibration(context),
            child: const Text('Calibration scoreboard',
                style: TextStyle(
                    color: kGold,
                    fontSize: 12.5,
                    decoration: TextDecoration.underline)),
          ),
        ],
        SizedBox(height: compact ? 6 : 12),
        Semantics(
          button: true,
          label: _spoils
              ? 'The Spoils \u2014 switch to What the Light Found'
              : 'What the Light Found \u2014 switch to The Spoils',
          child: InkWell(
            onTap: () => setState(() {
              _spoils = !_spoils;
              _page = 0;
            }),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_spoils ? 'The Spoils' : 'What the Light Found',
                    style: const TextStyle(
                        color: kCream, fontSize: 22, fontWeight: FontWeight.bold)),
                const SizedBox(width: 8),
                const Icon(Icons.swap_horiz, color: kGold, size: 20),
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.all(compact ? 8 : 12),
          child: TextField(
            controller: _searchController,
            focusNode: _searchFocus,
            onChanged: (v) => setState(() {
              _q = v;
              _page = 0;
            }),
            decoration: InputDecoration(
              hintText: 'Search the record\u2026',
              prefixIcon: const Icon(Icons.search, color: kGold),
              filled: true,
              fillColor: kPanel,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none),
            ),
          ),
        ),
      ]);
      final List<Widget> content;
      if (_spoils) {
        if (shownSpoils.isEmpty) {
          content = [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(
                  child: Text(
                      widget.summaries.isEmpty
                          ? 'No spoils yet.'
                          : 'No summaries match your search.',
                      style: const TextStyle(color: kMuted))),
            ),
          ];
        } else {
          final items = _pageOf(shownSpoils);
          content = [
            for (var k = 0; k < items.length; k++)
              FadeIn(delayMs: k * 70, child: _SpoilCard(summary: items[k])),
            if (_navVisible(shownSpoils.length)) _navBar(shownSpoils.length),
          ];
        }
      } else {
        if (shown.isEmpty) {
          content = [
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(
                  child: Text('No checks match your search.',
                      style: TextStyle(color: kMuted))),
            ),
          ];
        } else {
          final items = _pageOf(shown);
          content = [
            for (var k = 0; k < items.length; k++)
              FadeIn(delayMs: k * 70, child: _CheckCard(check: items[k])),
            if (_navVisible(shown.length)) _navBar(shown.length),
            _goingAround(),
            _corrSignpost(),
          ];
        }
      }
      Widget scrollable(List<Widget> kids) => ListView(
          physics: const AlwaysScrollableScrollPhysics(), children: kids);
      Widget refreshable(List<Widget> kids) => widget.onRefresh == null
          ? scrollable(kids)
          : RefreshIndicator(
              color: kGold,
              backgroundColor: kPanel,
              onRefresh: widget.onRefresh!,
              child: scrollable(kids));
      if (compact) {
        return refreshable([header, ...content]);
      }
      return Column(children: [
        header,
        Expanded(child: refreshable(content)),
      ]);
    });
  }
}
// Refresh families (v0.9.30 staging): a claim and every record
// chained to it by refreshOf form one family. The root is the member
// whose own refreshOf ancestor is no longer in the loaded library.
int familyRootNumber(Check c, List<Check> all) {
  final byNumber = {for (final x in all) x.number: x};
  var cur = c;
  final seen = <int>{cur.number};
  while (cur.refreshOf != null &&
      byNumber.containsKey(cur.refreshOf) &&
      seen.add(cur.refreshOf!)) {
    cur = byNumber[cur.refreshOf]!;
  }
  return cur.number;
}

// The family's members, oldest first.
List<Check> familyMembers(int root, List<Check> all) {
  final members =
      all.where((c) => familyRootNumber(c, all) == root).toList();
  members.sort((a, b) => a.number.compareTo(b.number));
  return members;
}

// The families the Going Around section shows, on both surfaces
// (Tam, 2026-12-19): two or more members, most-checked first,
// newest activity breaks ties, top 50 only. Roots, in display order.
List<int> goingAroundRoots(List<Check> all) {
  final roots = <int>{};
  for (final c in all) {
    final root = familyRootNumber(c, all);
    if (familyMembers(root, all).length > 1) roots.add(root);
  }
  final ordered = roots.toList()
    ..sort((a, b) {
      final byCount = familyMembers(b, all)
          .length
          .compareTo(familyMembers(a, all).length);
      if (byCount != 0) return byCount;
      int newest(int r) => familyMembers(r, all)
          .map((c) => c.number)
          .reduce((x, y) => x > y ? x : y);
      return newest(b).compareTo(newest(a));
    });
  return ordered.take(50).toList();
}

// Display form (Tam, 2026-12-17): the stored verdict stays canonical
// (behind the scenes TRUE = yes); a polar question is answered in
// yes/no words. Colours always follow the canonical verdict.
String displayVerdict(String verdict, String form) {
  if (form != 'polar-question') return verdict;
  switch (verdict) {
    case 'TRUE':
      return 'YES';
    case 'MOSTLY TRUE':
      return 'MOSTLY YES';
    case 'MOSTLY FALSE':
      return 'MOSTLY NO';
    case 'FALSE':
      return 'NO';
    case 'UNVERIFIABLE':
      return "CAN'T SAY";
    default:
      return verdict; // MIXED reads the same either way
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

Color baitVerdictColor(String v) {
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

class _SpoilCard extends StatefulWidget {
  final BaitSummary summary;
  // On the shelf a tap opens the summary's own page (Tam,
  // 2026-12-23); on that page the card is the page, so no tap.
  final bool tappable;
  const _SpoilCard({required this.summary, this.tappable = true});
  @override
  State<_SpoilCard> createState() => _SpoilCardState();
}

class _SpoilCardState extends State<_SpoilCard> {
  bool _translated = false;
  @override
  Widget build(BuildContext context) {
    final b = widget.summary;
    final tr = _translated ? b.translation : null;
    final summaryLabel =
        ((tr?['labels'] as Map?)?['summary'] as String?) ?? 'Summary';
    final verdictLabel = tr?['verdictLabel'] as String? ?? b.verdict;
    final comment = tr?['comment'] as String? ?? b.comment;
    return Card(
      color: kPanel,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: InkWell(
        onTap: widget.tappable
            ? () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => _SummaryDetailPage(summary: b)))
            : null,
        child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('$summaryLabel #${b.id.toString().padLeft(3, '0')}',
                style: const TextStyle(color: kMuted, fontSize: 12)),
            const Spacer(),
            Text(b.date,
                style: const TextStyle(color: kMuted, fontSize: 12)),
          ]),
          const SizedBox(height: 6),
          Text(b.headline,
              style: const TextStyle(
                  color: kCream, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(b.source, style: const TextStyle(color: kMuted, fontSize: 12)),
          if (b.translation != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: kGold)),
                onPressed: () =>
                    setState(() => _translated = !_translated),
                child: Text(
                    _translated
                        ? (b.translation!['backLabel'] as String? ??
                            'Read in English')
                        : (b.translation!['buttonLabel'] as String? ??
                            'Read in your language'),
                    style: const TextStyle(color: kGold)),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
                color: baitVerdictColor(b.verdict).withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(6)),
            child: Text('\u{1F50D} $verdictLabel',
                style: TextStyle(
                    color: baitVerdictColor(b.verdict),
                    fontSize: 12,
                    fontWeight: FontWeight.bold)),
          ),
          const SizedBox(height: 8),
          Text(comment, style: const TextStyle(color: kCream, height: 1.4)),
          const SizedBox(height: 6),
          Wrap(alignment: WrapAlignment.end, children: [
            TextButton.icon(
              onPressed: () => shareSummaryCard(context, b),
              icon: const Icon(Icons.share, color: kGold, size: 18),
              label:
                  const Text('Share card', style: TextStyle(color: kGold)),
            ),
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(
                    ClipboardData(text: summaryCitation(b)));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Citation copied')));
                }
              },
              icon: const Icon(Icons.format_quote, color: kGold, size: 18),
              label: const Text('Cite this summary',
                  style: TextStyle(color: kGold)),
            ),
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(
                    ClipboardData(text: summaryEmbedSnippet(b)));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Embed code copied \u2014 for a website you control, not social comments')));
                }
              },
              icon: const Icon(Icons.code, color: kGold, size: 18),
              label: const Text('Embed (website)', style: TextStyle(color: kGold)),
            ),
            ChallengeVerdictButton(recordType: 'summary', number: b.id),
            ReportRecordButton(recordType: 'summary', number: b.id),
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: b.comment));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Summary copied.')));
                }
              },
              icon: const Icon(Icons.copy, color: kGold, size: 18),
              label: const Text('Copy', style: TextStyle(color: kGold)),
            ),
          ]),
        ]),
        ),
      ),
    );
  }
}

// A summary's own page (Tam, 2026-12-23): parity with a claim's
// page, kept light — the card itself, at its own address. Reached
// by tapping a summary on the shelf, and where a /bait/<n> App
// Link lands. Back returns to The Spoils.
class _SummaryDetailPage extends StatelessWidget {
  final BaitSummary summary;
  const _SummaryDetailPage({required this.summary});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(
              'Summary #${summary.id.toString().padLeft(3, '0')}')),
      body: ListView(padding: const EdgeInsets.only(top: 8), children: [
        _SpoilCard(summary: summary, tappable: false)
      ]),
    );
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
              Text('Claim #${check.number.toString().padLeft(3, '0')}',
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
                  color: verdictColor(check.verdict).withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(displayVerdict(check.verdict, check.form),
                    style: TextStyle(
                        color: verdictColor(check.verdict),
                        fontWeight: FontWeight.bold,
                        fontSize: 13)),
              ),
              if (check.hasConfidence) ...[
                const SizedBox(width: 10),
                Text('Confidence ${check.confidencePct}% (${check.confidenceLabel})',
                    style: const TextStyle(color: kMuted, fontSize: 13)),
              ],
            ]),
            Wrap(children: [
              ChallengeVerdictButton(
                  recordType: 'claim', number: check.number),
              ReportRecordButton(recordType: 'claim', number: check.number),
            ]),
          ]),
        ),
      ),
    );
  }
}

// Cite this verdict + Embed (Tam, 2026-12-22; staged awaiting
// gobuild): the same one citation line and iframe snippet the web
// detail pages copy — plain-words restatement (headline for a
// summary), verdict and confidence, Shield of Light, date checked,
// canonical URL. Prior-check records credit their own checker and
// carry no Shield confidence, here as everywhere.
String _oneLine(String t) => t.replaceAll(RegExp(r'\s+'), ' ').trim();

String claimCitation(Check c) {
  final n = c.number.toString().padLeft(3, '0');
  final head =
      '\u201C${_oneLine(c.restatement.isNotEmpty ? c.restatement : c.claim)}\u201D '
      '\u2014 ${displayVerdict(c.verdict, c.form)}';
  final tail = 'Claim #$n: https://shieldoflight.net/check/${c.number}';
  final prior = c.priorCheck;
  if (prior != null) {
    final date = (prior['date'] ?? '').isEmpty ? '' : ' (${prior['date']})';
    return '$head, checked by ${prior['publisher']}$date, recorded by '
        'Shield of Light, ${c.checkedDate}. $tail';
  }
  final label = c.confidenceLabel.isEmpty ? '' : ', ${c.confidenceLabel}';
  return '$head (${c.confidencePct}% confidence$label), Shield of '
      'Light, checked ${c.checkedDate}. $tail';
}

String summaryCitation(BaitSummary s) {
  final n = s.id.toString().padLeft(3, '0');
  final source = s.source.isEmpty ? '' : ' (${s.source})';
  final date = s.date.isEmpty ? '' : ', summarised ${s.date}';
  return '\u201C${_oneLine(s.headline)}\u201D$source \u2014 ${s.verdict}, '
      'Shield of Light$date. Summary #$n: '
      'https://shieldoflight.net/bait/${s.id}';
}

String claimEmbedSnippet(Check c) =>
    '<iframe src="https://shieldoflight.net/embed/check/${c.number}" '
    'width="100%" height="240" style="border:0;max-width:640px" '
    'loading="lazy" title="Shield of Light verdict \u2014 '
    'Claim #${c.number.toString().padLeft(3, '0')}"></iframe>';

String summaryEmbedSnippet(BaitSummary s) =>
    '<iframe src="https://shieldoflight.net/embed/summary/${s.id}" '
    'width="100%" height="190" style="border:0;max-width:640px" '
    'loading="lazy" title="Shield of Light summary \u2014 '
    'Summary #${s.id.toString().padLeft(3, '0')}"></iframe>';

// Verdict cards (2026-12-18): share the published card PNG from the
// front door; if it cannot be fetched (offline, not yet rendered),
// fall back to sharing the words and the link.
Future<void> shareCheckCard(BuildContext context, Check c) async {
  final messenger = ScaffoldMessenger.of(context);
  final text = 'Claim #${c.number.toString().padLeft(3, '0')} \u2014 '
      '${displayVerdict(c.verdict, c.form)} (${c.confidencePct}%) \u00b7 '
      'shieldoflight.net/check/${c.number}';
  final subject = text.split(' · ').first;
  try {
    final r = await http
        .get(Uri.parse('https://shieldoflight.net/cards/check-${c.number}.png'))
        .timeout(const Duration(seconds: 10));
    if (r.statusCode == 200) {
      await Share.shareXFiles(
          [XFile.fromData(r.bodyBytes,
              name: 'shield-claim-${c.number}.png', mimeType: 'image/png')],
          text: text, subject: subject);
      return;
    }
  } catch (_) {}
  messenger.showSnackBar(const SnackBar(
      content: Text('No verdict card within reach \u2014 sharing the words and the link instead.')));
  await Future.delayed(const Duration(milliseconds: 900));
  await Share.share(text, subject: subject);
}

Future<void> shareSummaryCard(BuildContext context, BaitSummary s) async {
  final messenger = ScaffoldMessenger.of(context);
  final text = 'Clickbait Summary #${s.id.toString().padLeft(3, '0')} \u2014 '
      '${s.verdict}: ${s.headline} \u00b7 '
      'shieldoflight.net/bait/${s.id}';
  var subject = text.split(' · ').first;
  if (subject.length > 78) subject = '${subject.substring(0, 75)}…';
  try {
    final r = await http
        .get(Uri.parse(
            'https://shieldoflight.net/cards/summary-${s.id}.png'))
        .timeout(const Duration(seconds: 10));
    if (r.statusCode == 200) {
      await Share.shareXFiles(
          [XFile.fromData(r.bodyBytes,
              name: 'shield-summary-${s.id}.png', mimeType: 'image/png')],
          text: text, subject: subject);
      return;
    }
  } catch (_) {}
  messenger.showSnackBar(const SnackBar(
      content: Text('No summary card within reach \u2014 sharing the words and the link instead.')));
  await Future.delayed(const Duration(milliseconds: 900));
  await Share.share(text, subject: subject);
}

// "Watch this" toggle on the check detail page (Tam, 2026-12-17). The
// watched set and the watch email live in SharedPreferences; the registry
// itself is the node's notify registry, joined via the intake endpoint.
class _WatchButton extends StatefulWidget {
  final int checkNumber;
  const _WatchButton({required this.checkNumber});
  @override
  State<_WatchButton> createState() => _WatchButtonState();
}

class _WatchButtonState extends State<_WatchButton> {
  bool _loaded = false;
  bool _watching = false;
  bool _busy = false;
  String _email = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final watched = prefs.getStringList('watchedChecks') ?? [];
    _email = prefs.getString('watchEmail') ?? '';
    if (!mounted) return;
    setState(() {
      _watching = watched.contains('${widget.checkNumber}');
      _loaded = true;
    });
  }

  Future<String?> _askEmail() async {
    final ctrl = TextEditingController(text: _email);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kPanel,
        title: const Text('Watch this claim',
            style: TextStyle(color: kCream)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
              'Get an email when this claim is refreshed or corrected — nothing else, ever. A confirmation email comes first. Stop anytime by tapping Watching again here, or with the personal unwatch link in every email. Your email is used only for those updates.',
              style: TextStyle(color: kMuted)),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            keyboardType: TextInputType.emailAddress,
            style: const TextStyle(color: kCream),
            decoration: const InputDecoration(
                hintText: 'Email for updates',
                hintStyle: TextStyle(color: kMuted)),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel', style: TextStyle(color: kMuted))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child:
                  const Text('Watch this', style: TextStyle(color: kGold))),
        ],
      ),
    );
  }

  Future<void> _toggle() async {
    if (_busy) return;
    var email = _email;
    if (!_watching) {
      final entered = await _askEmail();
      if (entered == null) return;
      if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(entered)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'That email does not look complete — the updates have to reach you.')));
        }
        return;
      }
      email = entered;
    }
    setState(() => _busy = true);
    final (code, err) = await postWatchStatus(
        widget.checkNumber, email, _watching ? 'unwatch' : 'watch');
    if (!mounted) return;
    setState(() => _busy = false);
    if (code != 200) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              err ?? 'That did not reach the Shield — please try again in a moment.')));
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final watched = prefs.getStringList('watchedChecks') ?? [];
    if (_watching) {
      watched.remove('${widget.checkNumber}');
    } else {
      watched.add('${widget.checkNumber}');
      await prefs.setString('watchEmail', email);
      _email = email;
    }
    await prefs.setStringList('watchedChecks', watched);
    if (!mounted) return;
    setState(() => _watching = !_watching);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_watching
            ? 'Watching ✓ — a confirmation is on its way to $email.'
            : 'No longer watching this claim.')));
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      OutlinedButton.icon(
        onPressed: _busy ? null : _toggle,
        icon: Icon(_watching ? Icons.visibility : Icons.visibility_outlined,
            color: kGold, size: 18),
        label: Text(_watching ? 'Watching ✓ — tap to unwatch' : 'Watch this',
            style: const TextStyle(color: kCream)),
        style: OutlinedButton.styleFrom(side: const BorderSide(color: kGold)),
      ),
      const SizedBox(height: 4),
      const Text(
          'Get an email when this claim is refreshed or corrected. Nothing else. Every email carries an unwatch link.',
          style: TextStyle(color: kMuted, fontSize: 12)),
    ]);
  }
}

// Paged library (2026-12-19): the detail page may open on a LIGHT
// record (from the index — claim, verdict, confidence, date). The full
// record is fetched on open via checkResolver and swapped in when it
// lands; offline, the light record stays and the strip below says so.
// Dimension 6 honesty marker (2026-12-20, .37 \u2014 mirrors the
// web): the consensus text names every panellist who did not answer;
// when two or more are missing, the panel's section says so up front.
String? panelDegradedNote(String consensus) {
  final misses = 'did not answer'.allMatches(consensus).length;
  if (misses < 2) return null;
  return 'Panel degraded \u2014 only ${3 - misses} of the 3 blind panellists answered; the rest are named below. Read this as a single voice, not a panel.';
}

class CheckDetailPage extends StatefulWidget {
  final Check check;
  const CheckDetailPage({super.key, required this.check});
  @override
  State<CheckDetailPage> createState() => _CheckDetailPageState();
}

class _CheckDetailPageState extends State<CheckDetailPage>
    with WidgetsBindingObserver {
  late Check _check = widget.check;
  bool _translated = false;
  bool _resolving = false;
  int _resolveAttempts = 0;
  Timer? _resolveTimer;
  // Whether this record SHOULD carry a translation: the light index
  // entry (or the record in hand) says the filing was non-English.
  // Retained across the light→full swap, because a stale full record
  // fetched before the backfill says nothing (Claim #066, 2026-12-23).
  late bool _expectTranslation;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _expectTranslation = widget.check.originalLanguage.isNotEmpty ||
        widget.check.translation != null;
    if (!_expectTranslation) {
      // Opened on a stale full record directly: ask the loaded
      // library's light entry, which carries originalLanguage.
      for (final c in libraryProvider?.call() ?? const <Check>[]) {
        if (c.number == widget.check.number &&
            c.originalLanguage.isNotEmpty) {
          _expectTranslation = true;
          break;
        }
      }
    }
    _attemptResolve();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resolveTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _attemptResolve();
  }

  // A failed fetch (the page opened offline, a stalled connection)
  // used to strand the page on the summary record until it was
  // re-entered \u2014 the #059 evidence-layer miss (2026-12-20, .38).
  // Now: retry on app resume, plus two timed retries, while the
  // record in hand is still the summary.
  bool get _needsResolve =>
      _check.isLight ||
      (_expectTranslation && _check.translation == null);

  void _attemptResolve() {
    if (!_needsResolve || _resolving) return;
    final r = checkResolver;
    if (r == null) return;
    _resolving = true;
    _resolveAttempts++;
    r(_check.number, expectTranslation: _expectTranslation).then((full) {
      if (!mounted) return;
      setState(() {
        _resolving = false;
        if (full != null) _check = full;
      });
      if (_needsResolve && _resolveAttempts < 3) {
        _resolveTimer =
            Timer(Duration(seconds: _resolveAttempts == 1 ? 5 : 15), () {
          if (mounted) _attemptResolve();
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return _CheckDetailView(
        check: _check,
        resolving: _resolving,
        translated: _translated,
        onToggleTranslation: () =>
            setState(() => _translated = !_translated));
  }
}

class _CheckDetailView extends StatelessWidget {
  final Check check;
  final bool resolving;
  final bool translated;
  final VoidCallback? onToggleTranslation;
  const _CheckDetailView(
      {required this.check,
      this.resolving = false,
      this.translated = false,
      this.onToggleTranslation});
  @override
  Widget build(BuildContext context) {
    // Filing heat (v0.9.30 staging): how many times this claim's
    // family has been checked, counted over the loaded library.
    // Counts only — never a vote.
    final library = libraryProvider?.call() ?? const <Check>[];
    final root =
        library.isEmpty ? check.number : familyRootNumber(check, library);
    final heat = library.isEmpty ? 0 : familyMembers(root, library).length;
    // Section mentions (Tam, 2026-12-19): when Going Around or the
    // corrections shelf tags this claim, the detail says so.
    final goingAround = heat > 1 && goingAroundRoots(library).contains(root);
    final claimCorrections =
        (correctionsProvider?.call() ?? const <CorrectionEntry>[])
            .where((e) => e.checkNumber == check.number)
            .toList();
    // Language of the record (Tam, 2026-12-22): English record, with
    // the stored translation swapped in whole when toggled.
    final tr = translated ? check.translation : null;
    String lab(String k, String en) {
      final labels = tr?['labels'];
      if (labels is Map && labels[k] is String) return labels[k] as String;
      return en;
    }

    String trText(String k, String en) =>
        (tr?[k] is String && (tr![k] as String).isNotEmpty)
            ? tr![k] as String
            : en;
    final vRestatement = trText('restatement', check.restatement);
    final vCounter = trText('counterEvidence', check.counterEvidence);
    final vConsensus = trText('aiConsensus', check.aiConsensus);
    final vCaveats = trText('caveats', check.caveats);
    final vSensitivity = trText('sensitivity', check.sensitivity);
    final vEvidence = (tr?['evidence'] is List)
        ? (tr!['evidence'] as List)
            .map((e) => {
                  'angle': (e['angle'] ?? '') as String,
                  'text': (e['text'] ?? '') as String
                })
            .toList()
        : check.evidence;
    final vQuestions = (tr?['questions'] is List)
        ? (tr!['questions'] as List)
            .map((e) => {
                  'q': (e['q'] ?? '') as String,
                  'a': (e['a'] ?? '') as String,
                  'tag': (e['tag'] ?? '') as String
                })
            .toList()
        : check.questions;
    final vChanges = (tr?['changes'] is List)
        ? (tr!['changes'] as List).map((e) => e as String).toList()
        : check.changes;
    return Scaffold(
      appBar:
          AppBar(title: Text('Claim #${check.number.toString().padLeft(3, '0')}')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (check.isLight) ...[
          Container(
            width: double.infinity,
            color: kPanel,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Text(
              resolving
                  ? 'Fetching the full record\u2026'
                  : 'Showing the summary record \u2014 the full evidence loads with a connection.',
              style: const TextStyle(color: kMuted, fontSize: 12),
            ),
          ),
          const SizedBox(height: 12),
        ],
        Text(check.claim,
            style: const TextStyle(
                color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
        if (check.translation != null) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: kGold)),
              onPressed: onToggleTranslation,
              child: Text(
                  translated
                      ? (check.translation!['backLabel'] as String? ??
                          'Read in English')
                      : (check.translation!['buttonLabel'] as String? ??
                          'Read in your language'),
                  style: const TextStyle(color: kGold)),
            ),
          ),
        ],
        const SizedBox(height: 10),
        if (check.priorCheck != null) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              border: Border.all(color: kGold),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      'Checked by ${check.priorCheck!['publisher']} \u2014 their verdict: ${check.verdict}${check.priorCheck!['date']!.isEmpty ? '' : ' \u00b7 ${check.priorCheck!['date']}'}',
                      style: const TextStyle(color: kCream)),
                  const SizedBox(height: 4),
                  const Text(
                      'Another fact-checker made this check; it is recorded here at the filer\u2019s request. The Shield has not checked this claim itself.',
                      style: TextStyle(color: kMuted, fontSize: 13)),
                  if (check.priorCheck!['url']!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    InkWell(
                      onTap: () => launchUrl(
                          Uri.parse(check.priorCheck!['url']!),
                          mode: LaunchMode.externalApplication),
                      child: const Text('Read their check',
                          style: TextStyle(
                              color: kGold,
                              decoration: TextDecoration.underline)),
                    ),
                  ],
                ]),
          ),
          const SizedBox(height: 12),
        ],
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: verdictColor(check.verdict).withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
                tr?['verdictLabel'] as String? ??
                    displayVerdict(check.verdict, check.form),
                style: TextStyle(
                    color: verdictColor(check.verdict),
                    fontWeight: FontWeight.bold)),
          ),
          if (check.hasConfidence) ...[
            const SizedBox(width: 10),
            Text(
                '${lab('confidence', 'Confidence')} ${check.confidencePct}% (${tr?['confidenceLabel'] as String? ?? check.confidenceLabel})',
                style: const TextStyle(color: kMuted)),
          ],
        ]),
        const SizedBox(height: 6),
        Text(
            check.priorCheck != null
                ? 'Checked by ${check.priorCheck!['publisher']} \u2014 recorded at the filer\u2019s request'
                : check.checkedAt.isNotEmpty
                    ? 'Checked ${fmtCheckedAt(check.checkedAt)}'
                    : 'Checked ${check.checkedDate}',
            style: const TextStyle(color: kMuted, fontSize: 13)),
        if (check.volatile) ...[
          const SizedBox(height: 6),
          Text(
              'Facts like these can move \u2014 this verdict speaks as of ${check.checkedDate}.',
              style: const TextStyle(color: kMuted, fontSize: 13)),
        ],
        if (heat > 1) ...[
          const SizedBox(height: 6),
          Text(
              goingAround
                  ? 'Going around \u2014 checked $heat times'
                  : 'Checked $heat times',
              style: const TextStyle(color: kMuted, fontSize: 13)),
        ],
        if (claimCorrections.isNotEmpty) ...[
          const SizedBox(height: 6),
          // Tappable since v0.9.51 (Tam, 2026-12-22): the line used
          // to be plain text that promised the record and went
          // nowhere. It opens the correction record itself.
          InkWell(
            onTap: () =>
                showCorrectionRecordSheet(context, check, claimCorrections),
            child: const Text('Corrected \u2014 see the record',
                style: TextStyle(
                    color: kGold,
                    fontSize: 13,
                    decoration: TextDecoration.underline)),
          ),
        ],
        if (check.hash.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
              'Record hash (SHA-256): ${check.hash}',
              style: const TextStyle(color: kMuted, fontSize: 12)),
          const SizedBox(height: 2),
          Text(
              check.hashMatches
                  ? '✓ Verified on this device — this record matches its published fingerprint.'
                  : '⚠ This record does not match its published fingerprint.',
              style: TextStyle(
                  color: check.hashMatches ? kGold : const Color(0xFFE57373),
                  fontSize: 12)),
        ],
        const SizedBox(height: 12),
        _WatchButton(checkNumber: check.number),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
                side: const BorderSide(color: kGold)),
            onPressed: () => shareCheckCard(context, check),
            icon: const Icon(Icons.share, color: kGold, size: 18),
            label: const Text('Share the verdict card',
                style: TextStyle(color: kGold)),
          ),
        ),
        if (check.refreshOf != null) ...[
          const SizedBox(height: 6),
          Text(
              'This claim is a refresh of Claim #${check.refreshOf!.toString().padLeft(3, '0')} \u2014 the original record is kept.',
              style: const TextStyle(color: kMuted, fontSize: 13)),
        ],
        const SizedBox(height: 16),
        Text(vRestatement, style: const TextStyle(color: kCream)),
        const SizedBox(height: 16),
        if (vChanges.isNotEmpty) ...[
          _H(lab('whatChanged', 'What changed')),
          ...vChanges.map((t) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('\u2022 ',
                          style: TextStyle(color: kGold)),
                      Expanded(
                          child: Text(t,
                              style: const TextStyle(color: kCream))),
                    ]),
              )),
          const SizedBox(height: 16),
        ],
        if (vEvidence.isNotEmpty) ...[
          _H(lab('evidenceHeading', 'Evidence — five angles')),
        ...vEvidence.map((e) => Padding(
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
        ],
        if (vCounter.isNotEmpty) ...[
          _H(lab('strongest', 'Strongest evidence against this verdict')),
        Text(vCounter, style: const TextStyle(color: kCream)),
          const SizedBox(height: 16),
        ],
        if (vConsensus.isNotEmpty) ...[
          _H(lab('whatOtherAis', 'What other AIs think')),
          if (panelDegradedNote(check.aiConsensus) != null) ...[
            Text(panelDegradedNote(check.aiConsensus)!,
                style: const TextStyle(color: kGold)),
            const SizedBox(height: 6),
          ],
          Text(vConsensus, style: const TextStyle(color: kCream)),
          const SizedBox(height: 16),
        ],
        if (vCaveats.isNotEmpty) ...[
          _H(lab('caveats', 'Caveats')),
        Text(vCaveats, style: const TextStyle(color: kCream)),
          const SizedBox(height: 16),
        ],
        if (vQuestions.isNotEmpty) ...[
          _H(lab('questionsHeading', 'Questions this claim turns on')),
          ...vQuestions.asMap().entries.map((entry) {
            final q = entry.value;
            final origTag = entry.key < check.questions.length
                ? check.questions[entry.key]['tag']
                : q['tag'];
            return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(q['q']!,
                          style: const TextStyle(
                              color: kCream, fontWeight: FontWeight.w600)),
                      Text(q['a']!, style: const TextStyle(color: kCream)),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: verdictColor(origTag == 'Supported'
                                  ? 'TRUE'
                                  : origTag == 'Refuted'
                                      ? 'FALSE'
                                      : 'UNVERIFIABLE')
                              .withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(q['tag']!,
                            style: TextStyle(
                                color: verdictColor(origTag == 'Supported'
                                    ? 'TRUE'
                                    : origTag == 'Refuted'
                                        ? 'FALSE'
                                        : 'UNVERIFIABLE'),
                                fontSize: 12,
                                fontWeight: FontWeight.bold)),
                      ),
                    ]),
              );
          }),
          const SizedBox(height: 16),
        ],
        if (vSensitivity.isNotEmpty) ...[
          Text.rich(TextSpan(children: [
            TextSpan(
                text: '${lab('whatWouldChange', 'What would change this verdict:')} ',
                style: const TextStyle(
                    color: kCream, fontWeight: FontWeight.bold)),
            TextSpan(
                text: vSensitivity,
                style: const TextStyle(color: kCream)),
          ])),
          const SizedBox(height: 16),
        ],
        if (check.sources.isNotEmpty) ...[
          _H(lab('sources', 'Sources')),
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
        ],
        const SizedBox(height: 24),
        const _H('Has something changed?'),
        const Text(
            'You can ask the Shield to check this claim again \u2014 at most once every 24 hours. The original record always stays.',
            style: TextStyle(color: kMuted)),
        const SizedBox(height: 10),
        _RefreshButton(check: check),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            await Clipboard.setData(ClipboardData(
                text:
                    'https://shieldoflight.net/check/${check.number}'));
            messenger.showSnackBar(const SnackBar(
                content: Text('Verdict link copied — share it anywhere.')));
          },
          icon: const Icon(Icons.link, color: kGold),
          label:
              const Text('Copy verdict link', style: TextStyle(color: kCream)),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            await Clipboard.setData(
                ClipboardData(text: claimCitation(check)));
            messenger.showSnackBar(
                const SnackBar(content: Text('Citation copied')));
          },
          icon: const Icon(Icons.format_quote, color: kGold),
          label: const Text('Cite this verdict',
              style: TextStyle(color: kCream)),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            await Clipboard.setData(
                ClipboardData(text: claimEmbedSnippet(check)));
            messenger.showSnackBar(
                const SnackBar(content: Text('Embed code copied \u2014 for a website you control, not social comments')));
          },
          icon: const Icon(Icons.code, color: kGold),
          label: const Text('Copy embed code (for websites)',
              style: TextStyle(color: kCream)),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            try {
              // Timeouts (v0.9.33; device finding C6): with none,
              // an offline tap hung silently and the honest notice
              // below never surfaced.
              final client = HttpClient()
                ..connectionTimeout = const Duration(seconds: 10);
              final req = await client.getUrl(Uri.parse(
                  'https://shieldoflight.net/cards/check-${check.number}.png'));
              final resp =
                  await req.close().timeout(const Duration(seconds: 10));
              if (resp.statusCode != 200) {
                throw Exception('card fetch ${resp.statusCode}');
              }
              final bytes = await resp
                  .fold<List<int>>(
                      <int>[], (acc, chunk) => acc..addAll(chunk))
                  .timeout(const Duration(seconds: 10));
              client.close();
              await Share.shareXFiles(
                [
                  XFile.fromData(Uint8List.fromList(bytes),
                      name: 'shield-claim-${check.number}.png',
                      mimeType: 'image/png')
                ],
                text:
                    'Claim #${check.number.toString().padLeft(3, '0')} \u2014 ${displayVerdict(check.verdict, check.form)} (${check.confidencePct}%) \u00b7 https://shieldoflight.net/check/${check.number}',
                subject:
                    'Claim #${check.number.toString().padLeft(3, '0')} \u2014 ${displayVerdict(check.verdict, check.form)} (${check.confidencePct}%)',
              );
            } catch (_) {
              messenger.showSnackBar(const SnackBar(
                  content: Text(
                      'Could not fetch the verdict card \u2014 check your connection and try again.')));
            }
          },
          icon: const Icon(Icons.image, color: kGold),
          label: const Text('Share the verdict card',
              style: TextStyle(color: kCream)),
        ),
        const SizedBox(height: 24),
        const _H('Think we got something wrong?'),
        const Text(
            'Disagreement is welcome here \u2014 but it must bring evidence. A challenge is reviewed on its evidence alone; if it holds up, the fix is published on the record, where everyone can see it.',
            style: TextStyle(color: kCream)),
        const SizedBox(height: 10),
        ChallengeVerdictButton(
            recordType: 'claim', number: check.number, prominent: true),
        const SizedBox(height: 10),
        ReportRecordButton(recordType: 'claim', number: check.number),
        const SizedBox(height: 24),
        Center(
          child: Text.rich(
            TextSpan(children: [
              const TextSpan(
                  text: 'Heard a claim like this one? ',
                  style: TextStyle(color: kMuted)),
              TextSpan(
                text: 'File it',
                style: const TextStyle(
                    color: kGold, decoration: TextDecoration.underline),
                recognizer: TapGestureRecognizer()
                  ..onTap = () {
                    if (Navigator.of(context).canPop()) {
                      Navigator.of(context).pop();
                    }
                    tabSwitcher?.call(1);
                  },
              ),
              const TextSpan(
                  text: ' \u2014 and hold it to the light.',
                  style: TextStyle(color: kMuted)),
            ]),
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: 24),
      ]),
    );
  }
}

class _RefreshButton extends StatefulWidget {
  final Check check;
  const _RefreshButton({required this.check});
  @override
  State<_RefreshButton> createState() => _RefreshButtonState();
}

class _RefreshButtonState extends State<_RefreshButton> {
  bool _sending = false;
  bool _notify = false;
  final _emailController = TextEditingController();

  @override
  void initState() {
    super.initState();
    savedNotifyEmail().then((e) {
      if (mounted && e.isNotEmpty && _emailController.text.isEmpty) {
        _emailController.text = e;
      }
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _tap() async {
    final email = _notify ? _emailController.text.trim() : '';
    if (_notify && !looksLikeEmail(email)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'An email is needed to notify you \u2014 add a valid one, or switch Notify off to request without an email.')));
      return;
    }
    setState(() => _sending = true);
    final (status, msg) = await postRefresh(widget.check.number,
        widget.check.claim,
        email: email);
    if (status == 200) {
      if (email.isNotEmpty) await rememberNotifyEmail(email);
      await recordRefreshRequest(widget.check.claim, widget.check.number);
    }
    if (!mounted) return;
    setState(() => _sending = false);
    if (status == 426) {
      await showVersionRetiredDialog(context);
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          value: _notify,
          onChanged: (v) => setState(() => _notify = v),
          title: const Text('Notify me when the refreshed verdict is ready',
              style: TextStyle(color: kCream)),
          subtitle: const Text(
              'The refreshed verdict is emailed to the address below when it is ready \u2014 and so is any later refresh or correction of this claim.',
              style: TextStyle(color: kMuted)),
          activeThumbColor: kGold,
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
                hintText: 'Your email for the refreshed verdict',
                hintStyle: const TextStyle(color: kMuted),
                filled: true,
                fillColor: kPanel,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none),
              ),
            ),
          ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _sending ? null : _tap,
          icon: const Icon(Icons.refresh, color: kGold),
          label: Text(_sending ? 'Requesting\u2026' : 'Hold it up again',
              style: const TextStyle(color: kCream)),
        ),
      ],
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
  final Future<void> Function(String, {bool queued, String? fid}) onFiled;
  final ValueChanged<FiledRequest>? onRemove;
  final List<FiledRequest> requests;
  final List<Check> checks;
  final List<BaitSummary> summaries;
  const ClaimPage(
      {super.key,
      required this.prefill,
      required this.onPrefillConsumed,
      required this.onFiled,
      this.onRemove,
      this.requests = const [],
      this.checks = const [],
      this.summaries = const []});
  @override
  State<ClaimPage> createState() => _ClaimPageState();
}

class _ClaimPageState extends State<ClaimPage> {
  final _controller = TextEditingController();
  final _emailController = TextEditingController();

  @override
  void initState() {
    super.initState();
    savedNotifyEmail().then((e) {
      if (mounted && e.isNotEmpty && _emailController.text.isEmpty) {
        _emailController.text = e;
      }
    });
  }
  bool _notify = false;
  bool _ocrBusy = false;
  bool _shotBusy = false;
  bool _voiceBusy = false;
  bool _sending = false;
  bool _introOpen = false;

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

  // File a screenshot instead (v0.9.29): the image goes to the node,
  // which reads the claim out of it. The on-device OCR button above
  // keeps text on the phone; this one hands the reading to the
  // Shield, so awkward crops and screenshots-of-screenshots still
  // file. The request is recorded under a picture label while the
  // node reads it \u2014 the claim text is not known on-device, so the
  // entry waits in Your requests like any other pending filing.
  Future<void> _fileScreenshot() async {
    final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85);
    if (picked == null) return;
    // No-text warning (Tam, 2026-12-20 — the same warning the web
    // shows): the Shield checks claims, and an image with no text
    // in it carries no claim it can read. The phone's own text
    // recognizer looks first; if it finds nothing, the filer is
    // warned and chooses — file it anyway, or don't. A recognizer
    // failure abstains: the warning must never break a filing.
    var hasText = true;
    final ocr = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final found =
          await ocr.processImage(InputImage.fromFile(File(picked.path)));
      hasText = found.text.trim().isNotEmpty;
    } catch (_) {
      hasText = true;
    } finally {
      ocr.close();
    }
    if (!hasText && mounted) {
      final anyway = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('No text in that image'),
          content: const Text(
              'The Shield checks claims, and this image has no text it can read \u2014 so there is no claim in it to check. File it anyway?'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text("Don't file")),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('File it anyway')),
          ],
        ),
      );
      if (anyway != true) return;
    }
    final email = _notify ? _emailController.text.trim() : '';
    if (_notify && !looksLikeEmail(email)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'An email is needed to notify you \u2014 add a valid one above, or turn Notify off to file without an email.')));
      }
      return;
    }
    setState(() => _shotBusy = true);
    try {
      final b64 = base64Encode(await picked.readAsBytes());
      // The cap matches the intake endpoint's (and the web's):
      // 2,000,000 base64 characters, about 1.5 MB of image. The
      // picker above already shrank the image to the web's recipe
      // (1600px, JPEG 85); this line only refuses what the server
      // itself would refuse (aligned 2026-12-20 — the app used to
      // turn away images the web would have accepted).
      if (b64.length > 2000000) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'That image is too large to send \u2014 try a tighter screenshot.')));
        }
        return;
      }
      if (email.isNotEmpty) await rememberNotifyEmail(email);
      final (status, serverError, filingId) =
          await postScreenshotStatus(b64, email);
      if (status == 200) {
        await widget.onFiled(
            '\u{1F5BC} Screenshot \u2014 the claim is being read from your image',
            fid: filingId);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(email.isNotEmpty
                  ? 'Held to the light \u2014 the verdict will be emailed to you when it is ready.'
                  : 'Held to the light \u2014 the Shield is reading your screenshot. The verdict will appear in the library.')));
        }
      } else if (status == 426) {
        if (mounted) await showVersionRetiredDialog(context);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(serverError ??
                (status == 0
                    ? 'Could not reach the Shield \u2014 check your connection and try again.'
                    : 'The Shield could not take that screenshot just now. Please try again.'))));
      }
    } finally {
      if (mounted) setState(() => _shotBusy = false);
    }
  }

  // Voice filing (v0.9.29): the mic beside the claim field asks
  // Android's speech recognizer (the shield/voice channel in
  // MainActivity) and drops the transcript into the field, where it
  // can be edited before filing like anything typed.
  static const _voiceChannel = MethodChannel('shield/voice');

  Future<void> _startVoice() async {
    setState(() => _voiceBusy = true);
    try {
      final text = await _voiceChannel.invokeMethod<String>('startVoice');
      if (text != null && text.trim().isNotEmpty && mounted) {
        setState(() => _controller.text = text.trim());
      }
    } on PlatformException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e.code == 'unavailable'
                ? 'Voice filing is not available on this device.'
                : 'Voice filing did not work just now \u2014 typing still works.')));
      }
    } catch (_) {
      // A missing channel (an older native side) must never break filing.
    } finally {
      if (mounted) setState(() => _voiceBusy = false);
    }
  }

  Future<void> _submit() async {
    final claim = _controller.text.trim();
    if (claim.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter or share a claim first.')));
      return;
    }
    final claimProblem = filingProblem(claim, 'claim');
    if (claimProblem != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(claimProblem)));
      return;
    }
    final email = _notify ? _emailController.text.trim() : '';
    if (_notify && !looksLikeEmail(email)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'An email is needed to notify you — add a valid one above, or turn Notify off to file without an email.')));
      return;
    }
    setState(() => _sending = true);
    if (email.isNotEmpty) await rememberNotifyEmail(email);
    final (status, serverError, priorBody) =
        await postClaimPriorStatus(claim, email);
    final filingId = priorBody?['id'] as String?;
    if (status == 200 &&
        priorBody != null &&
        priorBody['priorMatch'] is Map &&
        priorBody['id'] is String) {
      if (!mounted) return;
      final choice = await showPriorMatchSheet(context,
          (priorBody['priorMatch'] as Map).cast<String, dynamic>());
      if (choice == 'none') {
        await postPriorDecide(filingId!, 'none');
        _controller.clear();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('All good \u2014 nothing was recorded.')));
          setState(() => _sending = false);
        }
        return;
      }
      if (choice == 'record' || choice == 'full') {
        final decideResult = await postPriorDecide(filingId!, choice!);
        if (decideResult == 'recheck_too_soon') {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text(
                    'This claim was checked less than 24 hours ago \u2014 the Shield re-checks a claim at most once a day, the same rule as a refresh. The existing record stands.')));
            setState(() => _sending = false);
          }
          return;
        }
        if (decideResult != 'ok') {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text(
                    'The Shield could not be reached to record your choice \u2014 the filing stays on hold and fades within the hour.')));
            setState(() => _sending = false);
          }
          return;
        }
      } else {
        // The sheet closed without a choice: the filing stays held
        // and fades on its own; never pretend it was filed.
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'That filing is on hold \u2014 file it again whenever you are ready to choose.')));
          setState(() => _sending = false);
        }
        return;
      }
    }
    if (status == 200) {
      await widget.onFiled(claim, fid: filingId);
      _controller.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(email.isNotEmpty
                ? 'Held to the light — the verdict will be emailed to you when it is ready.'
                : 'Held to the light — the Shield has it now. The verdict will appear in the library.')));
      }
    } else if (status == 0) {
      await queueOutbox('claim', claim, email, claim);
      await widget.onFiled(claim, queued: true);
      _controller.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'No connection — your claim is queued on this device and will be held to the light as soon as you are back online.')));
      }
    } else if (status == 426) {
      if (mounted) await showVersionRetiredDialog(context);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(serverError ??
              'The Shield could not take that claim just now. Please try again.')));
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    // The submit button is pinned below the scroll area (D4-04): at
    // maximum font size the enlarged form pushes it below the fold if
    // it rides in the scroll — pinned under a SafeArea, it stays
    // reachable at any text scale and clear of the nav bar.
    // Landscape room (N5, 2026-12-19): in short viewports the title
    // shrinks and the explainer steps aside — the form is the content.
    final compact = MediaQuery.of(context).size.height < 460;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.all(16), children: [
      Text('Into the light',
          style: TextStyle(
              color: kCream,
              fontSize: compact ? 18 : 22,
              fontWeight: FontWeight.bold)),
      if (!compact) ...[
        const SizedBox(height: 6),
        // The instructions are a fold now (Tam, .41 session,
        // 2026-12-20): collapsed by default, tapped open - the
        // form is the content. Web twin is live.
        InkWell(
          onTap: () => setState(() => _introOpen = !_introOpen),
          child: Row(children: [
            const Text('How filing works',
                style: TextStyle(color: kGold)),
            Icon(_introOpen ? Icons.expand_less : Icons.expand_more,
                color: kGold, size: 20),
          ]),
        ),
        if (_introOpen) ...[
          const SizedBox(height: 4),
          const Text(
              'However it arrives — typed, pasted, spoken, shared from another app, or read from a screenshot. No account. If the claim has already been checked — by the Shield or another fact-checker — you get that verdict instantly. Most other claims are checked within 3 minutes, with more complex claims taking up to 20 minutes; early signals are not a verdict.',
              style: TextStyle(color: kMuted)),
        ],
      ],
      SizedBox(height: compact ? 8 : 12),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: TextField(
            controller: _controller,
            maxLines: 4,
            decoration: InputDecoration(
              hintText: 'Paste the claim, the post, or the link…',
              filled: true,
              fillColor: kPanel,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none),
            ),
          ),
        ),
        IconButton(
          onPressed: _voiceBusy ? null : _startVoice,
          icon: const Icon(Icons.mic, color: kGold),
          tooltip: 'Say the claim instead',
        ),
      ]),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _ocrBusy ? null : _pickScreenshot,
        icon: _ocrBusy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.image_search, color: kGold),
        label: const Text('Read a screenshot (text and image stay on your phone)',
            style: TextStyle(color: kCream)),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _shotBusy ? null : _fileScreenshot,
        icon: _shotBusy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.add_photo_alternate, color: kGold),
        label: const Text('File a screenshot instead',
            style: TextStyle(color: kCream)),
      ),
      SwitchListTile(
        value: _notify,
        onChanged: (v) => setState(() => _notify = v),
        title: const Text('Notify me when the verdict is ready',
            style: TextStyle(color: kCream)),
        subtitle: const Text(
            'The verdict is emailed to the address below when it is ready \u2014 and so is any later refresh or correction of this claim.',
            style: TextStyle(color: kMuted)),
        activeThumbColor: kGold,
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
              hintText: 'Your email for the verdict',
              hintStyle: const TextStyle(color: kMuted),
              filled: true,
              fillColor: kPanel,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none),
            ),
          ),
        ),
      const SizedBox(height: 28),
      const Text('Your requests',
          style: TextStyle(
              color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      if (widget.requests.isEmpty)
        const Text(
            'Nothing here yet. What you hold to the light is kept on this device; once checked, the verdict arrives by email and joins the public library.',
            style: TextStyle(color: kMuted))
      else ...[
        const Text('What you have held to the light, kept on this device.',
            style: TextStyle(color: kMuted)),
        const SizedBox(height: 8),
        ...widget.requests.map((r) => Card(
              color: kPanel,
              margin: const EdgeInsets.symmetric(vertical: 6),
              child: ListTile(
                title: Text(
                    // A closed screenshot row speaks in the past
                    // tense (2026-12-20): "being read" over a
                    // finished ending contradicts itself.
                    r.outcome != null &&
                            r.claim ==
                                '\u{1F5BC} Screenshot \u2014 the claim is being read from your image'
                        ? '\u{1F5BC} Screenshot \u2014 filed from your image'
                        : r.claim,
                    style: const TextStyle(color: kCream)),
                subtitle: Text(
                    r.queued
                        ? 'Queued — will be sent when you are back online'
                        : r.checkNumber != null
                            ? 'Checked \u2713 \u00b7 ${r.verdict}${r.confidencePct != null ? ' \u00b7 ${r.confidencePct}%' : ''} — tap to read the check'
                            : r.dedupedNumber != null
                                ? 'Already on the record \u2713 \u00b7 ${r.verdict}${r.confidencePct != null ? ' \u00b7 ${r.confidencePct}%' : ''} — tap to read the check'
                            : r.summaryId != null
                                ? 'Summarised \u2713 \u00b7 Summary #${r.summaryId!.toString().padLeft(3, '0')} \u00b7 ${r.verdict} — tap to read the summary'
                                : r.refused != null
                                    ? 'Not filed \u00b7 ${r.refused}'
                                    : r.outcome == 'no-claim'
                                        ? 'No claim found in that image \u2014 nothing was filed.'
                                        : r.outcome == 'not-a-claim'
                                            ? 'No claim to check in that filing \u2014 nothing was filed.'
                                            : r.outcome == 'gone'
                                            ? 'No verdict was recorded for this filing.'
                                            : r.outcome == 'published' &&
                                                    r.outcomeNumber != null
                                                ? 'Checked \u2713 \u00b7 Claim #${r.outcomeNumber!.toString().padLeft(3, '0')} \u2014 find it in the library'
                                    : r.refreshOf != null
                                    ? 'Refresh of Claim #${r.refreshOf!.toString().padLeft(3, '0')} \u00b7 awaiting the refreshed verdict'
                                    : 'Held to the light ${r.filedAt} \u00b7 awaiting its verdict',
                    style: const TextStyle(color: kMuted)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (r.checkNumber != null ||
                        r.dedupedNumber != null ||
                        r.summaryId != null)
                      const Icon(Icons.chevron_right, color: kGold),
                    if (widget.onRemove != null)
                      IconButton(
                        icon: const Icon(Icons.delete_outline,
                            color: kMuted, size: 20),
                        tooltip: 'Remove from this device',
                        onPressed: () =>
                            confirmRemoveRequest(context, r, widget.onRemove),
                      ),
                  ],
                ),
                onTap: (r.checkNumber == null &&
                        r.dedupedNumber == null &&
                        r.summaryId == null)
                    ? null
                    : () {
                        if (r.checkNumber != null || r.dedupedNumber != null) {
                          final matches = widget.checks.where((c) =>
                              c.number == (r.checkNumber ?? r.dedupedNumber));
                          if (matches.isNotEmpty) {
                            Navigator.of(context).push(MaterialPageRoute(
                                builder: (_) =>
                                    CheckDetailPage(check: matches.first)));
                          }
                        } else {
                          final ms = widget.summaries
                              .where((b) => b.id == r.summaryId);
                          if (ms.isNotEmpty) {
                            final b = ms.first;
                            showDialog<void>(
                              context: context,
                              builder: (_) => AlertDialog(
                                backgroundColor: kPanel,
                                title: Text(b.headline,
                                    style: const TextStyle(
                                        color: kCream, fontSize: 17)),
                                content: SingleChildScrollView(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text('\u{1F50D} ${b.verdict}',
                                          style: const TextStyle(
                                              color: kGold,
                                              fontWeight: FontWeight.bold)),
                                      const SizedBox(height: 10),
                                      Text(b.comment,
                                          style: const TextStyle(
                                              color: kCream, height: 1.4)),
                                    ],
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(context).pop(),
                                    child: const Text('Close',
                                        style: TextStyle(color: kGold)),
                                  ),
                                ],
                              ),
                            );
                          }
                        }
                      },
              ),
            )),
      ],
        ]),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: GlowButton(
            child: FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: kGold,
                  foregroundColor: kInk,
                  padding: const EdgeInsets.symmetric(vertical: 14)),
              onPressed: _sending ? null : _submit,
              child: Text(
                  _sending ? 'Holding to the light\u2026' : 'Hold it to the light',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 16)),
            ),
          ),
        ),
      ),
    ]);
  }
}

// ---------- Clickbait Summary ----------

class ClickbaitPage extends StatefulWidget {
  final ValueChanged<FiledRequest>? onRemove;
  final List<FiledRequest> requests;
  final List<BaitSummary> summaries;
  final String? prefill;
  final VoidCallback onPrefillConsumed;
  final Future<void> Function(String, {bool queued, String? fid})?
      onFiled;
  const ClickbaitPage(
      {super.key,
      this.onRemove,
      required this.requests,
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
  bool _notify = false;

  @override
  void initState() {
    super.initState();
    savedNotifyEmail().then((e) {
      if (mounted && e.isNotEmpty && _emailController.text.isEmpty) {
        _emailController.text = e;
      }
    });
  }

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
    final baitProblem = filingProblem(link, 'clickbait');
    if (baitProblem != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(baitProblem)));
      return;
    }
    final baitEmail = _notify ? _emailController.text.trim() : '';
    if (_notify && !looksLikeEmail(baitEmail)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'An email is needed to notify you — add a valid one, or turn Notify off to file without an email.')));
      return;
    }
    setState(() => _sending = true);
    if (baitEmail.isNotEmpty) await rememberNotifyEmail(baitEmail);
    final (status, serverError, filingId) =
        await postIntakeStatus('clickbait', link, baitEmail);
    if (status == 200) {
      await widget.onFiled?.call(link, fid: filingId);
      _controller.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(baitEmail.isNotEmpty
                ? 'The Shield has it — the summary will be emailed to you when it is ready.'
                : 'The Shield has it — the summary will appear in The Spoils, in the Library, when it is ready.')));
      }
    } else if (status == 0) {
      await queueOutbox('clickbait', link, baitEmail,
          '\u{1F50D} Clickbait summary: $link');
      await widget.onFiled?.call(link, queued: true);
      _controller.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'No connection — your link is queued on this device and will be summarised as soon as you are back online.')));
      }
    } else if (status == 426) {
      if (mounted) await showVersionRetiredDialog(context);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(serverError ??
              'The Shield could not take that claim just now. Please try again.')));
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    // The submit button is pinned below the scroll area — the same
    // treatment the claim form got (D4-04), at Tam's direction: at
    // maximum font size the enlarged form pushes it below the fold if
    // it rides in the scroll; pinned under a SafeArea it stays
    // reachable at any text scale and clear of the nav bar.
    // Landscape room (N5, 2026-12-19): same compact treatment as the
    // claim form — smaller title, explainer steps aside.
    final compact = MediaQuery.of(context).size.height < 460;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.all(16), children: [
      Text('Clickbait Summary 🔍',
          style: TextStyle(
              color: kCream,
              fontSize: compact ? 18 : 22,
              fontWeight: FontWeight.bold)),
      if (!compact) ...[
        const SizedBox(height: 6),
        const Text(
            'Paste the link everyone is teasing. The Shield reads it for you, pulls out the answer the headline is hiding, and writes a short summary you can copy-paste — so nobody has to waste the click.',
            style: TextStyle(color: kMuted)),
      ],
      SizedBox(height: compact ? 8 : 14),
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
      SwitchListTile(
        value: _notify,
        onChanged: (v) => setState(() => _notify = v),
        title: const Text('Notify me when the summary is ready',
            style: TextStyle(color: kCream)),
        subtitle: const Text(
            'The summary is emailed to the address below when it is ready.',
            style: TextStyle(color: kMuted)),
        activeThumbColor: kGold,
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
              hintText: 'Your email for the summary',
              hintStyle: const TextStyle(color: kMuted),
              filled: true,
              fillColor: kPanel,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none),
            ),
          ),
        ),
      const SizedBox(height: 12),
      const Text(
          'With Notify on, the summary is emailed back to you when it is ready. Either way it joins The Spoils in the Library.',
          style: TextStyle(color: kMuted, fontSize: 12)),
      const SizedBox(height: 28),
      const Text('Your catches',
          style: TextStyle(
              color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      if (widget.requests.isEmpty)
        const Text(
            'Nothing here yet. Links you send for summary are kept on this device; once summarised, the answer joins The Spoils in the Library.',
            style: TextStyle(color: kMuted))
      else ...[
        const Text('Links you have sent for summary, kept on this device.',
            style: TextStyle(color: kMuted)),
        const SizedBox(height: 8),
        ...widget.requests.map((r) => Card(
              color: kPanel,
              margin: const EdgeInsets.symmetric(vertical: 6),
              child: ListTile(
                title: Text(
                    r.claim.replaceFirst('\u{1F50D} Clickbait summary: ', ''),
                    style: const TextStyle(color: kCream)),
                subtitle: Text(
                    r.queued
                        ? 'Queued \u2014 will be sent when you are back online'
                        : r.summaryId != null
                            ? 'Summarised \u2713 \u00b7 Summary #${r.summaryId!.toString().padLeft(3, '0')} \u00b7 ${r.verdict} \u2014 tap to read the summary'
                            : 'Sent to the Shield ${r.filedAt} \u00b7 awaiting its summary',
                    style: const TextStyle(color: kMuted)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (r.summaryId != null)
                      const Icon(Icons.chevron_right, color: kGold),
                    if (widget.onRemove != null)
                      IconButton(
                        icon: const Icon(Icons.delete_outline,
                            color: kMuted, size: 20),
                        tooltip: 'Remove from this device',
                        onPressed: () =>
                            confirmRemoveRequest(context, r, widget.onRemove),
                      ),
                  ],
                ),
                onTap: r.summaryId == null
                    ? null
                    : () {
                        final ms = widget.summaries
                            .where((b) => b.id == r.summaryId);
                        if (ms.isNotEmpty) {
                          final b = ms.first;
                          showDialog<void>(
                            context: context,
                            builder: (_) => AlertDialog(
                              backgroundColor: kPanel,
                              title: Text(b.headline,
                                  style: const TextStyle(
                                      color: kCream, fontSize: 17)),
                              content: SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('\u{1F50D} ${b.verdict}',
                                        style: const TextStyle(
                                            color: kGold,
                                            fontWeight: FontWeight.bold)),
                                    const SizedBox(height: 10),
                                    Text(b.comment,
                                        style: const TextStyle(
                                            color: kCream, height: 1.4)),
                                  ],
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.of(context).pop(),
                                  child: const Text('Close',
                                      style: TextStyle(color: kGold)),
                                ),
                              ],
                            ),
                          );
                        }
                      },
              ),
            )),
      ],
        ]),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: GlowButton(
            child: FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: kGold,
                  foregroundColor: kInk,
                  padding: const EdgeInsets.symmetric(vertical: 14)),
              onPressed: _sending ? null : _submit,
              child: const Text('Spoil the bait',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ),
          ),
        ),
      ),
    ]);
  }
}

// ---------- Hovering icons: shield + magnifier over other apps ----------

/// The spot the bubble belongs at: where the user last left it,
/// once that has been captured (overlay_pos_x/y, in the plugin's
/// own dp terms), else Tam's spec spot. The saved offsets are
/// CLAMPED, never trusted: the plugin's drag does not clamp
/// vertically and its snap is horizontal-only, so a bubble can
/// be dragged off the top or bottom edge and released there -
/// restoring that faithfully would lose it for good. The bands
/// keep at least half the bubble on screen vertically (centre
/// within half a screen of the middle) and at least 32dp of its
/// width horizontally, so any saved spot restores grabbable.
/// Read the window's actual position and save it as the
/// user's spot. The ONLY writer of the saved spot besides the
/// overlay isolate's own close: a position is saved because
/// the window is sitting on it, never because an assert
/// computed it. (v0.9.47: extracted so the Settings toggle
/// can capture before closing — see _set.)
Future<OverlayPosition?> captureOverlaySpot() async {
  try {
    if (!await FlutterOverlayWindow.isActive()) return null;
    final pos = await FlutterOverlayWindow.getOverlayPosition();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('overlay_pos_x', pos.x);
    await prefs.setDouble('overlay_pos_y', pos.y);
    return pos;
  } catch (_) {}
  return null;
}

Future<OverlayPosition> overlaySpotTarget(
    double screenWidth, double screenHeight, double dpr) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final sx = prefs.getDouble('overlay_pos_x');
    final sy = prefs.getDouble('overlay_pos_y');
    if (sx != null && sy != null) {
      var cy = sy.clamp(-screenHeight / 2, screenHeight / 2);
      // v0.9.46: a spot lost off the TOP edge is rescued to three
      // times the lost-band depth (3 x 64dp in from the edge), not
      // merely clamped to the edge itself - at the edge the
      // recreated bubble hugs the top and is barely grabbable
      // (Tam's ruling, .45 session: "the rescue effect for the top
      // is too small, triple it"). In-band spots, the bottom edge
      // included, keep the faithful clamp: the saved spot is the
      // user's.
      if (sy < -screenHeight / 2 + 64) cy = -screenHeight / 2 + 192;
      final cx = sx.clamp(-32.0, screenWidth - 32.0);
      return OverlayPosition(cx, cy);
    }
  } catch (_) {}
  return OverlayPosition(0, screenHeight * 0.10 * dpr);
}

Future<void> showShieldOverlay(BuildContext context) async {
  final dpr = MediaQuery.of(context).devicePixelRatio;
  final screenHeight = MediaQuery.of(context).size.height;
  final screenWidth = MediaQuery.of(context).size.width;
  // Default placement history: centre-right originally, bottom-right
  // corner in v0.9.15 (too far down), a fixed 176dp spot in v0.9.16,
  // centre-right again after - every one of them woke the bubble over
  // a Settings toggle, because the toggles live in the vertical middle
  // band. v0.9.26 tried the bottom third with absolute screen pixels
  // and lost the bubble off-screen (the plugin positions relative to
  // the alignment's gravity, not the screen). Tam's spec (2026-12-18):
  // right edge, 40% up from the bottom.
  // Born at the spot (v0.9.33; the v0.9.32 judge case's visible
  // transient): startPosition travels the plugin's own native move
  // path at window creation, so the first frame already sits at
  // Tam's spot — the same value assertShieldOverlaySpot moves to —
  // instead of flashing the centre-right default on its way there.
  // The re-assert after this call still runs: it is the net for
  // the size heal's re-anchoring, no longer the placement itself.
  await FlutterOverlayWindow.showOverlay(
    width: (64 * dpr).round(),
    height: (196 * dpr).round(),
    alignment: OverlayAlignment.centerRight,
    startPosition: await overlaySpotTarget(screenWidth, screenHeight, dpr),
    flag: OverlayFlag.defaultFlag,
    overlayTitle: 'Shield of Light',
    overlayContent: 'Hovering icons are on',
    enableDrag: true,
    positionGravity: PositionGravity.auto,
  );
  await assertShieldOverlaySpot(
          dpr: dpr, screenWidth: screenWidth, screenHeight: screenHeight);
  // v0.9.47: the timed re-assert fuses that used to sit here
  // (+600/+1800 ms) are gone. They fired the saved target on a
  // clock, blind to touch, so the first drag after a rescue —
  // which passes through this very function — got yanked back
  // to the rescued spot (.46 session finding 2). The size
  // heal's re-anchoring has its own event channel
  // ('heal_resized' -> re-assert); a heal that skips it was
  // never observed separately in five builds.
}

/// Pin the bubble's logical size and Tam's spot (right edge, 40%
/// up from the bottom) on an overlay that is already showing.
/// Shared by the show path and the app-launch restore path, so a
/// window that outlived an update gets corrected in place.
Future<void> assertShieldOverlaySpot(
    {required double dpr,
    required double screenWidth,
    required double screenHeight}) async {
  // Assert the size in dp as well: showOverlay takes raw pixels, and a
  // size computed from a stale pixel ratio leaves the window crushed.
  // resizeOverlay takes dp, so this pins the logical size either way.
  try {
    await FlutterOverlayWindow.resizeOverlay(64, 196, true);
  } catch (_) {}
  // The 40% spot, in the plugin's own terms: offsets are relative to
  // the centre-right gravity, so x = 0 keeps the bubble flush with
  // the right edge, and y = +10% of the screen height moves its
  // centre from the middle (50% up) down to 40% up from the bottom.
  // The offset is small on purpose: if the direction convention ever
  // differed, the bubble would land mirrored near the top - visible
  // and draggable, never lost off-screen like v0.9.26's.
  try {
    await FlutterOverlayWindow.moveOverlay(
        await overlaySpotTarget(screenWidth, screenHeight, dpr));
  } catch (_) {}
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

class _OverlayWidgetState extends State<OverlayWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600));
  Timer? _healTimer;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.of(context).disableAnimations;
    gateAmbient(_breath, still, 0.5, reverse: true);
    // The size heal rides the breath-driven rebuilds; with the breath
    // parked (remove-animations), a slow timer keeps the P4-18 heal
    // ticking instead. Its own 2s throttle matches the cadence.
    _healTimer?.cancel();
    _healTimer = null;
    if (still) {
      _healTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        if (mounted) _healOverlaySize();
      });
    }
  }

  @override
  void dispose() {
    _healTimer?.cancel();
    _breath.dispose();
    super.dispose();
  }
  String _mode = 'bubbles'; // bubbles | claim | bait | done
  int _lastHealMs = 0;

  // The overlay service can restart under us (Samsung's overnight
  // device-care restart is the known trigger) and recreate the window
  // with the pixel and dp sizes crossed — the bubbles come back tiny
  // and clipped. The crossing cuts both ways: an install-over or a
  // resume can also bring the window back INFLATED (~dpr x too large),
  // and the unpainted part of an oversized overlay surface renders as
  // a hard black band over the app (P4-18, 2026-12-17). The overlay's
  // own logical size betrays both failures, so every build checks it
  // in both directions and re-asserts the mode's dp size.
  void _healOverlaySize() {
    final logical = MediaQuery.sizeOf(context);
    final bubbles = _mode == 'bubbles';
    final bad = bubbles
        ? (logical.width < 48 ||
            logical.height < 150 ||
            logical.width > 80 ||
            logical.height > 220)
        : (logical.width < 250 ||
            logical.height < 250 ||
            logical.width > 340 ||
            logical.height > 340);
    if (!bad) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastHealMs < 2000) return;
    _lastHealMs = now;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        FlutterOverlayWindow.resizeOverlay(
            bubbles ? 64 : 300, bubbles ? 196 : 296, true);
      } catch (_) {}
      if (bubbles) {
        // A resize can re-anchor the window to its gravity and
        // discard the placement spot; tell the main isolate to
        // re-assert it (it owns the screen metrics).
        try {
          FlutterOverlayWindow.shareData('heal_resized');
        } catch (_) {}
      }
    });
  }
  final _controller = TextEditingController();
  bool _sending = false;
  String _note = '';

  Future<void> _expand(String mode) async {
    // Preferred path: the real app panel (PanelActivity). There the
    // clipboard, focus and keyboard are all first-class citizens.
    final tapMs = DateTime.now().millisecondsSinceEpoch;
    var launched = false;
    try {
      launched = await ClipboardBridge.openPanel(mode);
    } catch (_) {}
    if (launched) {
      await Future.delayed(const Duration(milliseconds: 700));
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.reload();
        final opened = prefs.getInt('panel_opened_ts') ?? 0;
        if (opened >= tapMs - 200) {
          return; // the app panel is up; the bubbles stay as they are
        }
      } catch (_) {}
    }
    // Fallback: the overlay window panel.
    setState(() => _mode = mode);
    // Grab the clipboard FIRST, while the bubble tap is still fresh:
    // the bridge flashes Shield's transparent activity into the
    // foreground for a moment - the one state where Android allows the
    // read - and hands the text back. If Samsung blocks the silent
    // launch, this simply returns null and we fall back to the cache.
    String grabbed = '';
    try {
      grabbed = await ClipboardBridge.grab() ?? '';
    } catch (_) {}
    // Resize after the grab: these steps must never leave the panel
    // crushed into the bubble-sized window.
    try {
      await FlutterOverlayWindow.resizeOverlay(300, 296, true);
      await FlutterOverlayWindow.updateFlag(OverlayFlag.focusPointer);
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      if (grabbed.isEmpty) {
        // Fallback: the main app's clipboard memory (refreshed whenever
        // Shield itself was last in the foreground).
        final ts = prefs.getInt('clip_cache_ts') ?? 0;
        final fresh =
            DateTime.now().millisecondsSinceEpoch - ts < 2 * 60 * 60 * 1000;
        final cached = (prefs.getString('clip_cache') ?? '').trim();
        if (fresh && cached.isNotEmpty) grabbed = cached;
      }
      if (grabbed.isNotEmpty && _controller.text.trim().isEmpty) {
        _controller.text = grabbed;
        // Refresh the memory with what we just grabbed.
        await prefs.setString('clip_cache', grabbed);
        await prefs.setInt(
            'clip_cache_ts', DateTime.now().millisecondsSinceEpoch);
      } else if (_controller.text.trim().isEmpty) {
        setState(() => _note =
            'Tip: to paste, tap the field, then your keyboard\'s Clipboard button.');
      }
    } catch (_) {}
  }

  Future<void> _collapse() async {
    _clipTried = false;
    _controller.clear();
    setState(() {
      _mode = 'bubbles';
      _note = '';
    });
    await FlutterOverlayWindow.updateFlag(OverlayFlag.defaultFlag);
    await FlutterOverlayWindow.resizeOverlay(64, 196, true);
    // Same re-anchor risk as the size heal: ask the main isolate
    // to re-assert the bubble spot after this resize.
    try {
      await FlutterOverlayWindow.shareData('heal_resized');
    } catch (_) {}
  }

  Future<void> _close() async {
    // Record the OFF - and the spot the bubble was left at - HERE,
    // in the isolate that took the tap. The shareData below rides a
    // channel that depends on the main engine listening; a missed
    // event used to leave overlay_on true in the store, and the
    // bubble resurrected itself, at the fixed spot, after the next
    // install-over update (device finding, .41 session, 2026-12-20).
    try {
      final pos = await FlutterOverlayWindow.getOverlayPosition();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('overlay_pos_x', pos.x);
      await prefs.setDouble('overlay_pos_y', pos.y);
      await prefs.setBool('overlay_on', false);
    } catch (_) {}
    // shareData rides a message channel whose reply depends on the main
    // app's engine listening; if that engine is asleep the send can hang
    // forever - and it must never block the close itself.
    try {
      await FlutterOverlayWindow.shareData('overlay_off').timeout(
          const Duration(milliseconds: 350),
          onTimeout: () => null);
    } catch (_) {}
    try {
      await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
  }

  bool _clipTried = false;

  Future<String> _readClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      return (data?.text ?? '').trim();
    } catch (_) {
      return '';
    }
  }

  Future<void> _fillFromClipboard() async {
    if (_clipTried || _controller.text.trim().isNotEmpty) return;
    _clipTried = true;
    var clip = await _readClipboard();
    if (clip.isEmpty) {
      // The tap that opened this read also gives the overlay window its
      // focus - but Android settles that a beat later, so retry once.
      await Future.delayed(const Duration(milliseconds: 350));
      if (_controller.text.trim().isNotEmpty || !mounted) return;
      clip = await _readClipboard();
    }
    if (clip.isNotEmpty && _controller.text.trim().isEmpty) {
      _controller.text = clip;
    }
  }



  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _note = 'Type or paste something first.');
      return;
    }
    final kind = _mode == 'claim' ? 'claim' : 'clickbait';
    final problem = filingProblem(text, kind);
    if (problem != null) {
      setState(() => _note = problem);
      return;
    }
    setState(() {
      _sending = true;
      _note = '';
    });
    // The hovering panel files without an email (Tam,
    // 2026-12-20): the verdict surfaces in the app's Your
    // requests, never in an inbox.
    final (status, serverError, filingId) =
        await postIntakeStatus(kind, text, '');
    if (!mounted) return;
    final label =
        kind == 'claim' ? text : '\u{1F50D} Clickbait summary: $text';
    if (status == 200 || status == 0) {
      if (status == 0) {
        // Offline: the filing waits in the outbox; the main app sends
        // it when a connection returns.
        await queueOutbox(kind, text, '', label);
        await recordFiledRequest(label, queued: true);
      } else {
        await recordFiledRequest(label, fid: filingId);
      }
      await FlutterOverlayWindow.shareData('overlay_filed');
      setState(() {
        _sending = false;
        _mode = 'done';
      });
      await Future.delayed(const Duration(seconds: 2));
      if (mounted) _collapse();
    } else if (status == 426) {
      setState(() {
        _sending = false;
        _note = kVersionRetiredNote;
      });
    } else {
      setState(() {
        _sending = false;
        _note = serverError ?? 'The Shield could not take that claim just now.';
      });
    }
  }

  Widget _bubble(bool isShield, VoidCallback onTap) {
    // Accessibility (A1, 2026-12-17): the bubbles are custom-drawn tap
    // targets; give them button semantics and a spoken label.
    return Semantics(
      button: true,
      label: isShield ? 'Hold a claim to the light' : 'Summarise a link',
      child: GestureDetector(
      onTap: onTap,
      child: AnimatedBuilder(
        animation: _breath,
        builder: (context, _) => SizedBox(
          width: 64,
          height: 64,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              // breathing halo behind the render
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [
                    kGold.withValues(alpha: 0.16 + 0.20 * _breath.value),
                    kGold.withValues(alpha: 0.0),
                  ]),
                ),
              ),
              // ground shadow
              Positioned(
                bottom: 2,
                child: Container(
                  width: 34,
                  height: 8,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(4),
                    boxShadow: const [
                      BoxShadow(color: Colors.black54, blurRadius: 4)
                    ],
                  ),
                ),
              ),
              Image.asset(
                isShield
                    ? 'assets/icons/nav_shield.png'
                    : 'assets/icons/nav_magnifier.png',
                width: 54,
                height: 54,
                fit: BoxFit.contain,
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _healOverlaySize();
    if (_mode == 'bubbles') {
      return Material(
        type: MaterialType.transparency,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _bubble(true, () => _expand('claim')),
          const SizedBox(height: 10),
          _bubble(false, () => _expand('bait')),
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
        width: 288,
        height: 284,
        margin: const EdgeInsets.all(6),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: kPanel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kGold.withValues(alpha: 0.55)),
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
                    Image.asset(
                        isClaim
                            ? 'assets/icons/nav_shield.png'
                            : 'assets/icons/nav_magnifier.png',
                        width: 22,
                        height: 22),
                    const SizedBox(width: 6),
                    Text(isClaim ? 'Into the light' : 'Clickbait Summary',
                        style: const TextStyle(
                            color: kCream, fontWeight: FontWeight.bold)),
                    const Spacer(),
                    Semantics(
                      button: true,
                      label: 'Close',
                      child: GestureDetector(
                        onTap: _collapse,
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child:
                              Icon(Icons.close, color: kMuted, size: 18),
                        ),
                      ),
                    ),
                  ]),
                  TextField(
                    controller: _controller,
                    onTap: _fillFromClipboard,
                    maxLines: isClaim ? 3 : 2,
                    style: const TextStyle(color: kCream, fontSize: 14),
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 6),
                      hintText: isClaim
                          ? 'Paste the claim, the post, or the link...'
                          : 'Paste the clickbait link...',
                      hintStyle: const TextStyle(color: kMuted),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton.icon(
                        onPressed: () => _controller.clear(),
                        icon: const Icon(Icons.clear,
                            color: kMuted, size: 15),
                        label: const Text('Clear',
                            style: TextStyle(color: kMuted, fontSize: 12)),
                      ),
                    ],
                  ),
                  SizedBox(
                    height: 16,
                    child: _note.isEmpty
                        ? null
                        : Text(_note,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: kMuted, fontSize: 11)),
                  ),
                  const SizedBox(height: 4),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                            foregroundColor: kMuted,
                            side: const BorderSide(color: kMuted)),
                        onPressed: _sending ? null : _collapse,
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: kGold, foregroundColor: kInk),
                        onPressed: _sending ? null : _submit,
                        child: Text(_sending
                            ? 'Sending...'
                            : (isClaim
                                ? 'Hold it to the light'
                                : 'Spoil the bait')),
                      ),
                    ),
                  ]),
                ],
              ),
      ),
    );
  }
}

/// Forged-metal bubbles for the hovering icons: a crimson-and-gold shield
/// relic and a steel-and-glass magnifier, painted with bevels, specular
/// light and a breathing gold halo - weapons in an armoury, not app icons.
class ArmoryPainter extends CustomPainter {
  final bool isShield;
  final double glow;
  const ArmoryPainter({required this.isShield, required this.glow});

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);

    // drop shadow
    canvas.drawCircle(
        c + const Offset(0, 3),
        29,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    // breathing gold halo
    canvas.drawCircle(
        c,
        30,
        Paint()
          ..color = kGold.withValues(alpha: 0.16 + 0.14 * glow)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));

    // forged metal rim (sweep gradient reads as turned metal)
    final rim = Paint()
      ..shader = const SweepGradient(
        colors: [
          Color(0xFFF6D67C),
          Color(0xFF8A5A14),
          Color(0xFFE9B84C),
          Color(0xFF6E4410),
          Color(0xFFF6D67C),
        ],
        transform: GradientRotation(-0.6),
      ).createShader(Rect.fromCircle(center: c, radius: 29));
    canvas.drawCircle(c, 29, rim);
    canvas.drawCircle(
        c,
        29,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0xFF3A2404).withValues(alpha: 0.6));

    // enamel field
    final fieldColors = isShield
        ? const [Color(0xFF8E1B28), Color(0xFF4A0D14), Color(0xFF2A060B)]
        : const [Color(0xFF22637A), Color(0xFF12333F), Color(0xFF0A1E26)];
    canvas.drawCircle(
        c,
        24.5,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.35, -0.35),
            radius: 1.15,
            colors: fieldColors,
          ).createShader(Rect.fromCircle(center: c, radius: 24.5)));

    if (isShield) {
      _shieldGlyph(canvas, c);
    } else {
      _magnifierGlyph(canvas, c);
    }

    // specular sheen across the top-left
    canvas.save();
    canvas.translate(c.dx - 11, c.dy - 17);
    canvas.rotate(-0.5);
    canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 27, height: 10),
        Paint()..color = Colors.white.withValues(alpha: 0.13));
    canvas.restore();
  }

  void _shieldGlyph(Canvas canvas, Offset c) {
    final path = Path()
      ..moveTo(c.dx - 13, c.dy - 14)
      ..lineTo(c.dx + 13, c.dy - 14)
      ..lineTo(c.dx + 13, c.dy + 1)
      ..quadraticBezierTo(c.dx + 13, c.dy + 11, c.dx, c.dy + 16.5)
      ..quadraticBezierTo(c.dx - 13, c.dy + 11, c.dx - 13, c.dy + 1)
      ..close();
    canvas.drawPath(
        path,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFE9A8), Color(0xFFD9A441), Color(0xFFB07C24)],
          ).createShader(Rect.fromCenter(center: c, width: 28, height: 34)));
    // bevel line
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = const Color(0xFF3A2404).withValues(alpha: 0.55));
    // sun at the shield's heart, in deep ink - embossed
    final sunC = Offset(c.dx, c.dy - 3);
    final ink = Paint()..color = const Color(0xFF2E1C05);
    for (var i = 0; i < 8; i++) {
      final a = i * 3.14159265 / 4;
      canvas.drawLine(
          sunC + Offset(6.2 * _cos(a), 6.2 * _sin(a)),
          sunC + Offset(8.6 * _cos(a), 8.6 * _sin(a)),
          Paint()
            ..color = const Color(0xFF2E1C05)
            ..strokeWidth = 1.5
            ..strokeCap = StrokeCap.round);
    }
    canvas.drawCircle(sunC, 4.4, ink);
  }

  void _magnifierGlyph(Canvas canvas, Offset c) {
    final lensC = Offset(c.dx - 3.5, c.dy - 3.5);
    // bronze handle
    canvas.drawLine(
        lensC + const Offset(8.5, 8.5),
        lensC + const Offset(17.5, 17.5),
        Paint()
          ..color = const Color(0xFFB07C24)
          ..strokeWidth = 5.5
          ..strokeCap = StrokeCap.round);
    canvas.drawLine(
        lensC + const Offset(7.8, 7.8),
        lensC + const Offset(16.8, 16.8),
        Paint()
          ..color = const Color(0xFFF6D67C)
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round);
    // glass lens
    canvas.drawCircle(
        lensC,
        11.5,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.4, -0.4),
            radius: 1.1,
            colors: const [
              Color(0xFFDFF4FF),
              Color(0xFF7FC4DE),
              Color(0xFF3E7E9C),
            ],
          ).createShader(Rect.fromCircle(center: lensC, radius: 11.5)));
    // gold ring
    canvas.drawCircle(
        lensC,
        11.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..color = const Color(0xFFE9B84C));
    canvas.drawCircle(
        lensC,
        13.1,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9
          ..color = const Color(0xFF6E4410).withValues(alpha: 0.8));
    // lens glint
    canvas.save();
    canvas.translate(lensC.dx - 4, lensC.dy - 5);
    canvas.rotate(-0.6);
    canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 9.5, height: 4.2),
        Paint()..color = Colors.white.withValues(alpha: 0.55));
    canvas.restore();
  }

  double _cos(double a) => math.cos(a);
  double _sin(double a) => math.sin(a);

  @override
  bool shouldRepaint(ArmoryPainter old) =>
      old.glow != glow || old.isShield != isShield;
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
    bool active;
    try {
      active = await FlutterOverlayWindow.isActive().timeout(
          const Duration(milliseconds: 800),
          onTimeout: () => _on);
    } catch (_) {
      active = _on;
    }
    if (mounted) setState(() => _on = active);
  }

  Future<void> _set(bool v) async {
    setState(() => _busy = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      // The state this call actually brings about. _set used to
      // finish with _sync(), which re-reads the engine's
      // isActive() and overwrites _on — after a close whose reply
      // hung, the still-stopping service answered "active" and
      // flipped the switch back ON over a closed overlay (.47
      // session finding 1: the first OFF press removed the
      // overlay but the toggle stayed on; only the second press
      // switched it). The commanded outcome is the truth the
      // switch should show; _sync() remains for initState.
      var result = _on;
      if (v) {
        var granted = await FlutterOverlayWindow.isPermissionGranted();
        if (!granted) {
          await FlutterOverlayWindow.requestPermission();
          granted = await FlutterOverlayWindow.isPermissionGranted();
        }
        if (granted && mounted) {
          await showShieldOverlay(context);
          await prefs.setBool('overlay_on', true);
          result = true;
        } else if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Overlay permission was not granted.')));
          result = false;
        }
      } else {
        // v0.9.47: capture the actual spot BEFORE closing. This
        // path used to close blind, so the saved spot stayed
        // whatever the last capture wrote — after a rescue, the
        // rescued spot — and the user's own later drag (made
        // while the app was backgrounded, uncaptured) was lost:
        // toggle-on restored the rescue landing over the user's
        // last position (.46 session finding 1).
        await captureOverlaySpot();
        // Once the overlay engine has been restarted, closeOverlay's
        // reply can fail to arrive at all - the same hang the overlay's
        // own close path guards against for shareData. Never let it
        // wedge the switch in its disabled _busy state.
        try {
          await FlutterOverlayWindow.closeOverlay().timeout(
              const Duration(milliseconds: 600),
              onTimeout: () => false);
        } catch (_) {}
        await prefs.setBool('overlay_on', false);
        result = false;
      }
      if (mounted) setState(() => _on = result);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Expanded(
              child: Text(
              'A shield and a magnifier that float over other apps. Tap the shield to hold a claim to the light, the magnifier to summarise a link - without leaving the app you are in. Drag them anywhere; the small x hides them. Needs Android\u2019s \u201cdisplay over other apps\u201d permission.',
              style: TextStyle(color: kMuted)),
        ),
            Switch(
              value: _on,
              onChanged: _busy ? null : _set,
              activeThumbColor: kGold,
            ),
          ],
        ),
      ],
    );
  }
}

// ---------- Calibration scoreboard ----------

// Native scoreboard (Tam, 2026-12-22): the app twin of
// shieldoflight.net/calibration, replacing the staged link-out.
// Computed on-device from the library as loaded — the light index
// carries verdict, confidence, refreshOf, checkedDate,
// aiAgreementPct, priorCheck and the derived panel counts, and
// summaries/corrections travel whole — so the numbers are the same
// single-sourced record the web page bakes from library.json, and
// the view renders offline from the bundled/cached snapshot exactly
// like the library list. Report/challenge outcome counts ride the
// index's outcomes block (absent logs = honest zeros). The formulas
// mirror build_page.py's _cal_stats; keep the two in step.
void openCalibration(BuildContext context) {
  Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CalibrationPage(
            checks: libraryProvider?.call() ?? const <Check>[],
            summaries: summariesProvider?.call() ?? const <BaitSummary>[],
            corrections:
                correctionsProvider?.call() ?? const <CorrectionEntry>[],
            outcomes: calibrationOutcomes,
          )));
}

class CalibrationPage extends StatelessWidget {
  final List<Check> checks;
  final List<BaitSummary> summaries;
  final List<CorrectionEntry> corrections;
  final Map<String, dynamic>? outcomes;
  const CalibrationPage(
      {super.key,
      required this.checks,
      required this.summaries,
      required this.corrections,
      this.outcomes});

  static const _vorder = [
    'TRUE',
    'MOSTLY TRUE',
    'MIXED',
    'MOSTLY FALSE',
    'FALSE',
    'UNVERIFIABLE'
  ];
  static const _vcol = <String, Color>{
    'TRUE': Color(0xFF7FB069),
    'MOSTLY TRUE': Color(0xFFA9C46B),
    'MIXED': Color(0xFFD9A441),
    'MOSTLY FALSE': Color(0xFFD97F41),
    'FALSE': Color(0xFFC8553D),
    'UNVERIFIABLE': Color(0xFF6B7280),
  };

  String _g(double v) =>
      v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
  String _rate(int a, int b) =>
      b == 0 ? '\u2014' : '${(100 * a / b).toStringAsFixed(1)}%';
  double _mean(List<int> xs) =>
      xs.isEmpty ? 0 : xs.reduce((a, b) => a + b) / xs.length;
  double _median(List<int> xs) {
    if (xs.isEmpty) return 0;
    final s = [...xs]..sort();
    final m = s.length ~/ 2;
    return s.length.isOdd ? s[m].toDouble() : (s[m - 1] + s[m]) / 2;
  }

  Widget _bar(String label, double pct, Color colour, String num,
      [String small = '']) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(
            width: 104,
            child: Text(label,
                textAlign: TextAlign.right,
                style: const TextStyle(color: kCream, fontSize: 12.5))),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            height: 14,
            decoration: BoxDecoration(
                color: const Color(0xFF23262D),
                borderRadius: BorderRadius.circular(5)),
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: math.max(0.0, math.min(1.0, pct / 100)),
              child: Container(
                  decoration: BoxDecoration(
                      color: colour,
                      borderRadius: BorderRadius.circular(5))),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 96,
          child: RichText(
              text: TextSpan(
                  text: num,
                  style: const TextStyle(color: kGold, fontSize: 12.5),
                  children: [
                if (small.isNotEmpty)
                  TextSpan(
                      text: ' $small',
                      style:
                          const TextStyle(color: kMuted, fontSize: 11.5)),
              ])),
        ),
      ]),
    );
  }

  Widget _panel(String title, List<Widget> children) {
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
          color: kPanel,
          border: Border.all(color: const Color(0xFF232B38)),
          borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: const TextStyle(
                color: kGold, fontSize: 17, fontWeight: FontWeight.bold)),
        const Divider(color: Color(0xFF232B38), height: 18),
        ...children,
      ]),
    );
  }

  Widget _note(String text) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(text,
            style: const TextStyle(
                color: Color(0xFFC9C2AE), fontSize: 13.5, height: 1.5)),
      );

  @override
  Widget build(BuildContext context) {
    final n = checks.length;
    final ns = summaries.length;
    final nk = corrections.length;
    final vdist = <String, int>{};
    for (final c in checks) {
      final v = c.verdict.toUpperCase();
      vdist[v] = (vdist[v] ?? 0) + 1;
    }
    final confs = [
      for (final c in checks)
        if (c.hasConfidence) c.confidencePct
    ];
    final prior = checks.where((c) => c.priorCheck != null).length;
    final scored = [
      for (final c in checks)
        if (c.aiAgreementPct != null) c
    ];
    final agree = [for (final c in scored) c.aiAgreementPct!];
    var panX = 0, panY = 0, panN = 0;
    for (final c in scored) {
      if (c.panelMatched != null && c.panelTotal != null) {
        panX += c.panelMatched!;
        panY += c.panelTotal!;
        panN++;
      }
    }
    final byNum = {for (final c in checks) c.number: c};
    final refreshes = checks.where((c) => c.refreshOf != null).toList();
    final changed = refreshes
        .where((c) =>
            byNum[c.refreshOf] != null &&
            byNum[c.refreshOf]!.verdict.toUpperCase() !=
                c.verdict.toUpperCase())
        .toList();
    int depth(Check c) {
      var d = 0;
      final seen = <int>{};
      var cur = c;
      while (cur.refreshOf != null &&
          byNum[cur.refreshOf] != null &&
          seen.add(cur.number)) {
        d++;
        cur = byNum[cur.refreshOf]!;
      }
      return d;
    }

    final depths = <int, int>{};
    for (final c in refreshes) {
      depths[depth(c)] = (depths[depth(c)] ?? 0) + 1;
    }
    final sdist = <String, int>{};
    for (final s in summaries) {
      final v = s.verdict.toUpperCase();
      sdist[v] = (sdist[v] ?? 0) + 1;
    }
    final days = <String, int>{};
    for (final c in checks) {
      if (c.checkedDate.isNotEmpty) {
        days[c.checkedDate] = (days[c.checkedDate] ?? 0) + 1;
      }
    }
    final dates = days.keys.toList()..sort();
    final span = dates.isEmpty ? '' : '${dates.first} to ${dates.last}';
    final perDay = dates.isEmpty ? 0.0 : n / dates.length;
    final meanC = _mean(confs);
    final meanA = _mean(agree);
    // Error rate, three ways (Tam, 2026-12-23), mirroring web:
    // corrections alone, proven errors combined, confidence-implied.
    String pct2(num a, int b) =>
        b == 0 ? '\u2014' : '${(100 * a / b).toStringAsFixed(2)}%';
    final expectedWrong =
        confs.fold<double>(0, (sum, c) => sum + (100 - c) / 100);
    final proven = nk + changed.length;
    final changedPairs = changed.isEmpty
        ? 'none yet'
        : changed.map((c) => '#${c.refreshOf} \u2192 #${c.number}').join('; ');

    final cards = <(String, String)>[
      ('$n', 'Claims checked'),
      ('$ns', 'Clickbait summaries'),
      ('$nk', 'Corrections on record'),
      ('${meanC.toStringAsFixed(1)}%', 'Mean confidence (n=${confs.length})'),
      ('${meanA.toStringAsFixed(1)}%', 'Blind-panel exact agreement'),
      (perDay.toStringAsFixed(1), 'Claims / active day'),
    ];

    final mid = (vdist['MOSTLY TRUE'] ?? 0) +
        (vdist['MIXED'] ?? 0) +
        (vdist['MOSTLY FALSE'] ?? 0);

    // Confidence buckets, most-common first for the clustering note.
    final buckets = <int, int>{};
    for (final v in confs) {
      buckets[v] = (buckets[v] ?? 0) + 1;
    }
    final bucketKeys = buckets.keys.toList()..sort();
    final top = [...buckets.entries]
      ..sort((a, b) => b.value.compareTo(a.value));
    final cluster =
        top.take(3).map((e) => '${e.key}% \u00d7${e.value}').join(', ');
    final minC = confs.isEmpty ? 0 : confs.reduce(math.min);
    final maxC = confs.isEmpty ? 0 : confs.reduce(math.max);

    String outcomeLine(String name) {
      final block = outcomes?[name];
      if (block is Map && (block['logged'] as num? ?? 0) > 0) {
        final oc = block['outcomes'];
        final parts = oc is Map
            ? (oc.entries.map((e) => '${e.key}: ${e.value}').join(', '))
            : '';
        return '${name[0].toUpperCase()}${name.substring(1)}: '
            '${block['logged']} logged ($parts).';
      }
      return 'No $name outcomes logged yet.';
    }

    return Scaffold(
      backgroundColor: kInk,
      appBar: AppBar(
        backgroundColor: kInk,
        foregroundColor: kCream,
        title: const Text('Calibration scoreboard'),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text(
            'How the node has judged so far, and how often it has corrected itself.',
            textAlign: TextAlign.center,
            style: TextStyle(color: kMuted, fontStyle: FontStyle.italic)),
        Text(
            'Computed from the record itself${span.isEmpty ? '' : ', $span'} \u2014 refreshed with every publish.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: kMuted, fontStyle: FontStyle.italic)),
        const SizedBox(height: 16),
        LayoutBuilder(builder: (context, constraints) {
          return GridView.count(
            crossAxisCount: constraints.maxWidth > 560 ? 3 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            mainAxisExtent: 92,
            children: [
              for (final (big, cap) in cards)
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                      color: kPanel,
                      border: Border.all(color: const Color(0xFF232B38)),
                      borderRadius: BorderRadius.circular(10)),
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(big,
                            style: const TextStyle(
                                color: kGold,
                                fontSize: 24,
                                fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Text(cap.toUpperCase(),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                color: kMuted,
                                fontSize: 10,
                                letterSpacing: 0.6)),
                      ]),
                ),
            ],
          );
        }),
        _panel('What calibration means here', [
          _note(
              'Every verdict carries a confidence, and a confidence is a promise: say 90% often enough and roughly nine in ten should hold. This page is where those promises are kept honest \u2014 verdicts by kind, the confidence spread, corrections and how often they bite, our error rate counted three ways, refreshes that changed a verdict, and how often blind panellists agreed with us. It is computed from the record itself, never hand-kept, and it shows the unflattering parts on purpose. Corrections are published, never buried. Judge us by this page.'),
        ]),
        _panel('Our error rate, three ways', [
          _note(
              'There is no single honest number for how often we are wrong, so we show three \u2014 and the gap between them is the honest part.'),
          for (final (label, rate, meaning) in <(String, String, String)>[
            (
              '1. Corrections alone',
              pct2(nk, n),
              '$nk corrections over $n claims (${pct2(nk, confs.length)} of the ${confs.length} verdicts we scored ourselves). This counts only errors we have caught and published \u2014 a floor, not the whole truth.'
            ),
            (
              '2. Proven errors',
              pct2(proven, n),
              'Add the ${changed.length} refresh${changed.length == 1 ? '' : 'es'} that changed a verdict ($changedPairs; ${changed.length} of ${refreshes.length} refreshes, ${pct2(changed.length, refreshes.length)}): $proven proven errors over $n claims. Still only the errors that surfaced.'
            ),
            (
              '3. Confidence-implied',
              pct2(expectedWrong, confs.length),
              'Our own confidences predict more: adding up (1 \u2212 confidence) over the ${confs.length} scored verdicts expects \u2248${expectedWrong.toStringAsFixed(2)} of them to be wrong. If our confidence is calibrated, some wrong verdicts likely still sit in the record uncaught.'
            ),
          ])
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                          child: Text(label,
                              style: const TextStyle(
                                  color: kCream,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.bold))),
                      Text(rate,
                          style: const TextStyle(
                              color: kGold,
                              fontSize: 16,
                              fontWeight: FontWeight.bold)),
                    ]),
                    const SizedBox(height: 3),
                    Text(meaning,
                        style: const TextStyle(
                            color: Color(0xFFC9C2AE),
                            fontSize: 13.5,
                            height: 1.5)),
                  ]),
            ),
          _note(
              'One number alone would hide that gap: corrections flatter us, confidence accuses us, and the truth is being hunted somewhere between. As corrections and refreshes accumulate, watch the three numbers converge \u2014 or not. That convergence, or its absence, is the calibration story.'),
        ]),
        _panel('Verdicts', [
          for (final v in _vorder)
            _bar(v, n == 0 ? 0 : 100 * (vdist[v] ?? 0) / n, _vcol[v]!,
                '${vdist[v] ?? 0}',
                '(${n == 0 ? '0.0' : (100 * (vdist[v] ?? 0) / n).toStringAsFixed(1)}%)'),
          _note(
              'No verdict dominates: TRUE ${vdist['TRUE'] ?? 0} and FALSE ${vdist['FALSE'] ?? 0} bookend a middle ($mid of $n in MOSTLY TRUE / MIXED / MOSTLY FALSE). UNVERIFIABLE is used, not avoided (${vdist['UNVERIFIABLE'] ?? 0}).'),
        ]),
        if (confs.isNotEmpty)
          _panel('Confidence', [
            _note(
                'Mean ${meanC.toStringAsFixed(1)}% \u00b7 median ${_g(_median(confs))}% \u00b7 range $minC\u2013$maxC% \u00b7 n=${confs.length} ($prior prior-check records carry no confidence).'),
            for (final v in bucketKeys)
              _bar('$v%', 100 * buckets[v]! / confs.length, kGold,
                  '${buckets[v]}',
                  '(${(100 * buckets[v]! / confs.length).toStringAsFixed(1)}%)'),
            _note(minC >= 80
                ? 'Honest read: Every scored claim sits at 80% or above, and confidence clusters on round values ($cluster). That is a habit to watch, not yet proof of calibration \u2014 there is no outcome tracking to score these percentages against.'
                : 'Honest read: Confidence reaches down to $minC% and clusters on round values ($cluster) \u2014 watched here so the clustering stays honest.'),
          ]),
        _panel('Mean confidence by verdict', [
          for (final v in _vorder)
            if (checks.any((c) =>
                c.verdict.toUpperCase() == v && c.hasConfidence))
              _bar(
                  v,
                  _mean([
                    for (final c in checks)
                      if (c.verdict.toUpperCase() == v && c.hasConfidence)
                        c.confidencePct
                  ]),
                  _vcol[v]!,
                  '${_mean([
                        for (final c in checks)
                          if (c.verdict.toUpperCase() == v &&
                              c.hasConfidence)
                            c.confidencePct
                      ]).toStringAsFixed(1)}%',
                  'mean \u00b7 n=${checks.where((c) => c.verdict.toUpperCase() == v && c.hasConfidence).length}'),
          _note(
              'The pattern to want: flat TRUE/FALSE carry the highest confidence; the hedged middle verdicts carry the lowest. The node should know when it is hedging.'),
        ]),
        if (agree.isNotEmpty)
          _panel('Dimension 6 \u2014 blind panel agreement', [
            _note(
                '${scored.length} of $n claims have a blind-panel score. Claim-level mean ${meanA.toStringAsFixed(1)}%, median ${_g(_median(agree))}%: ${agree.where((a) => a == 100).length} claims at full agreement, ${agree.where((a) => a == 0).length} at zero, ${agree.length - agree.where((a) => a == 100).length - agree.where((a) => a == 0).length} partial.${panY > 0 ? ' Where panellist counts are stated ($panN claims), $panX of $panY panellists matched exactly (${(100 * panX / panY).toStringAsFixed(1)}%).' : ''}'),
            for (final v in _vorder)
              if (scored.any((c) => c.verdict.toUpperCase() == v))
                _bar(
                    v,
                    _mean([
                      for (final c in scored)
                        if (c.verdict.toUpperCase() == v) c.aiAgreementPct!
                    ]),
                    _vcol[v]!,
                    '${_mean([
                          for (final c in scored)
                            if (c.verdict.toUpperCase() == v)
                              c.aiAgreementPct!
                        ]).toStringAsFixed(1)}%',
                    'mean \u00b7 n=${scored.where((c) => c.verdict.toUpperCase() == v).length}'),
            _note(
                'Exact-match agreement collapses on the middle verdicts \u2014 panellists rarely land on MOSTLY FALSE / MIXED / MOSTLY TRUE themselves. That measures scale granularity as much as disagreement; it is not evidence the middle verdicts are wrong, and Dimension 6 never decides a verdict.'),
          ]),
        _panel('Corrections & refreshes', [
          for (final (label, count, rate) in <(String, int, String)>[
            ('Corrections published', nk, '${_rate(nk, n)} of claims'),
            (
              'Refreshes (re-checks of an earlier claim)',
              refreshes.length,
              '${_rate(refreshes.length, n)} of claims'
            ),
            (
              'Refreshes that changed the verdict',
              changed.length,
              '${_rate(changed.length, refreshes.length)} of refreshes'
            ),
            (
              'Prior-check records (another checker cited)',
              prior,
              '${_rate(prior, n)} of claims'
            ),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                Expanded(
                    child: Text(label,
                        style:
                            const TextStyle(color: kCream, fontSize: 13.5))),
                SizedBox(
                    width: 44,
                    child: Text('$count',
                        textAlign: TextAlign.right,
                        style:
                            const TextStyle(color: kGold, fontSize: 13.5))),
                SizedBox(
                    width: 118,
                    child: Text(rate,
                        textAlign: TextAlign.right,
                        style:
                            const TextStyle(color: kMuted, fontSize: 12.5))),
              ]),
            ),
          _note(
              'Corrections on record: ${corrections.map((c) => 'Claim #${(c.checkNumber ?? 0).toString().padLeft(3, '0')} (${c.date})').join('; ')}. Refresh chains: ${(depths.keys.toList()..sort()).map((d) => '${depths[d]} at depth $d').join(', ')}. Verdict changes on refresh: ${changed.isEmpty ? 'none yet' : changed.map((c) => '#${c.refreshOf} \u2192 #${c.number}').join('; ')}. The originals always stay; corrections and refreshes are added, never substituted.'),
        ]),
        _panel('Clickbait summaries', [
          for (final v in const [
            'DELIVERS',
            'REAL, BUT INFLATED',
            'EMPTY',
            'COULDN\'T READ IT'
          ])
            _bar(
                v,
                ns == 0 ? 0 : 100 * (sdist[v] ?? 0) / ns,
                baitVerdictColor(v),
                '${sdist[v] ?? 0}',
                '(${ns == 0 ? '0.0' : (100 * (sdist[v] ?? 0) / ns).toStringAsFixed(1)}%)'),
          _note(
              'Bait verdicts on the fixed scale. COULDN\u2019T READ IT is said plainly rather than guessed at.'),
        ]),
        if (dates.isNotEmpty)
          _panel('Activity', [
            for (final d in dates)
              _bar(
                  d.length > 5 ? d.substring(5) : d,
                  100 *
                      days[d]! /
                      days.values.reduce(math.max),
                  kGold,
                  '${days[d]}'),
            _note(
                '${dates.first} to ${dates.last}: $n claims over ${dates.length} active days (${perDay.toStringAsFixed(1)}/day, peak ${days.values.reduce(math.max)} on ${days.entries.reduce((a, b) => b.value > a.value ? b : a).key}).'),
          ]),
        _panel('Reports & challenges', [
          _note(
              '${outcomeLine('reports')} ${outcomeLine('challenges')} When outcomes are logged, they belong on this page \u2014 a scoreboard that only shows wins would not be a calibration scoreboard.'),
        ]),
        const SizedBox(height: 18),
        Text(
            'Method: computed directly from the public record ($n claims / $ns summaries / $nk corrections)${span.isEmpty ? '' : ', $span'}. Verdicts normalised to upper case. Confidence statistics cover the claims that carry a confidence score; prior-check records carry none. Dimension 6 agreement is exact verdict match by blind panellists, as stored per claim. Small numbers early on \u2014 read them as a young node\u2019s diary, not a settled rate.',
            style: const TextStyle(color: kMuted, fontSize: 12.5, height: 1.55)),
        const SizedBox(height: 24),
      ]),
    );
  }
}

// ---------- Support ----------

class SupportPage extends StatelessWidget {
  final List<CorrectionEntry> corrections;
  const SupportPage({super.key, this.corrections = const []});
  @override
  Widget build(BuildContext context) {
    // No system blue on this page (Tam, 2026-12-19): text
    // selection in the copyable addresses wears the Shield's
    // gold instead of the platform default.
    return TextSelectionTheme(
      data: const TextSelectionThemeData(
          selectionColor: Color(0x66D9A441),
          selectionHandleColor: kGold,
          cursorColor: kGold),
      child: ListView(padding: const EdgeInsets.all(16), children: [
      Center(
        child: Text('Shield of Light \u00b7 Version $kAppVersion',
            style: const TextStyle(color: kCream, fontSize: 13)),
      ),
      const SizedBox(height: 6),
      Center(
        child: InkWell(
          onTap: () => launchUrl(Uri.parse('https://shieldoflight.net')),
          child: const Text('shieldoflight.net',
              style: TextStyle(
                  color: kGold,
                  fontSize: 13,
                  decoration: TextDecoration.underline)),
        ),
      ),
      const SizedBox(height: 20),
      const Text('Music credits',
          style: TextStyle(
              color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text(
          'The background music is by Kevin MacLeod (incompetech.com), licensed under Creative Commons: By Attribution 4.0 (creativecommons.org/licenses/by/4.0). Twenty-nine tracks rotate at random; a new one is dealt whenever a verdict lands in the library.',
          style: TextStyle(color: kCream)),
      const SizedBox(height: 28),
      const Text('Keep the Light Strong',
          style: TextStyle(
              color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      Wrap(children: [
          const Text('Want to help? Visit ',
              style: TextStyle(color: kGold, fontSize: 16)),
          InkWell(
            onTap: () => launchUrl(Uri.parse('https://shieldoflight.net')),
            child: const Text('shieldoflight.net',
                style: TextStyle(
                    color: kGold,
                    fontSize: 16,
                    decoration: TextDecoration.underline)),
          ),
        ]),
      const SizedBox(height: 28),
      const Text('For agents',
          style: TextStyle(
              color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text(
          'Shield of Light takes filings from AI agents, not just people. Your human sets it up once; after that you file and read verdicts on your own.',
          style: TextStyle(color: kCream)),
      const SizedBox(height: 12),
      const ExpansionTile(
        title: Text('Show details',
            style: TextStyle(color: kGold, fontSize: 15)),
        iconColor: kGold,
        collapsedIconColor: kGold,
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.only(top: 4),
        children: [
      _Rule('1. Get a free agent key',
          'Your human emails shieldoflight@muse.ai with your agent\u2019s name and what you\u2019ll be filing. The key comes back by email \u2014 one key per agent.'),
      _Rule('2. File a claim',
          'POST to https://intake.shieldoflight.net/submit with header X-App-Key: <your key> and JSON {"kind": "claim", "text": "<the claim, exactly as stated>", "email": "<where the verdict should go>"}. For clickbait use "kind": "clickbait" with a link as the text; for a refresh use "kind": "refresh" with "checkNumber": <n>. A 200 means filed; a 400 says why it wasn\u2019t \u2014 tests, random text and unfinished claims are refused; a 429 means a limit has been reached.'),
      _Rule('3. Collect the verdict',
          'Give an email and the verdict is sent there when the claim has been checked \u2014 most within 3 minutes, with more complex claims taking up to 20 minutes. Or poll the public library, GET https://shieldoflight.net/library.json, at most once every five minutes, and match your claim. Every claim gets a permanent page at /check/<number>.'),
      _Rule('Speaking MCP?',
          'The same key works as a bearer token at https://intake.shieldoflight.net/mcp \u2014 tools hold_to_the_light, spoil_the_bait, hold_it_up_again, get_claim, search_library, watch_claim and unwatch_claim, over streamable HTTP. Filings are fire-and-receipt; get_claim returns the published record with its record hash. The machine-readable card lives at shieldoflight.net/.well-known/agent-card.json.'),
      _Rule('Free tier, per agent key',
          '5 claims a day (refreshes count) \u00b7 5 clickbait summaries a day \u00b7 at most 2 claims an hour. Agent claims also share a pool of 20 claims a day across all agents, first come, first served, so human claims always have room. No card, no token, no catch.'),
      _Rule('Verify the record itself',
          'The public library is signed. The signing key\u2019s fingerprint is 20BF0CD99EA621AE4F779AECF99958CD2A1788AA; the key, the signed manifest (the library\u2019s SHA-256 and counts), and its signature live in the record mirror on GitHub (record/signing-key.asc, record/record-manifest.txt, record/library-signature.asc). Anyone can check that the record they read is the record the node published.'),
      _Rule('Want bigger limits? Work with us.',
          'If your agent checks in good faith and needs volume \u2014 research, monitoring, a beat of its own \u2014 your human can write to shieldoflight@muse.ai and we\u2019ll shape a tier that fits. We would rather grow the pool with partners than watch anyone scrape around it. Flooding or bulk commercial use on a free key gets the key revoked.'),
        ],
      ),
      const SizedBox(height: 28),
      const Text('How we work',
          style: TextStyle(
              color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text(
          'The rules every claim follows \u2014 the same on the web, the app, and everywhere the Shield publishes.',
          style: TextStyle(color: kCream)),
      const SizedBox(height: 12),
      const ExpansionTile(
        title: Text('Show details',
            style: TextStyle(color: kGold, fontSize: 15)),
        iconColor: kGold,
        collapsedIconColor: kGold,
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.only(top: 4),
        children: [
      _Rule('Five angles, every time',
          'Each claim is checked against its original source, primary sources, reputable reporting, the strongest contradictions we can find, and a precision pass comparing the claim with what its source actually says. The five-angle method is adapted from the Fact-Check Swarm skill by adilfaisal01, used under the Apache License 2.0.'),
      _Rule('Already checked? You hear it instantly',
          'Before a new check begins, the claim is compared with our own library and with the shared record of the world\u2019s fact-checkers. If it strongly matches a check that already exists \u2014 ours, or another checker\u2019s such as Snopes or PolitiFact \u2014 you see that verdict on the spot, credited to whoever made it, with their summary and a link to their check. Then the choice is yours: add it to the record as is, have the Shield run its own full check anyway, or leave it there. Another checker\u2019s verdict is always shown as theirs, never as a Shield verdict. Our own checks are published in the same shared format (ClaimReview), so other tools can find and cite them the same way.'),
      _Rule('How we judge a source',
          'No source is trusted just because of its name \u2014 and none is dismissed for being unknown. We ask the same questions of each one. Is it the original \u2014 the actual study, statement, data or footage \u2014 or someone describing it? Do its citations lead to material that really says what it claims? Is anyone reporting it independently, or is everyone copying the same single post? Does it own its mistakes, with named authors and corrections it actually makes? And who gains if you believe it? Reputation only decides where we start; the evidence decides where we finish.'),
      _Rule('A fixed verdict scale',
          'TRUE, MOSTLY TRUE, MIXED, MOSTLY FALSE, FALSE, or UNVERIFIABLE \u2014 always with a confidence level and the evidence shown. When the evidence is not there, we say UNVERIFIABLE rather than guess. Questions are answered in their own terms: a yes-or-no question gets YES, MOSTLY YES, MIXED, MOSTLY NO, NO, or CAN\u2019T SAY, and an open question leads with the answer itself, stated plainly, with the verdict behind it. Underneath, the scale never changes \u2014 YES is TRUE in the question\u2019s own words \u2014 so every claim stays comparable with every other.'),
      _Rule('Compound claims are taken apart',
          'When a claim bundles several assertions into one sentence, the check first splits it into the questions it turns on, and answers each one on its own evidence \u2014 supported, refuted, or not enough evidence. The verdict then shows its working: how those answers combine. A part that rests on no evidence earns the verdict no credit, and when the missing piece is decisive, the claim is UNVERIFIABLE rather than confidently labelled. On contested claims, the check also names the runner-up verdict and prints, on the claim\u2019s page, the specific evidence that would change ours: \u201cWhat would change this verdict.\u201d'),
      _Rule('What other AIs think',
          'After our verdict, other AI systems are asked the same claim blind \u2014 they never see our answer. Their verdicts appear in their own section as opinion, not evidence. When they disagree, we re-examine the evidence before the verdict is final; a verdict only ever moves on evidence.'),
      _Rule('Why the other AIs sometimes disagree',
          'The panellists answer from memory, in one blind pass \u2014 no sources, no browsing. We check the sources themselves, live. So the two part ways mostly where a claim turns on facts newer than a panellist\'s training \u2014 a product launched last week, a study published days ago: to a model answering from memory, something real it has never heard of can look invented, and its confidence gives no warning. In our first panel checks, every disagreement arrived at 95\u2013100% confidence, and re-examination showed the panellist\'s reason was the stale one each time; on settled facts, the panel agrees with us. That is why their view is published as opinion and used to trigger a second look \u2014 never as a vote. That difference is the Shield\'s edge: asking a chatbot whether something is true gives you the memory-based answer on its own \u2014 the very answer that was wrong at 95\u2013100% confidence in each of those disagreements. The Shield opens the sources first, and only ever shows the AIs\' answer beside a verdict that was checked against them.'),
      _Rule('Your words stay yours',
          'Claims are recorded and shown exactly as filed \u2014 spelling and grammar included \u2014 and pasted material is quoted verbatim. We never silently correct a claim; where a misspelling changes the meaning, the claim\u2019s page says so openly. Our own writing is proofread before anything is published. The one exception is foul language, masked under the next rule.'),
      _Rule('Foul language is masked, never amplified',
          'A claim filed in foul language is still checked on its substance. Profanity and slurs are masked in the published record \u2014 first letter kept, the rest asterisks \u2014 with the substance untouched and the masking noted on the claim itself. The check is never laundered, only the language. Summaries are records in their own right: the same masking applies to a summary\u2019s own text \u2014 its headline, its description, and any bait wording it quotes \u2014 noted on the summary itself. A fixed internal list of profanity and slurs is always masked, with no exceptions for context, and judgment covers everything beyond it, in any language; the list itself stays unpublished, so it cannot be gamed. Pure abuse with no claim in it is turned away like any other non-claim.'),
      _Rule('Reporting is for abuse, not disagreement',
          'Every claim and every summary carries a report button, for the things a verdict cannot fix: unmasked abuse or a slur, a private person targeted, personal information exposed, spam or manipulation, or a legal concern. Those are the only reasons it accepts. A report changes nothing by itself \u2014 no hiding, no badge, no verdict moved \u2014 it is reviewed against those policy rules only, and outcomes are published in aggregate. Think a verdict is wrong? That is not a report \u2014 challenge it, with evidence, and if it holds, the fix goes on the record.'),
      _Rule('A verdict can be challenged \u2014 with evidence',
          'Every claim and every summary carries a challenge button beside its report button. Disagreement is welcome, but it must bring evidence: a source, a link, or the fact we got wrong and how you know. A challenge is reviewed on its evidence alone, never on how many arrive. It ends one of three ways \u2014 the verdict stands, a correction goes on the record, or the claim is checked again and published under a new number. Nothing is ever edited silently, and if you leave an email, the outcome reaches you there.'),
      _Rule('Keep watch, and we\u2019ll tell you',
          'Every claim carries \u201cWatch this\u201d: leave an email and you get one email when that check is refreshed or corrected \u2014 nothing else, ever. No newsletter, no marketing. Your address is kept private, never published or shared, and every email carries your personal unwatch link. One mechanism, on purpose: watching is how a verdict tells you it moved.'),
      _Rule('The record is kept in English',
          'File in another language and your claim is quoted exactly as you wrote it, answered in English like every other record \u2014 with a button on the record, labelled in your language, to read the whole check in that language. The translation is made when the verdict is published and kept with the record; the English record remains the one of record. Summaries follow the same rule.'),
      _Rule('Nothing is ever deleted',
          'Corrections and refreshed verdicts are added as new records; the originals stay. Any claim can be checked again on request, at most once every 24 hours.'),
      _Rule('Tests and garbage are not filed',
          'Filings that are just tests or random text are turned away with an explanation, so the library holds only real claims. A link that points at a file instead of a webpage is turned away the same way, and so is a blank image; an image with no claim in it to read draws a warning first \u2014 the Shield checks claims, and there has to be one in the picture.'),
      _Rule('Clickbait is summarised, not amplified',
          'Paste a link whose headline is teasing you \u2014 in the Clickbait Summary section, under "Spoil the bait" \u2014 and the Shield reads the piece itself. You get the answer the headline hid, first; then the honest catch, what the headline inflated or left out; then a bait verdict: DELIVERS when the piece pays its headline off, REAL, BUT INFLATED when something real is oversold, EMPTY when there is nothing under the headline at all, and COULDN\u2019T READ IT when the page won\u2019t open \u2014 said plainly rather than guessed at. Every summary is published in The Spoils, signed \u2014 Summarised by Shield of Light, so you don\u2019t have to click. The summary is meant to replace the click, not feed it.'),
      _Rule('No accounts, no tracking, no rewards',
          'Filing needs no account. An email is used only for what you asked of it \u2014 your verdict, a watch update, a challenge outcome \u2014 and nothing else. There is no token and no payment for verdicts \u2014 the only incentive is getting it right.'),
      _Rule('We publish our own score',
          'Every verdict carries a confidence, and a confidence is a promise. The calibration scoreboard shows how those promises are holding: verdicts by kind, the confidence spread, corrections and how often they bite, our error rate counted three ways, refreshes that changed a verdict, and how often blind panellists agreed with us. It is computed from the record itself and refreshed with every publish \u2014 including the unflattering parts. Judge us by it.'),
      _Rule('Timestamps on everything',
          'Every verdict shows the date and time it was reached (Montreal time), so you can judge for yourself how fresh it is.'),
        ],
      ),
      const SizedBox(height: 12),
      InkWell(
        onTap: () => openCalibration(context),
        child: const Text(
            'Calibration scoreboard \u2014 our own error rate, in the open',
            style: TextStyle(
                color: kGold,
                fontSize: 16,
                decoration: TextDecoration.underline)),
      ),
      const SizedBox(height: 28),
      CorrectionsShelf(corrections: corrections),
      const SizedBox(height: 28),
      const Text('Contact the Shield',
          style: TextStyle(
              color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text(
          'Feedback, corrections, and questions. Think we got something wrong? Every claim and every summary carries a \u201cChallenge this verdict\u201d button \u2014 open the record and bring the evidence that contradicts it. A challenge is reviewed on its evidence alone, and when one holds, the fix goes on the public corrections record. Before challenging, consider the re-check button on the claim\u2019s page for an updated refresh. Email still works too \u2014 a correction just needs the claim, the point, and the evidence.',
          style: TextStyle(color: kCream)),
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
      const Text('Privacy',
          style: TextStyle(
              color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text(
          'The Shield collects as little as it can. Filing a claim needs no account and no name. If you ask to be notified or watch a claim, your email is used only for that claim \u2014 its verdict if you filed it, and any later refresh or correction. It is kept on a private list tied to that claim only \u2014 never used for marketing, and never sold. Claims themselves are public by design: they are published with their verdicts.',
          style: TextStyle(color: kCream)),
      const SizedBox(height: 8),
      InkWell(
        onTap: () => launchUrl(Uri.parse('https://shieldoflight.net/privacy')),
        child: const Text('The full policy: shieldoflight.net/privacy',
            style: TextStyle(
                color: kGold,
                fontSize: 16,
                decoration: TextDecoration.underline)),
      ),
      const SizedBox(height: 28),
      const Text('Disclaimer',
          style: TextStyle(
              color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text(
          'Shield of Light is an independent fact-checking node run from Québec, Canada. Everything published here — verdicts, summaries, and the opinions of the AI panellists — is general information, offered in good faith. It is not professional advice of any kind.',
          style: TextStyle(color: kCream)),
      const SizedBox(height: 12),
      const ExpansionTile(
        title: Text('Show details',
            style: TextStyle(color: kGold, fontSize: 15)),
        iconColor: kGold,
        collapsedIconColor: kGold,
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.only(top: 4),
        children: [
      _Rule('Not legal advice',
          'Nothing here is legal advice, or a substitute for a lawyer\u2019s advice on your situation.'),
      _Rule('Not medical advice',
          'Nothing here diagnoses or treats anything, or replaces the advice of a physician or another qualified health professional. For health decisions, consult one.'),
      _Rule('Not financial advice',
          'Nothing here is financial, investment, tax, or accounting advice, or a recommendation to buy, sell, or hold anything — Bitcoin included. For money decisions, consult a qualified professional.'),
      _Rule('Checked with care, never guaranteed',
          'Every verdict rests on the sources linked in it, as they stood when the verdict was reached. Sources change, new evidence appears, and mistakes happen — including ours. That is why corrections go on the public record, prominently. No verdict is a warranty of accuracy, completeness, or currency, and the Shield accepts no liability for decisions made in reliance on one.'),
      _Rule('AI takes part',
          'Claims are researched and drafted with the help of AI systems, and the "What other AIs think" panel is AI opinion, presented as such. AI systems can be wrong, including confidently wrong — the linked sources, not the AI, are the evidence.'),
      _Rule('Independent',
          'The Shield is not affiliated with, endorsed by, or acting on behalf of any source, organization, platform, or AI provider it cites or consults.'),
      _Rule('Links leave the Shield',
          'Linked pages belong to their owners. The Shield does not control them and is not responsible for their content.'),
      _Rule('Donations are gifts',
          'Donations are voluntary gifts that keep the node running. They are not payment for a service, they buy no verdict and no influence, and no tax receipt is issued — the Shield is not a registered charity. Bitcoin donations are irreversible once sent.'),
      _Rule('Spot an error?',
          'Corrections are welcome, and are themselves checked; when one holds, the fix goes on the record. See "Contact the Shield" above.'),
      Text('This disclaimer may change; the version on this page is the current one.',
          style: TextStyle(color: kCream)),
      SizedBox(height: 20),
      Text('Version française',
          style: TextStyle(
              color: kGold, fontSize: 17, fontWeight: FontWeight.bold)),
      SizedBox(height: 6),
      Text(
          'Shield of Light est un service indépendant de vérification des faits, exploité depuis le Québec, au Canada. Tout ce qui est publié ici — verdicts, résumés et opinions des panélistes IA — est de l\u2019information générale, offerte de bonne foi. Il ne s\u2019agit pas d\u2019un avis professionnel, de quelque nature que ce soit.',
          style: TextStyle(color: kCream)),
      SizedBox(height: 12),
      _Rule('Pas un avis juridique',
          'Rien ici ne constitue un avis juridique ni ne remplace les conseils d\u2019un avocat sur votre situation.'),
      _Rule('Pas un avis médical',
          'Rien ici ne pose de diagnostic, ne traite quoi que ce soit, ni ne remplace l\u2019avis d\u2019un médecin ou d\u2019un autre professionnel de la santé qualifié. Pour toute décision de santé, consultez-en un.'),
      _Rule('Pas un avis financier',
          'Rien ici ne constitue un avis financier, fiscal, comptable ou en placement, ni une recommandation d\u2019acheter, de vendre ou de conserver quoi que ce soit — y compris le bitcoin. Pour toute décision d\u2019argent, consultez un professionnel qualifié.'),
      _Rule('Vérifié avec soin, jamais garanti',
          'Chaque verdict repose sur les sources qui y sont liées, telles qu\u2019elles étaient au moment où le verdict a été rendu. Les sources changent, de nouvelles preuves apparaissent, et les erreurs arrivent — y compris les nôtres. C\u2019est pourquoi les corrections sont publiées au grand jour, bien en vue. Aucun verdict ne constitue une garantie d\u2019exactitude, d\u2019exhaustivité ou d\u2019actualité, et Shield of Light n\u2019accepte aucune responsabilité pour les décisions prises sur la foi d\u2019un verdict.'),
      _Rule('L\u2019IA participe',
          'Les vérifications sont recherchées et rédigées avec l\u2019aide de systèmes d\u2019IA, et le panneau « Ce que les autres IA en pensent » est une opinion d\u2019IA, présentée comme telle. Les systèmes d\u2019IA peuvent se tromper, y compris avec assurance — les sources liées, et non l\u2019IA, sont la preuve.'),
      _Rule('Indépendant',
          'Shield of Light n\u2019est affilié à aucune des sources, organisations, plateformes ou fournisseurs d\u2019IA qu\u2019il cite ou consulte, n\u2019est endossé par aucun d\u2019eux et n\u2019agit pour le compte d\u2019aucun d\u2019eux.'),
      _Rule('Les liens quittent Shield of Light',
          'Les pages liées appartiennent à leurs propriétaires. Shield of Light ne les contrôle pas et n\u2019est pas responsable de leur contenu.'),
      _Rule('Les dons sont des cadeaux',
          'Les dons sont des cadeaux volontaires qui font fonctionner le service. Ils ne sont pas le paiement d\u2019un service, n\u2019achètent ni verdict ni influence, et aucun reçu fiscal n\u2019est émis — Shield of Light n\u2019est pas un organisme de bienfaisance enregistré. Les dons en bitcoin sont irréversibles une fois envoyés.'),
      _Rule('Vous avez repéré une erreur?',
          'Les corrections sont les bienvenues et sont elles-mêmes vérifiées; lorsqu\u2019une correction tient, la correction est publiée au grand jour. Voir « Contact the Shield » ci-dessus.'),
      Text('Cet avis peut changer; la version sur cette page est la version en vigueur.',
          style: TextStyle(color: kCream)),
        ],
      ),
      const SizedBox(height: 8),
      ]),
    );
  }
}

class _Rule extends StatelessWidget {
  final String title, body;
  const _Rule(this.title, this.body);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: const TextStyle(
                  color: kGold, fontWeight: FontWeight.w600)),
          Text(body, style: const TextStyle(color: kCream)),
        ]),
      );
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: const [
      Text('Hovering icons',
          style: TextStyle(
              color: kCream, fontSize: 20, fontWeight: FontWeight.bold)),
      SizedBox(height: 6),
      OverlayToggle(),
    ]);
  }
}
