import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:dio/dio.dart';
import 'package:dharana_app/app/theme.dart';
import 'package:dharana_app/core/api/api_client.dart';
import 'package:dharana_app/l10n/app_localizations.dart';

class GeneratorScreen extends StatefulWidget {
  const GeneratorScreen({super.key});

  @override
  State<GeneratorScreen> createState() => _GeneratorScreenState();
}

class _GeneratorScreenState extends State<GeneratorScreen> {
  static const _difficulties = ['beginner', 'intermediate', 'advanced'];
  static const _durations = [15, 30, 60];
  static const _focuses = ['', 'back', 'legs', 'balance', 'flexibility', 'energy'];

  final _api = ApiClient();
  final _pageController = PageController();

  String _difficulty = 'intermediate';
  int _duration = 30;
  String _focus = '';

  bool _generating = false;
  bool _starting = false;
  Map<String, dynamic>? _result;
  bool _limitHit = false;
  String? _error;
  int _previewIndex = 0;
  bool _cardsMode = true;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    setState(() {
      _generating = true;
      _error = null;
      _limitHit = false;
      _result = null;
      _previewIndex = 0;
      _cardsMode = true;
    });
    try {
      final resp = await _api.generatePractice(
        difficulty: _difficulty,
        durationMinutes: _duration,
        focus: _focus.isEmpty ? null : _focus,
      );
      if (mounted) setState(() => _result = resp);
    } on DioException catch (e) {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        if (e.response?.statusCode == 403) {
          setState(() => _limitHit = true);
        } else {
          setState(() => _error = l10n.generatorError);
        }
      }
    } catch (_) {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        setState(() => _error = l10n.generatorError);
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _start() async {
    final result = _result;
    if (result == null) return;
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      await _api.startPractice();
    } catch (_) {}

    if (mounted) {
      setState(() => _starting = false);
      final items = result['items'] as List<dynamic>? ?? [];
      final asanas = items.map((e) {
        final m = (e as Map<String, dynamic>);
        return {
          'name': m['name'],
          'name_ru': m['name_ru'],
          'name_en': m['name_en'],
          'duration_seconds': m['duration_seconds'],
          'rest_seconds': m['rest_seconds'] ?? 0,
          'image_url': m['image_url'],
          'category_id': m['category_id'],
          'category_name': m['category_name'],
          'difficulty': m['difficulty'],
        };
      }).toList();
      await context.push('/timer', extra: asanas);
    }
  }

  String _fmtTotal(AppLocalizations l10n, int seconds) {
    final m = seconds ~/ 60;
    if (m >= 60 && m % 60 == 0) return l10n.generatorHour(m ~/ 60);
    return l10n.generatorMinutes(m);
  }

  String _displayName(Map<String, dynamic> item) {
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    if (isEn) return (item['name_en'] ?? item['name'] ?? '').toString();
    return (item['name_ru'] ?? item['name'] ?? '').toString();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.generatorTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          Text(l10n.generatorDesc, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 24),
          _Section(title: l10n.generatorLevel, children: _difficultyChips(l10n)),
          const SizedBox(height: 20),
          _Section(title: l10n.generatorDuration, children: _durationChips(l10n)),
          const SizedBox(height: 20),
          _Section(title: l10n.generatorFocus, children: _focusChips(l10n)),
          const SizedBox(height: 24),
          if (_limitHit) _limitCard(context),
          if (_error != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.Danger.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(_error!, style: TextStyle(color: AppTheme.Danger)),
              ),
            ),
          ],
          if (_result == null)
            FilledButton(
              onPressed: _generating ? null : _generate,
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
              child: Text(_generating ? l10n.generatorGenerating : l10n.generatorGenerate),
            )
          else
            _resultCard(context, l10n),
          if (_starting)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }

  List<Widget> _difficultyChips(AppLocalizations l10n) {
    return _difficulties.map((d) {
      final label = switch (d) {
        'beginner' => l10n.generatorBeginner,
        'intermediate' => l10n.generatorIntermediate,
        _ => l10n.generatorAdvanced,
      };
      return _Chip(label: label, selected: _difficulty == d, onTap: () => setState(() { _difficulty = d; _result = null; }));
    }).toList();
  }

  List<Widget> _durationChips(AppLocalizations l10n) {
    return _durations.map((d) => _Chip(
      label: l10n.generatorMinutes(d),
      selected: _duration == d,
      onTap: () => setState(() { _duration = d; _result = null; }),
    )).toList();
  }

  List<Widget> _focusChips(AppLocalizations l10n) {
    return _focuses.map((f) {
      final label = switch (f) {
        '' => l10n.generatorNoFocus,
        'back' => l10n.generatorFocusBack,
        'legs' => l10n.generatorFocusLegs,
        'balance' => l10n.generatorFocusBalance,
        'flexibility' => l10n.generatorFocusFlexibility,
        _ => l10n.generatorFocusEnergy,
      };
      return _Chip(label: label, selected: _focus == f, onTap: () => setState(() { _focus = f; _result = null; }));
    }).toList();
  }

  Widget _resultCard(BuildContext context, AppLocalizations l10n) {
    final result = _result!;
    final items = (result['items'] as List<dynamic>? ?? []);
    final totalSeconds = (result['total_duration_seconds'] as num?)?.toInt() ?? 0;
    final calories = (result['estimated_calories'] as num?)?.toInt() ?? 0;
    final isEn = Localizations.localeOf(context).languageCode == 'en';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(l10n.generatorYourPractice, style: Theme.of(context).textTheme.titleLarge),
            Row(children: [
              _ModeToggle(cardsMode: _cardsMode, isEn: isEn, onChanged: (v) => setState(() => _cardsMode = v)),
              TextButton(onPressed: () => setState(() { _result = null; _previewIndex = 0; }), child: Text(l10n.generatorRebuild)),
            ]),
          ],
        ),
        if (_cardsMode)
          _cardsPreview(items, isEn)
        else
          _listPreview(items, l10n),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(color: AppTheme.Surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppTheme.CardBorder)),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              Text(l10n.generatorAsanCount(items.length), style: TextStyle(color: AppTheme.TextSecondary, fontSize: 13)),
              Text('·', style: TextStyle(color: AppTheme.CardBorder)),
              Text(_fmtTotal(l10n, totalSeconds), style: TextStyle(color: AppTheme.TextSecondary, fontSize: 13)),
              if (calories > 0) ...[
                Text('·', style: TextStyle(color: AppTheme.CardBorder)),
                Text(l10n.generatorCalories(calories), style: TextStyle(color: AppTheme.TextSecondary, fontSize: 13)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _starting ? null : _start,
          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
          child: Text(l10n.startPractice),
        ),
      ],
    );
  }

  Widget _cardsPreview(List<dynamic> items, bool isEn) {
    if (items.isEmpty) return const SizedBox();
    final safeIndex = _previewIndex.clamp(0, items.length - 1);
    final item = items[safeIndex] as Map<String, dynamic>;
    final name = _displayName(item);
    final imageUrl = item['image_url'] as String?;
    final seconds = (item['duration_seconds'] as num?)?.toInt() ?? 0;
    final rest = (item['rest_seconds'] as num?)?.toInt() ?? 0;
    final difficulty = (item['difficulty'] as num?)?.toInt();

    return Column(
      children: [
        Container(
          decoration: BoxDecoration(color: AppTheme.Surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: AppTheme.CardBorder)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 4 / 5,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _AsanaImage(url: imageUrl),
                    Positioned(
                      left: 12, top: 12,
                      child: _Badge(text: '${safeIndex + 1} / ${items.length}'),
                    ),
                    if (difficulty != null)
                      Positioned(
                        right: 12, top: 12,
                        child: _Badge(text: '★' * difficulty.clamp(1, 5)),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if ((item['category_name'] ?? item['category_id']) != null)
                    Text((item['category_name'] ?? item['category_id']).toString().toUpperCase(), style: TextStyle(fontSize: 11, color: AppTheme.TextSecondary, letterSpacing: 0.5)),
                  const SizedBox(height: 4),
                  Text(name, style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 6),
                  Text(rest > 0 ? '$seconds ${isEn ? 'sec' : 'сек'} · ${isEn ? 'rest' : 'отдых'} $rest ${isEn ? 'sec' : 'сек'}' : '$seconds ${isEn ? 'sec' : 'сек'}', style: TextStyle(color: AppTheme.TextSecondary, fontSize: 13)),
                ]),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            OutlinedButton(
              onPressed: safeIndex == 0 ? null : () { setState(() => _previewIndex = safeIndex - 1); _pageController.animateToPage(_previewIndex, duration: const Duration(milliseconds: 200), curve: Curves.easeOut); },
              child: Text(isEn ? '← Prev' : '← Назад'),
            ),
            Expanded(
              child: SizedBox(
                height: 28,
                child: Center(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: List.generate(items.length, (i) => GestureDetector(
                        onTap: () => setState(() => _previewIndex = i),
                        child: Container(
                          width: 8, height: 8, margin: const EdgeInsets.symmetric(horizontal: 3),
                          decoration: BoxDecoration(shape: BoxShape.circle, color: i == safeIndex ? AppTheme.Accent : AppTheme.CardBorder),
                        ),
                      )),
                    ),
                  ),
                ),
              ),
            ),
            OutlinedButton(
              onPressed: safeIndex >= items.length - 1 ? null : () { setState(() => _previewIndex = safeIndex + 1); },
              child: Text(isEn ? 'Next →' : 'Далее →'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 68,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final it = items[i] as Map<String, dynamic>;
              final selected = i == safeIndex;
              return GestureDetector(
                onTap: () => setState(() => _previewIndex = i),
                child: Container(
                  width: 68,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: selected ? AppTheme.AccentInk : AppTheme.CardBorder, width: selected ? 1.5 : 1),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Opacity(
                    opacity: selected ? 1 : 0.7,
                    child: _AsanaImage(url: it['image_url'] as String?, compact: true),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _listPreview(List<dynamic> items, AppLocalizations l10n) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: AppTheme.Surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppTheme.CardBorder)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: List.generate(items.length, (i) {
          final item = items[i] as Map<String, dynamic>;
          final name = _displayName(item);
          final dure = (item['duration_seconds'] as num?)?.toInt() ?? 0;
          final rest = (item['rest_seconds'] as num?)?.toInt() ?? 0;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                SizedBox(width: 24, child: Text('${i + 1}.', style: TextStyle(color: AppTheme.TextSecondary, fontSize: 12))),
                Expanded(child: Text(name, style: Theme.of(context).textTheme.bodyMedium)),
                Text(rest > 0 ? l10n.secPlusRest(dure, rest) : l10n.secOnly(dure), style: TextStyle(color: AppTheme.TextSecondary, fontSize: 12)),
              ],
            ),
          );
        }),
      ),
    );
  }

  Widget _limitCard(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: AppTheme.Surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppTheme.CardBorder)),
      child: Column(
        children: [
          const Text('🔒', style: TextStyle(fontSize: 32)),
          const SizedBox(height: 8),
          Text(l10n.generatorLimitTitle, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(l10n.generatorLimitDesc, textAlign: TextAlign.center, style: TextStyle(color: AppTheme.TextSecondary, fontSize: 13)),
          const SizedBox(height: 16),
          SizedBox(width: double.infinity, child: FilledButton(onPressed: () => context.push('/subscription'), child: Text(l10n.generatorGetPremium))),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Section({required this.title, required this.children});
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 0.5, color: AppTheme.TextSecondary)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: children),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _Chip({required this.label, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? AppTheme.Accent.withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: selected ? AppTheme.AccentInk : AppTheme.CardBorder),
        ),
        child: Text(label, style: TextStyle(fontSize: 14, color: selected ? AppTheme.AccentInk : AppTheme.TextSecondary, fontWeight: selected ? FontWeight.w600 : FontWeight.normal)),
      ),
    );
  }
}

class _ModeToggle extends StatelessWidget {
  final bool cardsMode;
  final bool isEn;
  final ValueChanged<bool> onChanged;
  const _ModeToggle({required this.cardsMode, required this.isEn, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    Widget btn(String label, bool active, VoidCallback onTap) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: active ? AppTheme.Accent.withValues(alpha: 0.12) : Colors.transparent, borderRadius: BorderRadius.circular(16)),
        child: Text(label, style: TextStyle(fontSize: 12, color: active ? AppTheme.AccentInk : AppTheme.TextSecondary, fontWeight: active ? FontWeight.w600 : FontWeight.normal)),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: AppTheme.CardBorder)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        btn(isEn ? 'Cards' : 'Карточки', cardsMode, () => onChanged(true)),
        btn(isEn ? 'List' : 'Список', !cardsMode, () => onChanged(false)),
      ]),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  const _Badge({required this.text});
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

class _AsanaImage extends StatefulWidget {
  final String? url;
  final bool compact;
  const _AsanaImage({required this.url, this.compact = false});
  @override
  State<_AsanaImage> createState() => _AsanaImageState();
}

class _AsanaImageState extends State<_AsanaImage> {
  bool _triedPng = false;
  bool _failed = false;

  @override
  void didUpdateWidget(covariant _AsanaImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _triedPng = false;
      _failed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final raw = widget.url;
    if (raw == null || raw.isEmpty || _failed) {
      return Container(
        color: AppTheme.SurfaceLight,
        child: Center(child: Text('🧘', style: TextStyle(fontSize: widget.compact ? 24 : 56))),
      );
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
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _triedPng = true);
          });
          return Container(color: AppTheme.SurfaceLight);
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_failed) setState(() => _failed = true);
        });
        return Container(color: AppTheme.SurfaceLight, child: Center(child: Text('🧘', style: TextStyle(fontSize: widget.compact ? 24 : 56))));
      },
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return Container(color: AppTheme.SurfaceLight, child: const Center(child: CircularProgressIndicator(strokeWidth: 2)));
      },
    );
  }
}
