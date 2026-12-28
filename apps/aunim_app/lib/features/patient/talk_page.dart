import '../../core/conversation_languages.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/solid_surface.dart';
import '../../l10n/app_localizations.dart';
import '../../services/audio.dart';
import '../../services/device_service.dart';
import 'common.dart';

class _Bubble {
  _Bubble(this.text, this.mine);
  final String text;
  final bool mine;
}

/// Voice companion (reference 4, T4.10): push-to-talk, barge-in, repeat-last-answer, reminiscence mode, limited mode.
class TalkPage extends ConsumerStatefulWidget {
  const TalkPage({
    super.key,
    this.memoryId,
    this.occurrenceId,
    this.reminderStage,
  });
  final String? memoryId; // reminiscence mode
  final String? occurrenceId; // answering an active reminder by voice
  final String? reminderStage;

  @override
  ConsumerState<TalkPage> createState() => _TalkPageState();
}

class _TalkPageState extends ConsumerState<TalkPage> {
  AvatarState _state = AvatarState.idle;
  String? _sessionId;
  final _bubbles = <_Bubble>[];
  Completer<void>? _stop;
  Future<void>? _starting;
  bool _turnInProgress = false;
  bool _serverStt = false;
  bool _offline = false;
  String _speakLang = 'ta-Latn';
  String _speed = 'slow';
  List<dynamic>? _lastSegments;
  String? _lastReplyText;
  String? _reminderStage;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _reminderStage = widget.reminderStage;
    _speakLang = langCode(ref.read(sessionProvider).patientLocale);
    _start();
  }

  @override
  void dispose() {
    AudioService.instance.stopOutput();
    AudioService.instance.cancelRecording();
    if (_sessionId != null) {
      Api.instance
          .post('/v1/conversation/sessions/$_sessionId/end', null, true)
          .catchError((_) => null);
    }
    super.dispose();
  }

  Future<void> _start() =>
      _starting ??= _openSession().whenComplete(() => _starting = null);

  Future<void> _openSession() async {
    final p = await loadPatient(DeviceService.instance.db);
    if (!mounted) return;
    _speed = (p['speech_rate'] ?? 'slow') as String;
    try {
      final status = await Api.instance.get(
        '/v1/conversation/status',
        device: true,
      ) as Json;
      _serverStt = status['stt'] == true;
      final s = await Api.instance.post('/v1/conversation/sessions', {
        'mode': widget.memoryId != null ? 'reminiscence' : 'free',
        'memory_id': widget.memoryId,
      }, true) as Json;
      _sessionId = s['session_id'] as String;
      if (s['opening'] != null) await _speakReply(s['opening'] as Json);
    } on ApiError catch (e) {
      if (e.isOffline) {
        await _limitedMode();
      } else if (mounted) {
        setState(
          () => _bubbles.add(_Bubble(L10n.of(context).talkTryAgain, false)),
        );
      }
    }
    if (mounted) setState(() {});
  }

  /// Offline (D1, T4.11): no free-form generation — explain, then offer memories and today's plan.
  Future<void> _limitedMode() async {
    if (!mounted) return;
    final t = L10n.of(context);
    setState(() {
      _offline = true;
      _state = AvatarState.offline;
      _bubbles.add(_Bubble(t.offlineSpoken, false));
    });
    await DeviceService.instance.record('activity.limited_mode', {});
    await AudioService.instance.speakDevice(
      t.offlineSpoken,
      _speakLang == 'en' ? 'en-IN' : 'ta-IN',
      speed: _speed,
    );
  }

  Future<void> _chooseLanguage() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final entry in conversationLanguages.entries)
              ListTile(
                title: Text(entry.value),
                trailing: entry.key == _speakLang
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(sheet, entry.key),
              ),
          ],
        ),
      ),
    );
    if (mounted && selected != null) setState(() => _speakLang = selected);
  }

  Future<void> _typeMessage() async {
    if (_turnInProgress) return;
    var draft = '';
    final tamil = Localizations.localeOf(context).languageCode == 'ta';
    final message = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tamil ? 'செய்தியை எழுதவும்' : 'Type a message'),
        content: TextField(
          onChanged: (value) => draft = value,
          autofocus: true,
          maxLines: 3,
          maxLength: 1000,
          decoration: InputDecoration(
            hintText: tamil ? 'உங்கள் செய்தி' : 'Your message',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(tamil ? 'ரத்து' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, draft.trim()),
            child: Text(tamil ? 'அனுப்பு' : 'Send'),
          ),
        ],
      ),
    );
    if (!mounted || message == null || message.isEmpty) return;
    _turnInProgress = true;
    try {
      if (_sessionId == null) await _start();
      if (!mounted || _sessionId == null || _offline) return;
      await AudioService.instance.stopOutput();
      setState(() {
        _bubbles.add(_Bubble(message, true));
        _state = AvatarState.thinking;
      });
      _scrollDown();
      final res = await Api.instance.post('/v1/conversation/turns', {
        'session_id': _sessionId,
        'text': message,
        'input_language': _speakLang,
        'stt_engine': 'text',
        'active_occurrence_id': widget.occurrenceId,
        'reminder_stage': _reminderStage,
      }, true) as Json;
      if (!mounted) return;
      await _speakReply(res['reply'] as Json);
      _reminderStage = res['next_reminder_stage'] as String? ?? _reminderStage;
      await _handleAction(
        res['action_request'] as Json?,
        res['suggested_memory_id'] as String?,
      );
    } on ApiError {
      if (mounted) {
        setState(
          () => _bubbles.add(_Bubble(L10n.of(context).talkTryAgain, false)),
        );
        _scrollDown();
      }
    } finally {
      _turnInProgress = false;
      if (mounted) setState(() => _state = AvatarState.idle);
    }
  }

  Future<void> _onTalk() async {
    if (_state == AvatarState.listening) {
      if (_stop != null && !_stop!.isCompleted) _stop!.complete();
      return;
    }
    if (_turnInProgress) return;
    _turnInProgress = true;
    try {
      if (_state == AvatarState.speaking) {
        await AudioService.instance.stopOutput(); // barge-in
      }
      if (_offline || _sessionId == null) {
        if (mounted) setState(() => _offline = false);
        await _start();
        if (_offline || _sessionId == null) return;
      }
      if (!await AudioService.instance.micPermission()) {
        if (mounted) {
          toast(context, L10n.of(context).micPermission, error: true);
        }
        return;
      }
      if (!mounted) return;
      setState(() => _state = AvatarState.listening);
      _stop = Completer<void>();
      try {
        Json? res;
        if (_serverStt) {
          final rec = await AudioService.instance.record(
            stopSignal: _stop!.future,
          );
          if (!mounted) return;
          if (rec == null) {
            setState(() => _state = AvatarState.idle);
            if (mounted) toast(context, L10n.of(context).tapAndSpeak);
            return;
          }
          setState(() => _state = AvatarState.thinking);
          res = await Api.instance.audioTurn(
            _sessionId!,
            rec.bytes,
            rec.mime,
            language: _speakLang,
            occurrenceId: widget.occurrenceId,
            stage: _reminderStage,
          );
        } else {
          // Device recogniser: English, and Tamil/Thanglish when the server recogniser is not running.
          final locale = _speakLang == 'ta-Latn' ? 'en_IN' : '${_speakLang}_IN';
          final text = await AudioService.instance.listenDevice(
            locale,
            stopSignal: _stop!.future,
          );
          if (!mounted) return;
          if (text == null) {
            setState(() => _state = AvatarState.idle);
            if (mounted) toast(context, L10n.of(context).tapAndSpeak);
            return;
          }
          setState(() => _state = AvatarState.thinking);
          res = await Api.instance.post('/v1/conversation/turns', {
            'session_id': _sessionId,
            'text': text,
            'input_language': _speakLang == 'ta-Latn' ? null : _speakLang,
            'stt_engine': 'platform',
            'active_occurrence_id': widget.occurrenceId,
            'reminder_stage': _reminderStage,
          }, true) as Json;
        }
        final transcript = (res['transcript'] ?? '') as String;
        if (!mounted) return;
        if (transcript.isNotEmpty) {
          setState(() => _bubbles.add(_Bubble(transcript, true)));
        }
        await _speakReply(res['reply'] as Json);
        _reminderStage =
            res['next_reminder_stage'] as String? ?? _reminderStage;
        await _handleAction(
          res['action_request'] as Json?,
          res['suggested_memory_id'] as String?,
        );
      } on ApiError catch (e) {
        if (e.isOffline) {
          await _limitedMode();
        } else if (mounted) {
          setState(
            () => _bubbles.add(_Bubble(L10n.of(context).talkTryAgain, false)),
          );
          _scrollDown();
        }
      } finally {
        if (mounted && _state != AvatarState.offline) {
          setState(() => _state = AvatarState.idle);
        }
      }
    } finally {
      _stop = null;
      _turnInProgress = false;
    }
  }

  Future<void> _speakReply(Json reply) async {
    if (!mounted) return;
    setState(() {
      _bubbles.add(_Bubble(reply['text'] as String, false));
    });
    _scrollDown();
    _lastSegments = reply['segments'] as List? ?? [];
    _lastReplyText = reply['text'] as String?;
    await _playLastReply();
  }

  Future<void> _playLastReply() async {
    setState(() => _state = AvatarState.speaking);
    final played = await AudioService.instance.playSegments(
      _lastSegments!,
      speed: _speed,
      fallbackText: _lastReplyText,
      fallbackLocale: _speakLang == 'ta-Latn' ? 'en-IN' : '$_speakLang-IN',
    );
    if (mounted && !played && _state == AvatarState.speaking) {
      toast(
        context,
        'Voice playback is unavailable. Check the device text-to-speech settings.',
        error: true,
      );
    }
    if (mounted && _state == AvatarState.speaking) {
      setState(() => _state = AvatarState.idle);
    }
  }

  void _scrollDown() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  });

  /// Execute only allow-listed actions that the server validated (D2.4.5). SOS is never sent silently.
  Future<void> _handleAction(Json? action, String? memoryId) async {
    if (action == null || !mounted) return;
    final args = (action['args'] as Map?)?.cast<String, dynamic>() ?? {};
    final ds = DeviceService.instance;
    switch (action['name']) {
      case 'start_sos_confirmation':
        context.push('/p/sos');
      case 'play_memory':
        context.push('/p/memory/${args['memory_id']}?play=1');
      case 'ack_reminder':
        await ds.acknowledge(args['occurrence_id'] as String);
      case 'snooze_reminder':
        await ds.snooze(args['occurrence_id'] as String);
        if (mounted) context.pop();
      case 'report_medication':
        await ds.report(args['occurrence_id'] as String, args['taken'] == true);
        if (mounted) context.pop();
      case 'notify_caregiver_request':
        if (args['status'] == 'sent' && mounted) {
          toast(context, L10n.of(context).requestSent);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final label = switch (_state) {
      AvatarState.listening => t.listening,
      AvatarState.thinking => t.thinking,
      AvatarState.speaking => t.speaking,
      AvatarState.offline => t.offlineStatus,
      _ => t.tapAndSpeak,
    };
    // Short phones: keep the reply text on screen, and offline drop everything that cannot be used.
    final short = MediaQuery.sizeOf(context).height < 720;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
              child: Row(
                children: [
                  IconButton(
                    iconSize: 34,
                    constraints: const BoxConstraints(
                      minWidth: PatientTokens.touchMin,
                      minHeight: PatientTokens.touchMin,
                    ),
                    onPressed: () => context.canPop()
                        ? context.pop()
                        : context.go('/p/home'),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  if (widget.memoryId != null || widget.occurrenceId != null)
                    const PatientSosShortcut(),
                  const Spacer(),
                  if (_lastSegments != null)
                    SolidButton(
                      onPressed: _state == AvatarState.idle ? _playLastReply : null,
                      icon: Icons.replay_rounded,
                      label: t.sayAgain,
                    ),
                ],
              ),
            ),
            Expanded(
              child: MaxWidth(
                max: 760,
                child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (!(short && _offline)) ...[
                      Center(
                        child: CompanionAvatar(
                          mouth: AudioService.instance.avatarMouth,
                          state: _state,
                          size: short ? 96 : (context.width < 400 ? 140 : 180),
                        ),
                      ),
                      Center(
                        child: Text(
                          label,
                          style: context.text.titleLarge?.copyWith(
                            color: context.inkSoft,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    for (final b
                        in _bubbles.length > 6
                            ? _bubbles.sublist(_bubbles.length - 6)
                            : _bubbles)
                      Align(
                        alignment: b.mine
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 6),
                          padding: const EdgeInsets.all(16),
                          constraints: const BoxConstraints(maxWidth: 560),
                          decoration: BoxDecoration(
                            color: b.mine ? AppColors.peach : context.cardColor,
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(color: context.line),
                          ),
                          child: Text(
                            b.text,
                            style: context.text.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: b.mine ? const Color(0xFF392519) : null,
                            ),
                          ),
                        ),
                      ),
                    if (_offline) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          SolidButton(
                            onPressed: () => context.go('/p/memories'),
                            icon: Icons.photo_library,
                            label: t.navMemories,
                          ),
                          SolidButton(
                            onPressed: () => context.go('/p/today'),
                            icon: Icons.today,
                            label: t.navToday,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              child: Column(
                children: [
                  Semantics(
                    button: true,
                    label: _state == AvatarState.listening
                        ? t.tapToStop
                        : t.talkToAunim,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: SolidIconButton(
                        key: ValueKey(_state == AvatarState.listening),
                        onPressed: _onTalk,
                        label: _state == AvatarState.listening
                            ? t.tapToStop
                            : t.talkToAunim,
                        tint: _state == AvatarState.listening
                            ? AppColors.red
                            : AppColors.orange,
                        icon: _state == AvatarState.listening
                            ? Icons.stop_rounded
                            : Icons.mic_rounded,
                      ),
                    ),
                  ),
                  if (!_offline)
                    TextButton.icon(
                      onPressed: _turnInProgress ? null : _typeMessage,
                      icon: const Icon(Icons.keyboard_outlined),
                      label: Text(
                        Localizations.localeOf(context).languageCode == 'ta'
                            ? 'எழுதவும்'
                            : 'Type instead',
                      ),
                    ),
                  const SizedBox(height: 12),
                  if (!_offline)
                    OutlinedButton.icon(
                      onPressed: _turnInProgress ? null : _chooseLanguage,
                      icon: const Icon(Icons.language),
                      label: Text(
                        conversationLanguages[_speakLang] ?? _speakLang,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
