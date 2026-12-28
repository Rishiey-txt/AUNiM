import '../../core/conversation_languages.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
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
  final _captionScroll = ScrollController();
  bool _historyOpen = false;

  @override
  void initState() {
    super.initState();
    _reminderStage = widget.reminderStage;
    _speakLang = langCode(ref.read(sessionProvider).patientLocale);
    AudioService.instance.playbackActive.addListener(_playbackChanged);
    _start();
  }

  void _playbackChanged() {
    if (!mounted || _state == AvatarState.listening) return;
    if (AudioService.instance.playbackActive.value) {
      setState(() => _state = AvatarState.speaking);
    }
  }

  @override
  void dispose() {
    AudioService.instance.playbackActive.removeListener(_playbackChanged);
    AudioService.instance.stopOutput();
    AudioService.instance.cancelRecording();
    if (_sessionId != null) {
      Api.instance
          .post('/v1/conversation/sessions/$_sessionId/end', null, true)
          .catchError((_) => null);
    }
    _captionScroll.dispose();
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
    if (_state == AvatarState.speaking) {
      await AudioService.instance.stopOutput();
      if (mounted) setState(() => _state = AvatarState.idle);
      return;
    }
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
    if (!mounted || _lastSegments == null) return;
    setState(() => _state = AvatarState.thinking);
    final played = await AudioService.instance.playSegments(
      _lastSegments!,
      speed: _speed,
      fallbackText: _lastReplyText,
      fallbackLocale: _speakLang == 'ta-Latn' ? 'en-IN' : '$_speakLang-IN',
    );
    if (mounted &&
        !played &&
        (_state == AvatarState.speaking || _state == AvatarState.thinking)) {
      toast(
        context,
        'Voice playback is unavailable. Check the device text-to-speech settings.',
        error: true,
      );
    }
    if (mounted &&
        (_state == AvatarState.speaking || _state == AvatarState.thinking)) {
      setState(() => _state = AvatarState.idle);
    }
  }

  void _scrollDown() {
    if (_captionScroll.hasClients) _captionScroll.jumpTo(0);
  }

  Future<void> _showHistory() async {
    setState(() => _historyOpen = true);
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .65,
          child: Column(
            children: [
              ListTile(
                title: const Text('Conversation history'),
                trailing: IconButton(
                  tooltip: 'Close history',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _bubbles.length,
                  itemBuilder: (_, i) => ListTile(
                    title: Text(_bubbles[i].mine ? 'You' : 'AUNiM'),
                    subtitle: Text(_bubbles[i].text),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted) setState(() => _historyOpen = false);
  }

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
      AvatarState.listening => '${t.listening} · Stops after a pause',
      AvatarState.thinking => t.thinking,
      AvatarState.speaking => t.speaking,
      AvatarState.offline => t.offlineStatus,
      _ => t.tapAndSpeak,
    };
    final caption = _state == AvatarState.thinking
        ? t.thinking
        : _bubbles.isEmpty
        ? ''
        : _bubbles.last.text;
    return Scaffold(
      body: SafeArea(
        child: MaxWidth(
          max: 760,
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Back',
                    constraints: const BoxConstraints(
                      minHeight: 56,
                      minWidth: 56,
                    ),
                    onPressed: () => context.canPop()
                        ? context.pop()
                        : context.go('/p/home'),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Conversation history',
                    onPressed: _historyOpen || _bubbles.isEmpty
                        ? null
                        : _showHistory,
                    icon: const Icon(Icons.history),
                  ),
                  if (widget.memoryId != null || widget.occurrenceId != null)
                    const PatientSosShortcut(),
                ],
              ),
              Expanded(
                flex: 3,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final edge = math.min(
                      constraints.maxWidth - 24,
                      constraints.maxHeight,
                    );
                    return Center(
                      child: CompanionAvatar(
                        state: _state,
                        mouth: AudioService.instance.avatarMouth,
                        size: math.max(1, edge / 1.35),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.titleMedium,
                ),
              ),
              Expanded(
                flex: 1,
                child: Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.cardColor,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: context.line),
                  ),
                  child: SingleChildScrollView(
                    controller: _captionScroll,
                    child: Semantics(
                      liveRegion: true,
                      child: Text(caption, style: context.text.titleMedium),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(180, 56),
                        backgroundColor:
                            (_state == AvatarState.listening ||
                                _state == AvatarState.speaking)
                            ? AppColors.red
                            : AppColors.orange,
                      ),
                      onPressed: _onTalk,
                      icon: Icon(
                        (_state == AvatarState.listening ||
                                _state == AvatarState.speaking)
                            ? Icons.stop_rounded
                            : Icons.mic_rounded,
                      ),
                      label: Text(
                        (_state == AvatarState.listening ||
                                _state == AvatarState.speaking)
                            ? t.tapToStop
                            : t.talkToAunim,
                      ),
                    ),
                    Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        IconButton(
                          tooltip: t.sayAgain,
                          onPressed:
                              _state == AvatarState.idle &&
                                  _lastSegments != null
                              ? _playLastReply
                              : null,
                          icon: const Icon(Icons.replay),
                        ),
                        if (!_offline)
                          IconButton(
                            tooltip: 'Type a message',
                            onPressed: _turnInProgress ? null : _typeMessage,
                            icon: const Icon(Icons.keyboard_outlined),
                          ),
                        if (!_offline)
                          TextButton.icon(
                            onPressed: _turnInProgress ? null : _chooseLanguage,
                            icon: const Icon(Icons.language),
                            label: Text(
                              conversationLanguages[_speakLang] ?? _speakLang,
                            ),
                          ),
                        if (_offline)
                          TextButton(
                            onPressed: () => context.go('/p/memories'),
                            child: Text(t.navMemories),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
