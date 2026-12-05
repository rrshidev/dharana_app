import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:dharana_app/app/theme.dart';
import 'package:dharana_app/core/api/api_client.dart';
import 'package:dharana_app/core/models/models.dart';
import 'package:dharana_app/core/services/sound_service.dart';
import 'package:dharana_app/l10n/app_localizations.dart';

enum TimerMode { idle, asana, rest, compensation, paused }

class TimerScreen extends StatefulWidget {
  final Sequence? sequence;
  final List<Map<String, dynamic>>? asanas;

  const TimerScreen({super.key, this.sequence, this.asanas});

  @override
  State<TimerScreen> createState() => _TimerScreenState();
}

class _TimerScreenState extends State<TimerScreen> with TickerProviderStateMixin {
  TimerMode _mode = TimerMode.idle;
  bool _isRunning = false;
  bool _isPaused = false;
  int _currentAsanaIndex = 0;
  int _secondsRemaining = 0;
  int _totalSeconds = 0;

  Timer? _timer;
  DateTime? _lastTick;
  late AnimationController _progressController;
  late AnimationController _pulseController;

  List<Map<String, dynamic>> _asanas = [];
  final List<String> _completedAsanas = [];
  final Map<String, int> _asanaDurations = {};
  int _sessionId = 0;

  @override
  void initState() {
    super.initState();
    SoundService().init();
    _progressController = AnimationController(
      duration: const Duration(seconds: 1),
      vsync: this,
      value: 0,
    );
    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 1200),
      vsync: this,
    );

    if (widget.sequence != null) {
      _asanas = List<Map<String, dynamic>>.from(widget.sequence!.asanas);
    } else if (widget.asanas != null) {
      _asanas = List<Map<String, dynamic>>.from(widget.asanas!);
    }

    if (_asanas.isNotEmpty) {
      _secondsRemaining = _asanas[0]['duration_seconds'] ?? 60;
      _totalSeconds = _secondsRemaining;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _progressController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  void _startPractice() async {
    if (_asanas.isEmpty) return;

    try {
      final resp = await ApiClient().startPractice();
      _sessionId = resp['id'] ?? 0;
    } catch (_) {}

    setState(() {
      _mode = TimerMode.asana;
      _isRunning = true;
      _isPaused = false;
      _currentAsanaIndex = 0;
      _completedAsanas.clear();
      _asanaDurations.clear();
      _secondsRemaining = _asanas[0]['duration_seconds'] ?? 60;
      _totalSeconds = _secondsRemaining;
      _progressController.value = 0;
    });
    _pulseController.repeat(reverse: true);
    _startCountdown();
  }

  void _startCountdown() {
    _timer?.cancel();
    _lastTick = DateTime.now();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (timer) {
      if (!_isRunning || _isPaused) {
        timer.cancel();
        return;
      }

      final now = DateTime.now();
      final elapsed = now.difference(_lastTick!).inSeconds;
      if (elapsed < 1) return;
      _lastTick = now;

      setState(() {
        _secondsRemaining -= elapsed;
        if (_secondsRemaining < 0) _secondsRemaining = 0;
        if (_totalSeconds > 0) {
          _progressController.value = 1.0 - (_secondsRemaining / _totalSeconds);
        }
      });

      if (_secondsRemaining <= 3 && _secondsRemaining > 0) {
        SoundService().playNudge();
      }

      if (_secondsRemaining <= 0) {
        timer.cancel();
        _onTimerComplete();
      }
    });
  }

  void _onTimerComplete() async {
    SoundService().playGong();

    if (_mode == TimerMode.asana) {
      final name = _asanas[_currentAsanaIndex]['name'] as String;
      _completedAsanas.add(name);
      final duration = (_asanas[_currentAsanaIndex]['duration_seconds'] as int?) ?? 60;
      _asanaDurations[name] = (_asanaDurations[name] ?? 0) + duration;

      if (_currentAsanaIndex < _asanas.length - 1) {
        final restSeconds = _asanas[_currentAsanaIndex]['rest_seconds'] ?? 15;
        setState(() {
          _mode = TimerMode.rest;
          _secondsRemaining = restSeconds;
          _totalSeconds = restSeconds;
          _progressController.value = 0;
        });
        _startCountdown();
      } else {
        final compensation = 10;
        setState(() {
          _mode = TimerMode.compensation;
          _secondsRemaining = compensation;
          _totalSeconds = compensation;
          _progressController.value = 0;
        });
        _startCountdown();
      }
    } else if (_mode == TimerMode.rest) {
      _currentAsanaIndex++;
      final nextDuration = _asanas[_currentAsanaIndex]['duration_seconds'] ?? 60;
      setState(() {
        _mode = TimerMode.asana;
        _secondsRemaining = nextDuration;
        _totalSeconds = nextDuration;
        _progressController.value = 0;
      });
      _startCountdown();
    } else if (_mode == TimerMode.compensation) {
      _timer?.cancel();
      _pulseController.stop();
      setState(() {
        _isRunning = false;
        _mode = TimerMode.idle;
        _progressController.value = 1.0;
      });
      await _savePracticeResult();
      if (mounted) _showCompletionDialog();
    }
  }

  Future<void> _savePracticeResult() async {
    try {
      final restSeconds = _asanas.isNotEmpty ? (_asanas[0]['rest_seconds'] ?? 15) : 15;
      await ApiClient().completePractice(
        _sessionId,
        asanasPracticed: _completedAsanas,
        asanaDurations: _asanaDurations,
        restSeconds: restSeconds,
      );
    } catch (_) {}
  }

  void _togglePause() {
    setState(() {
      _isPaused = !_isPaused;
      if (_isPaused) {
        _pulseController.stop();
        _mode = TimerMode.paused;
      } else {
        _pulseController.repeat(reverse: true);
        _mode = _currentAsanaIndex < _asanas.length &&
                _completedAsanas.length <= _currentAsanaIndex
            ? TimerMode.asana
            : TimerMode.rest;
        _lastTick = DateTime.now();
        _startCountdown();
      }
    });
  }

  void _stopPractice() {
    _timer?.cancel();
    _pulseController.stop();
    setState(() {
      _isRunning = false;
      _mode = TimerMode.idle;
    });
    if (_completedAsanas.isNotEmpty) {
      _savePracticeResult();
    }
  }

  void _showCompletionDialog() {
    final l10n = AppLocalizations.of(context)!;
    final totalDuration = _asanaDurations.values.fold(0, (sum, v) => sum + v);
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.Surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle, color: AppTheme.AccentGreenInk, size: 64),
            const SizedBox(height: 16),
            Text(l10n.timerDoneTitle, style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 8),
            Text(
              l10n.timerDoneSummary(_completedAsanas.length, _fmt(totalDuration)),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                _resetTimer();
              },
              child: Text(l10n.timerRestart),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                context.pop();
              },
              child: Text(l10n.timerClose),
            ),
          ],
        ),
      ),
    );
  }

  void _resetTimer() {
    _timer?.cancel();
    _pulseController.stop();
    setState(() {
      _isRunning = false;
      _isPaused = false;
      _mode = TimerMode.idle;
      _currentAsanaIndex = 0;
      _completedAsanas.clear();
      _asanaDurations.clear();
      _progressController.value = 0;
      if (_asanas.isNotEmpty) {
        _secondsRemaining = _asanas[0]['duration_seconds'] ?? 60;
        _totalSeconds = _secondsRemaining;
      }
    });
  }

  String _fmt(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String _modeLabel(AppLocalizations l10n) {
    switch (_mode) {
      case TimerMode.idle:
        return l10n.timerReady;
      case TimerMode.asana:
        return l10n.timerAsana;
      case TimerMode.rest:
        return l10n.timerRest;
      case TimerMode.compensation:
        return l10n.timerFinish;
      case TimerMode.paused:
        return l10n.timerPause;
    }
  }

  Color _modeColor() {
    switch (_mode) {
      case TimerMode.idle:
        return AppTheme.TextSecondary;
      case TimerMode.asana:
        return AppTheme.AccentInk;
      case TimerMode.rest:
        return AppTheme.AccentGreenInk;
      case TimerMode.compensation:
        return const Color(0xFF7B8CDE);
      case TimerMode.paused:
        return AppTheme.TextSecondary;
    }
  }

  String _displayName(Map<String, dynamic> a) {
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    if (isEn) return (a['name_en'] ?? a['name_display'] ?? a['name'] ?? '').toString();
    return (a['name_ru'] ?? a['name_display'] ?? a['name'] ?? '').toString();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      backgroundColor: AppTheme.Background,
      appBar: AppBar(
        title: Text(l10n.timerTitle),
        backgroundColor: AppTheme.Background,
        actions: [
          if (_isRunning)
            IconButton(
              icon: const Icon(Icons.stop),
              onPressed: _stopPractice,
              tooltip: l10n.timerStop,
            ),
        ],
      ),
      body: _asanas.isEmpty
          ? _buildEmptyState()
          : SafeArea(
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  _buildCurrentCard(l10n),
                  const SizedBox(height: 12),
                  _buildCompactTimer(l10n),
                  const SizedBox(height: 12),
                  _buildControls(),
                  const SizedBox(height: 12),
                  _buildProgressList(),
                ],
              ),
            ),
    );
  }

  Widget _buildCurrentCard(AppLocalizations l10n) {
    final current = _asanas[_currentAsanaIndex];
    final next = (_currentAsanaIndex + 1 < _asanas.length) ? _asanas[_currentAsanaIndex + 1] : null;
    final showNext = _mode == TimerMode.rest && next != null;
    final display = showNext ? next : current;
    final name = _displayName(display);
    final imageUrl = display['image_url'] as String?;
    final duration = (display['duration_seconds'] as num?)?.toInt() ?? 0;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final badge = _mode == TimerMode.rest
        ? (isEn ? 'Next' : 'Далее')
        : _mode == TimerMode.compensation
            ? (isEn ? 'Recovery' : 'Восстановление')
            : (isEn ? 'Current pose' : 'Текущая асана');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        decoration: BoxDecoration(color: AppTheme.Surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: AppTheme.CardBorder)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 10,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _StepImage(url: imageUrl),
                  Positioned(left: 10, top: 10, child: _Pill(text: '${_currentAsanaIndex + 1} / ${_asanas.length}')),
                  Positioned(right: 10, top: 10, child: _Pill(text: _modeLabel(l10n), color: _modeColor().withValues(alpha: 0.85))),
                  Positioned(
                    left: 0, right: 0, bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 28, 14, 12),
                      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xB3000000)])),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(badge.toUpperCase(), style: const TextStyle(color: Colors.white70, fontSize: 10, letterSpacing: 0.6, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text('$duration ${isEn ? 'sec' : 'сек'}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ]),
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

  Widget _buildCompactTimer(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          SizedBox(
            width: 96,
            height: 96,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 96, height: 96,
                  child: CircularProgressIndicator(
                    value: _progressController.value,
                    strokeWidth: 7,
                    backgroundColor: AppTheme.SurfaceLight,
                    valueColor: AlwaysStoppedAnimation(_modeColor()),
                  ),
                ),
                Text(_fmt(_secondsRemaining), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w300, color: _modeColor())),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_modeLabel(l10n), style: TextStyle(color: _modeColor(), fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('${_currentAsanaIndex + 1} / ${_asanas.length}', style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 4),
              Text(
                _mode == TimerMode.rest
                    ? (Localizations.localeOf(context).languageCode == 'en' ? 'Rest, then next pose starts automatically' : 'Отдых, затем следующая асана начнётся автоматически')
                    : _mode == TimerMode.compensation
                        ? (Localizations.localeOf(context).languageCode == 'en' ? 'Finish gently' : 'Мягкое завершение практики')
                        : (Localizations.localeOf(context).languageCode == 'en' ? 'Follow the pace and breathe calmly' : 'Следуйте темпу и дышите спокойно'),
                style: TextStyle(fontSize: 12, color: AppTheme.TextSecondary),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.timer_outlined, size: 64, color: AppTheme.TextSecondary.withValues(alpha: 0.3)),
          const SizedBox(height: 16),
          Text(l10n.timerEmpty, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(l10n.timerEmptyHint, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: () {
              context.pushReplacement('/timer_setup');
            },
            icon: const Icon(Icons.settings),
            label: Text(l10n.timerSetup),
          ),
        ],
      ),
    );
  }

  Widget _buildControls() {
    final l10n = AppLocalizations.of(context)!;
    if (!_isRunning && _mode == TimerMode.idle) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _startPractice,
            icon: const Icon(Icons.play_arrow),
            label: Text(l10n.startPractice),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.all(16),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _buildControlButton(
          icon: Icons.replay,
          label: l10n.timerAgain,
          onTap: _resetTimer,
        ),
        const SizedBox(width: 24),
        _buildControlButton(
          icon: _isPaused ? Icons.play_arrow : Icons.pause,
          label: _isPaused ? l10n.timerResume : l10n.timerPause,
          onTap: _togglePause,
          isLarge: true,
        ),
        const SizedBox(width: 24),
        _buildControlButton(
          icon: Icons.skip_next,
          label: l10n.timerSkip,
          onTap: _skipToNext,
        ),
      ],
    );
  }

  void _skipToNext() {
    if (!_isRunning || _isPaused) return;
    _timer?.cancel();
    _secondsRemaining = 0;
    _onTimerComplete();
  }

  Widget _buildControlButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool isLarge = false,
  }) {
    final size = isLarge ? 64.0 : 52.0;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isLarge ? AppTheme.AccentInk : AppTheme.SurfaceLight,
              border: Border.all(color: AppTheme.CardBorder),
            ),
            child: Icon(
              icon,
              color: isLarge ? AppTheme.AccentOn : AppTheme.TextPrimary,
              size: isLarge ? 32 : 24,
            ),
          ),
          const SizedBox(height: 6),
          Text(label, style: TextStyle(fontSize: 11, color: AppTheme.TextSecondary)),
        ],
      ),
    );
  }

  Widget _buildProgressList() {
    return Expanded(
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: _asanas.length,
        itemBuilder: (context, index) {
          final asana = _asanas[index];
          final isCompleted = _completedAsanas.contains(asana['name']);
          final isCurrent = index == _currentAsanaIndex &&
              (_mode == TimerMode.asana || _mode == TimerMode.paused);

          return Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: isCurrent
                  ? _modeColor().withValues(alpha: 0.15)
                  : isCompleted
                      ? AppTheme.AccentGreen.withValues(alpha: 0.08)
                      : AppTheme.Surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isCurrent
                    ? _modeColor().withValues(alpha: 0.5)
                    : isCompleted
                        ? AppTheme.AccentGreen.withValues(alpha: 0.3)
                        : AppTheme.CardBorder,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  isCompleted
                      ? Icons.check_circle
                      : isCurrent
                          ? Icons.play_circle
                          : Icons.circle_outlined,
                  color: isCompleted
                      ? AppTheme.AccentGreenInk
                      : isCurrent
                          ? _modeColor()
                          : AppTheme.TextSecondary,
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    asana['name_display'] ?? asana['name'] ?? '',
                    style: TextStyle(
                      fontSize: 13,
                      color: isCompleted
                          ? AppTheme.AccentGreenInk
                          : isCurrent
                              ? AppTheme.TextPrimary
                              : AppTheme.TextSecondary,
                      fontWeight: isCurrent ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ),
                Text(
                  AppLocalizations.of(context)!
                      .secondsShort(asana['duration_seconds'] ?? 60),
                  style: TextStyle(fontSize: 11, color: AppTheme.TextSecondary),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String text;
  final Color? color;
  const _Pill({required this.text, this.color});
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: color ?? Colors.black45, borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
    );
  }
}

class _StepImage extends StatefulWidget {
  final String? url;
  const _StepImage({required this.url});
  @override
  State<_StepImage> createState() => _StepImageState();
}

class _StepImageState extends State<_StepImage> {
  bool _triedPng = false;
  bool _failed = false;

  @override
  void didUpdateWidget(covariant _StepImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) { _triedPng = false; _failed = false; }
  }

  @override
  Widget build(BuildContext context) {
    final raw = widget.url;
    if (raw == null || raw.isEmpty || _failed) {
      return Container(color: AppTheme.SurfaceLight, child: const Center(child: Text('🧘', style: TextStyle(fontSize: 52))));
    }
    String resolved = ApiClient().resolveUrl(raw);
    if (_triedPng && RegExp(r'\.(jpg|jpeg)(\?|$)', caseSensitive: false).hasMatch(resolved)) {
      resolved = resolved.replaceFirstMapped(RegExp(r'\.(jpg|jpeg)(\?|$)', caseSensitive: false), (m) => '.png${m.group(2) ?? ''}');
    }
    return Image.network(
      resolved,
      fit: BoxFit.contain,
      alignment: Alignment.center,
      errorBuilder: (context, error, stack) {
        if (!_triedPng && RegExp(r'\.(jpg|jpeg)(\?|$)', caseSensitive: false).hasMatch(resolved)) {
          WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) setState(() => _triedPng = true); });
          return Container(color: AppTheme.SurfaceLight);
        }
        WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && !_failed) setState(() => _failed = true); });
        return Container(color: AppTheme.SurfaceLight, child: const Center(child: Text('🧘', style: TextStyle(fontSize: 52))));
      },
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return Container(color: AppTheme.SurfaceLight, child: const Center(child: CircularProgressIndicator(strokeWidth: 2)));
      },
    );
  }
}
