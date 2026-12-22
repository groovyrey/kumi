import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../config.dart';
import '../services/playapi_service.dart';
import '../services/resolver_service.dart';
import '../services/watch_history.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/embed_ad_guard.dart';

/// Immersive full-screen player. Native direct-file sources (VidLink,
/// 111Movies) are resolved through the worker and played with media_kit. When
/// no native source resolves for a title, playback falls back to the CineSrc
/// embed in the WebView with the ad layer stripped by the guard.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.title,
    required this.id,
    required this.media,
    this.season = 1,
    this.episode = 1,
    this.preferredProvider,
    this.forceEmbed = false,
  });

  final String title;
  final int id;
  final String media;

  /// For TV titles: the season and episode selected on the info page.
  final int season;
  final int episode;

  /// When set, this native provider ('vidlink' | 'vidlove') is tried first.
  final String? preferredProvider;

  /// When true, skip native sources and go straight to the embed.
  final bool forceEmbed;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  final ResolverService _resolver = ResolverService();
  final PlayapiService _playapi = PlayapiService();

  _PlayerMode _mode = _PlayerMode.loading;
  Player? _player;
  VideoController? _videoController;
  StreamSubscription<String>? _errorSub;
  WebViewController? _web;
  String _nativeLabel = '';
  String _fallbackNotice = '';
  bool _nativeFailed = false;
  bool _controlsVisible = true;
  bool _framed = true;
  Timer? _hideTimer;
  double? _dragSeconds;
  bool? _seekEffectForward;
  int _seekEffectId = 0;
  Timer? _seekEffectTimer;
  String? _nativeSourceName;
  List<SubtitleInfo> _subtitles = const [];
  String? _activeSubtitleUrl;
  List<QualityOption> _qualities = const [];
  final List<String> _diagnostics = [];
  String _webViewUa = '';
  final List<ResolvedSource> _resolvedSources = [];
  String _currentQuality = '';
  Map<String, String> _sourceHeaders = const {};

  // Settings snapshot taken when the player opens.
  PlaybackEngine _engine = PlaybackEngine.native;
  bool _hardwareDecode = false;
  double _defaultRate = 1.0;
  String _preferredSubtitle = '';
  ControlsTimeout _controlsTimeout = ControlsTimeout.short;
  SourceOrder _sourceOrder = SourceOrder.auto;
  bool _keepAwake = true;
  String _quality = 'auto';

  // Resume / progress tracking for the native player.
  Duration? _resumePosition;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<void>? _completedSub;
  Duration _lastPosition = Duration.zero;
  DateTime _lastSaveAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    final app = context.read<AppState>();
    _engine = app.engine;
    _hardwareDecode = app.hardwareDecode;
    _defaultRate = app.defaultSpeed;
    _preferredSubtitle = app.preferredSubtitle;
    _controlsTimeout = app.controlsTimeout;
    _sourceOrder = app.sourceOrder;
    _keepAwake = app.keepAwake;
    _quality = app.quality.value;
    unawaited(_loadResume());
    _start();
  }

  Future<void> _loadResume() async {
    await WatchHistory.instance.ensureLoaded();
    if (!mounted) return;
    _resumePosition = WatchHistory.instance.resumePosition(
      widget.id,
      _type,
      season: widget.season,
      episode: widget.episode,
    );
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    unawaited(WakelockPlus.disable());
    unawaited(_saveFinalProgress());
    unawaited(_positionSub?.cancel());
    unawaited(_completedSub?.cancel());
    _positionSub = null;
    _completedSub = null;
    _hideTimer?.cancel();
    _seekEffectTimer?.cancel();
    unawaited(_errorSub?.cancel());
    _errorSub = null;
    EmbedAdGuard.detach();
    final player = _player;
    _player = null;
    _videoController = null;
    if (player != null) unawaited(player.dispose());
    super.dispose();
  }

  Future<void> _saveFinalProgress() async {
    if (_lastPosition > const Duration(seconds: 5)) {
      await _saveProgress(_lastPosition);
      _lastPosition = Duration.zero;
    }
  }

  Future<void> _saveProgress(Duration position) async {
    if (position < const Duration(seconds: 5)) return;
    final duration = _player?.state.duration ?? Duration.zero;
    if (duration > Duration.zero &&
        position >= duration - const Duration(seconds: 15)) {
      await WatchHistory.instance.clearProgress(
        widget.id,
        _type,
        season: widget.season,
        episode: widget.episode,
      );
      return;
    }
    await WatchHistory.instance.updateProgress(
      widget.id,
      _type,
      season: widget.season,
      episode: widget.episode,
      position: position,
    );
  }

  /// Seeks to the saved position once the video actually starts playing.
  /// Waiting on `playing` avoids seeking while the buffer is still warming
  /// up, and overriding a manual seek while still near the start is avoided.
  Future<void> _seekAfterOpen(Player player) async {
    var resume = _resumePosition;
    if (resume == null) {
      await WatchHistory.instance.ensureLoaded();
      if (!mounted || !identical(_player, player)) return;
      resume = WatchHistory.instance.resumePosition(
        widget.id,
        _type,
        season: widget.season,
        episode: widget.episode,
      );
      _resumePosition = resume;
    }
    if (resume == null || resume <= const Duration(seconds: 5)) return;
    final playing = Completer<void>();
    late final StreamSubscription<bool> sub;
    sub = player.stream.playing.listen((value) {
      if (value && !playing.isCompleted) playing.complete();
    });
    try {
      await Future.any<void>([
        playing.future,
        Future<void>.delayed(const Duration(seconds: 3)),
      ]);
    } finally {
      await sub.cancel();
    }
    if (!mounted || !identical(_player, player)) return;
    if (player.state.position < const Duration(seconds: 8)) {
      player.seek(resume);
    }
  }

  String get _type => widget.media == 'tvplay' ? 'tv' : 'movie';

  String _embedUrl() {
    final src = EmbedSources.sources.first;
    return src.$2(
      id: widget.id,
      media: widget.media,
      season: widget.season,
      episode: widget.episode,
    );
  }

  List<({String name, String label})> _providers = const [];
  int _providerIndex = 0;

  /// Native-first: try every direct-file provider, then fall back to embed.
  /// An explicit [PlayerScreen.preferredProvider] is attempted first (and
  /// removed from the later pass so it is not tried twice).
  Future<void> _start() async {
    if (widget.forceEmbed || _engine == PlaybackEngine.embed) {
      _fallbackToEmbed();
      return;
    }
    final preferred =
        widget.preferredProvider ??
        (_sourceOrder == SourceOrder.auto ? null : _sourceOrder.name);
    await _startWithPreferred(preferred);
  }

  /// Rebuilds the native provider queue with [preferred] first and runs it.
  /// Also used when the user switches source mid-playback.
  Future<void> _startWithPreferred(String? preferred) async {
    _resolvedSources.clear();
    _providers = [
      for (final p in NativeSources.providers)
        if (p.name == preferred) p,
      for (final p in NativeSources.providers)
        if (p.name != preferred) p,
    ];
    _providerIndex = 0;
    await _tryNextProvider();
  }

  Future<void> _tryNextProvider() async {
    while (_providerIndex < _providers.length) {
      final provider = _providers[_providerIndex++];
      try {
        final source = provider.name == PlayapiService.providerName
            ? await _playapi.resolve(
                type: _type,
                id: widget.id,
                season: widget.season,
                episode: widget.episode,
              )
            : await _resolver.resolve(
                provider: provider.name,
                type: _type,
                id: widget.id,
                season: widget.season,
                episode: widget.episode,
                quality: _quality,
              );
        if (!mounted) return;
        _resolvedSources.add(source);
        final started = await _playNative(
          source,
          provider.name,
          provider.label,
        );
        if (!mounted) return;
        if (started) return;
      } catch (error) {
        if (!mounted) return;
        debugPrint('[player] source $provider failed: $error');
        setState(() => _diagnostics.add('${provider.label}: $error'));
      }
    }
    if (!mounted) return;
    _fallbackToEmbed(
      notice:
          'Direct playback wasn\'t possible for this title, so Kumi opened the embed player instead.',
    );
  }

  /// Starts native playback; returns true when the media actually opened.
  Future<bool> _playNative(
    ResolvedSource source,
    String name,
    String label,
  ) async {
    final player = Player();
    final controller = VideoController(
      player,
      // Hardware decode can be enabled in Settings; off by default because
      // MediaCodec has been flaky for both H.264 and HEVC on some devices.
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: _hardwareDecode,
      ),
    );
    final errorSub = player.stream.error.listen((message) {
      if (!mounted || !identical(_player, player)) return;
      debugPrint('[player] native error: $message');
      unawaited(_retryAfterRuntimeError());
    });
    _errorSub = errorSub;
    setState(() {
      _mode = _PlayerMode.loading;
      _nativeLabel = label;
      _nativeSourceName = name;
      _subtitles = source.subtitles;
      _activeSubtitleUrl = null;
      _qualities = source.qualities;
      _currentQuality = source.qualities.isNotEmpty
          ? source.qualities.first.label
          : source.quality;
      _sourceHeaders = source.headers;
      _nativeFailed = false;
    });
    try {
      await player.open(Media(source.playUrl, httpHeaders: source.headers));
      if (!mounted) {
        unawaited(errorSub.cancel());
        unawaited(player.dispose());
        return false;
      }
      setState(() {
        _player = player;
        _videoController = controller;
        _mode = _PlayerMode.native;
        _diagnostics.clear();
      });
      _lastPosition = Duration.zero;
      _positionSub?.cancel();
      _positionSub = player.stream.position.listen(_onNativePosition);
      _completedSub?.cancel();
      _completedSub = player.stream.completed.listen((_) {
        unawaited(
          WatchHistory.instance.clearProgress(
            widget.id,
            _type,
            season: widget.season,
            episode: widget.episode,
          ),
        );
      });
      if (_resumePosition != null) unawaited(_seekAfterOpen(player));
      if (_defaultRate != 1.0) unawaited(player.setRate(_defaultRate));
      _applyPreferredSubtitle(player);
      if (_keepAwake) unawaited(WakelockPlus.enable());
      _scheduleHide();
      return true;
    } catch (error) {
      debugPrint('[player] open failed: $error');
      setState(() => _diagnostics.add('$label: could not open the stream'));
      unawaited(errorSub.cancel());
      unawaited(player.dispose());
      return false;
    }
  }

  void _onNativePosition(Duration position) {
    _lastPosition = position;
    final now = DateTime.now();
    if (now.difference(_lastSaveAt).inSeconds < 8) return;
    _lastSaveAt = now;
    unawaited(_saveProgress(position));
  }

  /// When the user set a preferred subtitle language in Settings, pick the
  /// first source track whose language mentions it.
  void _applyPreferredSubtitle(Player player) {
    if (_preferredSubtitle.isEmpty) return;
    final pref = _preferredSubtitle.toLowerCase();
    SubtitleInfo? match;
    for (final s in _subtitles) {
      if (s.label.toLowerCase().contains(pref)) {
        match = s;
        break;
      }
    }
    if (match == null) return;
    final found = match;
    setState(() => _activeSubtitleUrl = found.url);
    unawaited(
      player.setSubtitleTrack(
        SubtitleTrack.uri(found.url, title: found.label, language: found.label),
      ),
    );
  }

  /// Tears down the failed native player and tries the next provider, so a
  /// source that opens but fails at decode time is automatically superseded.
  Future<void> _retryAfterRuntimeError() async {
    final broken = _player;
    final brokenSub = _errorSub;
    setState(() {
      _player = null;
      _videoController = null;
      _nativeSourceName = null;
      _subtitles = const [];
      _activeSubtitleUrl = null;
      _mode = _PlayerMode.loading;
    });
    _errorSub = null;
    unawaited(brokenSub?.cancel());
    await broken?.dispose();
    if (!mounted) return;
    await _tryNextProvider();
  }

  /// The name of the source currently on screen ('vidlink' | 'vidlove' |
  /// 'CineSrc'), used to highlight the active item in the switch sheet.
  String? _currentSourceName() {
    if (_mode == _PlayerMode.embed) return EmbedSources.sources.first.$1;
    if (_mode == _PlayerMode.native) return _nativeSourceName;
    return null;
  }

  /// Re-runs the native source chain after a failure, keeping the embed as
  /// the final fallback.
  void _retryPlayback() {
    setState(() {
      _nativeFailed = false;
      _diagnostics.clear();
      _mode = _PlayerMode.loading;
    });
    unawaited(_start());
  }

  /// Tears down whatever is playing and starts the requested source over.
  void _switchSource(String name) {
    if (name == _currentSourceName()) return;
    _hideTimer?.cancel();
    final broken = _player;
    final brokenSub = _errorSub;
    setState(() {
      _nativeFailed = false;
      _fallbackNotice = '';
      _player = null;
      _videoController = null;
      _nativeSourceName = null;
      _subtitles = const [];
      _activeSubtitleUrl = null;
      _web = null;
      _mode = _PlayerMode.loading;
    });
    _errorSub = null;
    unawaited(brokenSub?.cancel());
    unawaited(broken?.dispose());
    if (name == EmbedSources.sources.first.$1) {
      _fallbackToEmbed();
    } else {
      unawaited(_startWithPreferred(name));
    }
  }

  void _showSourceSheet(BuildContext context) {
    final current = _currentSourceName();
    final items = [
      for (final p in NativeSources.providers)
        (name: p.name, label: p.label, current: p.name == current),
      (
        name: EmbedSources.sources.first.$1,
        label: EmbedSources.sources.first.$1,
        current: EmbedSources.sources.first.$1 == current,
      ),
    ];
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.appSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.65,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Switch source',
                    style: context.appTextTheme.titleMedium?.copyWith(
                      color: context.appOnSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 4),
                  children: [
                    for (final item in items)
                      ListTile(
                        leading: Icon(
                          item.current
                              ? PhosphorIcons.checkCircle()
                              : PhosphorIcons.playCircle(),
                          color: item.current
                              ? context.appAccent
                              : context.appOnSurfaceVariant,
                        ),
                        title: Text(
                          item.label,
                          style: context.appTextTheme.bodyMedium?.copyWith(
                            color: context.appOnSurface,
                          ),
                        ),
                        trailing: item.current
                            ? Icon(
                                PhosphorIcons.check(),
                                color: context.appAccent,
                              )
                            : null,
                        onTap: () {
                          Navigator.pop(sheetContext);
                          if (!item.current) _switchSource(item.name);
                        },
                      ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _fallbackToEmbed({String? notice}) {
    if (!mounted) return;
    // A plain HTML video page is far lighter than the full embed site and
    // still works on old WebViews (the TV ships Chromium 83), so it is tried
    // first whenever a stream URL was resolved.
    final source = _firstPlayableSource();
    final controller = source != null
        ? _buildVideoController(source)
        : _buildController(_embedUrl());
    setState(() {
      _web = controller;
      _mode = _PlayerMode.embed;
      _nativeFailed = notice != null;
      _fallbackNotice = notice ?? '';
    });
    _scheduleHide();
  }

  /// True when a resolved URL points at media rather than a web page. Some
  /// providers return HTML landing pages, which can never play in a video tag.
  static bool _looksPlayable(String url) {
    final lower = url.toLowerCase();
    if (lower.contains('fzmovies')) return false;
    return lower.contains('.m3u8') ||
        RegExp(r'\.(mp4|mkv|webm)(\?|$)').hasMatch(lower) ||
        lower.contains('/manifest') ||
        lower.contains('.mpd');
  }

  /// Best resolved source for the HTML5 fallback: the first that is real
  /// media, in provider order (YFlix first).
  ResolvedSource? _firstPlayableSource() {
    for (final source in _resolvedSources) {
      if (_looksPlayable(source.playUrl)) return source;
    }
    return _resolvedSources.isEmpty ? null : _resolvedSources.first;
  }

  /// Minimal HTML5 player for an already resolved stream. The page is loaded
  /// under the provider origin so the media CDN sees the expected Referer.
  WebViewController _buildVideoController(ResolvedSource source) {
    final controller = _newController();
    final html = '''
<!DOCTYPE html>
<html><head><meta name="viewport" content="width=device-width, initial-scale=1"></head>
<body style="margin:0;background:#000">
<video id="v" playsinline autoplay controls
  style="width:100vw;height:100vh;object-fit:contain;background:#000"
  src="${source.playUrl.replaceAll('"', '&quot;')}"></video>
<script>
  var v = document.getElementById('v');
  v.addEventListener('error', function () {
    KumiError.postMessage('video error ' + (v.error ? v.error.code : '?') + ' ' + v.currentSrc.slice(0, 120));
  });
</script>
</body></html>''';
    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'KumiError',
        onMessageReceived: (message) {
          if (!mounted) return;
          setState(() => _diagnostics.insert(0, 'video: ${message.message}'));
        },
      )
      ..loadHtmlString(html, baseUrl: 'https://yflix.in/');
    return controller;
  }

  WebViewController _newController() {
    late final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }
    return WebViewController.fromPlatformCreationParams(params);
  }

  WebViewController _buildController(String url) {
    final controller = _newController();
    // Record the real engine first (shown on TV diagnostics), then present a
    // normal Android Chrome: TV WebViews identify themselves as a TV and the
    // embed sites are tuned for Chrome.
    unawaited(
      controller.getUserAgent().then((ua) {
        if (mounted && ua != null) setState(() => _webViewUa = ua);
      }).catchError((_) {}),
    );
    unawaited(controller.setUserAgent(AppConfig.webUserAgent));
    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF000000))
      ..setOnConsoleMessage((message) {
        if (message.level != JavaScriptLogLevel.error) return;
        if (!mounted) return;
        setState(() {
          _diagnostics.insert(0, 'web: ${message.message}');
          if (_diagnostics.length > 6) _diagnostics.removeLast();
        });
      })
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            EmbedAdGuard.strip(controller);
          },
          onPageFinished: (_) {
            EmbedAdGuard.strip(controller);
          },
          onWebResourceError: (_) {},
          onNavigationRequest: EmbedAdGuard.guardNavigation,
        ),
      );

    if (controller.platform is AndroidWebViewController) {
      AndroidWebViewController.enableDebugging(false);
      (controller.platform as AndroidWebViewController)
          .setMediaPlaybackRequiresUserGesture(false);
    }

    controller.loadRequest(Uri.parse(url));
    EmbedAdGuard.attach(controller);
    return controller;
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (_controlsTimeout == ControlsTimeout.never) return;
    final delay = _controlsTimeout == ControlsTimeout.long
        ? const Duration(seconds: 8)
        : const Duration(seconds: 4);
    _hideTimer = Timer(delay, () {
      if (mounted) setState(() => _controlsVisible = false);
    });
  }

  void _toggleControls() {
    setState(() {
      _controlsVisible = !_controlsVisible;
      _scheduleHide();
    });
  }

  /// Drops the rounded frame and hides the system bars, or restores both.
  void _toggleFullscreen() {
    setState(() => _framed = !_framed);
    SystemChrome.setEnabledSystemUIMode(
      _framed ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky,
    );
  }

  String _fmtTime(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  Widget _bottomControls(BuildContext context) {
    final player = _player;
    if (_mode != _PlayerMode.native || player == null) {
      return const SizedBox.shrink();
    }
    final wide = MediaQuery.sizeOf(context).width > 520;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            Colors.black.withValues(alpha: 0.8),
            Colors.black.withValues(alpha: 0.25),
            Colors.transparent,
          ],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(16, 32, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _timeText(context, player.stream.position, player.state.position),
              const Spacer(),
              _timeText(context, player.stream.duration, player.state.duration),
            ],
          ),
          const SizedBox(height: 2),
          _seekBar(context, player),
          Row(
            children: [
              if (wide) _volumeControls(context, player),
              const Spacer(),
              _transport(context, player),
              const Spacer(),
              _qualityButton(context),
              _speedButton(context, player),
              _subtitleButton(context, player),
              _audioButton(context, player),
              IconButton(
                tooltip: _framed ? 'Fullscreen' : 'Exit fullscreen',
                visualDensity: VisualDensity.compact,
                onPressed: _toggleFullscreen,
                icon: Icon(
                  _framed
                      ? PhosphorIcons.cornersOut()
                      : PhosphorIcons.cornersIn(),
                  color: Colors.white,
                  size: 20,
                ),
              ),
              IconButton(
                tooltip: 'Switch source',
                visualDensity: VisualDensity.compact,
                onPressed: () => _showSourceSheet(context),
                icon: Icon(
                  PhosphorIcons.dotsThreeVertical(),
                  color: Colors.white,
                  size: 20,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Minimal transport cluster: back 10s, play/pause, forward 10s.
  Widget _transport(BuildContext context, Player player) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          padding: const EdgeInsets.all(6),
          iconSize: 28,
          tooltip: 'Back 10 seconds',
          onPressed: () {
            _hideTimer?.cancel();
            _seekBy(player, -10);
            _showSeekEffect(forward: false);
            _scheduleHide();
          },
          icon: Icon(PhosphorIcons.rewind(), color: Colors.white),
        ),
        _centerPlayPauseButton(context, player),
        IconButton(
          padding: const EdgeInsets.all(6),
          iconSize: 28,
          tooltip: 'Forward 10 seconds',
          onPressed: () {
            _hideTimer?.cancel();
            _seekBy(player, 10);
            _showSeekEffect(forward: true);
            _scheduleHide();
          },
          icon: Icon(PhosphorIcons.fastForward(), color: Colors.white),
        ),
      ],
    );
  }

  void _seekBy(Player player, int seconds) {
    var target = player.state.position + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    unawaited(player.seek(target));
  }

  /// Flashes the side indicator after a double-tap or transport seek.
  void _showSeekEffect({required bool forward}) {
    _seekEffectTimer?.cancel();
    setState(() {
      _seekEffectForward = forward;
      _seekEffectId++;
    });
    _seekEffectTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _seekEffectForward = null);
    });
  }

  Widget _seekEffectOverlay() {
    final forward = _seekEffectForward;
    return IgnorePointer(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: forward == null
            ? const SizedBox.shrink()
            : Align(
                key: ValueKey(_seekEffectId),
                alignment: forward
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 56),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          forward
                              ? PhosphorIcons.fastForward()
                              : PhosphorIcons.rewind(),
                          color: Colors.white,
                          size: 24,
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          '10s',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _centerPlayPauseButton(BuildContext context, Player player) {
    return StreamBuilder<bool>(
      stream: player.stream.playing,
      initialData: player.state.playing,
      builder: (context, snap) {
        final playing = snap.data ?? player.state.playing;
        final completed = player.state.completed;
        return IconButton(
          padding: const EdgeInsets.all(8),
          iconSize: 36,
          tooltip: playing ? 'Pause' : 'Play',
          onPressed: () {
            _hideTimer?.cancel();
            if (completed) {
              unawaited(player.seek(Duration.zero));
              unawaited(player.play());
            } else {
              unawaited(player.playOrPause());
            }
            _scheduleHide();
          },
          icon: Icon(
            completed
                ? PhosphorIcons.arrowsClockwise()
                : (playing ? PhosphorIcons.pause() : PhosphorIcons.play()),
            color: Colors.white,
          ),
        );
      },
    );
  }

  /// Compact speaker icon plus volume slider, shown on wide layouts.
  Widget _volumeControls(BuildContext context, Player player) {
    return StreamBuilder<double>(
      stream: player.stream.volume,
      initialData: player.state.volume,
      builder: (context, snap) {
        final volume = (snap.data ?? 100).clamp(0.0, 100.0);
        return Row(
          children: [
            IconButton(
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              tooltip: volume > 0 ? 'Mute' : 'Unmute',
              onPressed: () =>
                  unawaited(player.setVolume(volume > 0 ? 0 : 100)),
              icon: Icon(
                volume == 0
                    ? PhosphorIcons.speakerSlash()
                    : PhosphorIcons.speakerHigh(),
                color: Colors.white,
                size: 18,
              ),
            ),
            SizedBox(
              width: 72,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5,
                  ),
                  overlayShape: SliderComponentShape.noOverlay,
                  activeTrackColor: Colors.white,
                  inactiveTrackColor: Colors.white24,
                  thumbColor: Colors.white,
                ),
                child: Slider(
                  value: volume,
                  max: 100,
                  onChanged: (value) => unawaited(player.setVolume(value)),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _timeText(
    BuildContext context,
    Stream<Duration> stream,
    Duration initial,
  ) {
    return StreamBuilder<Duration>(
      stream: stream,
      initialData: initial,
      builder: (context, snap) {
        final value = snap.data ?? Duration.zero;
        return Text(
          _fmtTime(value),
          style: context.appTextTheme.bodySmall?.copyWith(
            color: Colors.white70,
          ),
        );
      },
    );
  }

  /// Thin progress track with a dot handle, draggable and tappable.
  Widget _seekBar(BuildContext context, Player player) {
    return StreamBuilder<Duration>(
      stream: player.stream.position,
      initialData: player.state.position,
      builder: (context, snapPos) {
        return StreamBuilder<Duration>(
          stream: player.stream.duration,
          initialData: player.state.duration,
          builder: (context, snapDur) {
            final duration = snapDur.data ?? Duration.zero;
            final max = duration.inMilliseconds > 0
                ? duration.inMilliseconds.toDouble()
                : 1.0;
            final drag = _dragSeconds;
            final value =
                (drag != null
                        ? drag * 1000
                        : (snapPos.data ?? Duration.zero).inMilliseconds
                              .toDouble())
                    .clamp(0.0, max);
            final fraction = (value / max).clamp(0.0, 1.0);
            return LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                void update(double dx) {
                  final f = (dx / width).clamp(0.0, 1.0);
                  setState(() => _dragSeconds = f * duration.inSeconds);
                }

                void commit() {
                  final target = _dragSeconds;
                  setState(() => _dragSeconds = null);
                  if (target != null) {
                    unawaited(player.seek(Duration(seconds: target.round())));
                  }
                  _scheduleHide();
                }

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (_) => _hideTimer?.cancel(),
                  onHorizontalDragUpdate: (d) => update(d.localPosition.dx),
                  onHorizontalDragEnd: (_) => commit(),
                  onTapDown: (d) => update(d.localPosition.dx),
                  onTapUp: (_) => commit(),
                  child: SizedBox(
                    height: 22,
                    child: Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        Container(
                          height: 3,
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        FractionallySizedBox(
                          widthFactor: fraction,
                          child: Container(
                            height: 3,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        Align(
                          alignment: Alignment(fraction * 2 - 1, 0),
                          child: Container(
                            width: 11,
                            height: 11,
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _showSpeedMenu(BuildContext context, Player player) {
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.appSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final s in speeds)
              ListTile(
                title: Text(
                  '${s.toStringAsFixed(2)}x',
                  style: context.appTextTheme.bodyMedium?.copyWith(
                    color: context.appOnSurface,
                  ),
                ),
                trailing: player.state.rate == s
                    ? Icon(PhosphorIcons.check(), color: context.appAccent)
                    : null,
                onTap: () {
                  Navigator.pop(sheetContext);
                  unawaited(player.setRate(s));
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _speedButton(BuildContext context, Player player) {
    return StreamBuilder<double>(
      stream: player.stream.rate,
      initialData: player.state.rate,
      builder: (context, snap) {
        final rate = snap.data ?? 1.0;
        return InkWell(
          onTap: () => _showSpeedMenu(context, player),
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text(
              '${rate.toStringAsFixed(2)}x',
              style: context.appTextTheme.labelMedium?.copyWith(
                color: Colors.white70,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
      },
    );
  }

  /// Quality label button; only shown when the source exposes several
  /// streams. Switching reopens the stream at the same position.
  Widget _qualityButton(BuildContext context) {
    if (_qualities.length < 2) return const SizedBox.shrink();
    return InkWell(
      onTap: () => _showQualitySheet(context),
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          _currentQuality.isEmpty ? 'Auto' : _currentQuality.split(',').first,
          style: context.appTextTheme.labelMedium?.copyWith(
            color: Colors.white70,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  void _showQualitySheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.6,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
                child: Text(
                  'Streams',
                  style: context.appTextTheme.headlineSmall?.copyWith(
                    color: context.appOnSurface,
                  ),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  children: [
                    for (final option in _qualities)
                      ListTile(
                        title: Text(
                          option.label,
                          style: context.appTextTheme.bodyMedium?.copyWith(
                            color: context.appOnSurface,
                          ),
                        ),
                        trailing: option.label == _currentQuality
                            ? Icon(
                                PhosphorIcons.check(),
                                color: context.appOnSurface,
                              )
                            : null,
                        onTap: () {
                          Navigator.pop(sheetContext);
                          unawaited(_switchQuality(option));
                        },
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

  Future<void> _switchQuality(QualityOption option) async {
    final player = _player;
    if (player == null || option.label == _currentQuality) return;
    final position = player.state.position;
    final wasPlaying = player.state.playing;
    setState(() => _currentQuality = option.label);
    await player.open(Media(option.url, httpHeaders: _sourceHeaders));
    await player.seek(position);
    if (wasPlaying) await player.play();
  }

  /// 'CC' button; only shown when the resolved source ships subtitle tracks.
  Widget _subtitleButton(BuildContext context, Player player) {
    if (_subtitles.isEmpty) return const SizedBox.shrink();
    return InkWell(
      onTap: () => _showSubtitleSheet(context, player),
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          'CC',
          style: context.appTextTheme.labelMedium?.copyWith(
            color: Colors.white70,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  /// Audio-track picker; only shown when the source exposes more than one.
  Widget _audioButton(BuildContext context, Player player) {
    return StreamBuilder<Tracks>(
      stream: player.stream.tracks,
      initialData: player.state.tracks,
      builder: (context, snap) {
        final tracks = snap.data ?? player.state.tracks;
        // Ignore the 'auto'/'no' placeholders; only show when several real
        // audio tracks are available to switch between.
        final realAudio = tracks.audio.where(
          (a) => a.id != 'auto' && a.id != 'no',
        );
        if (realAudio.length < 2) return const SizedBox.shrink();
        return InkWell(
          onTap: () => _showAudioSheet(context, player),
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text(
              'Audio',
              style: context.appTextTheme.labelMedium?.copyWith(
                color: Colors.white70,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
      },
    );
  }

  void _showSubtitleSheet(BuildContext context, Player player) {
    final items = <({bool isOff, String label, SubtitleInfo? sub})>[
      (isOff: true, label: 'Off', sub: null),
      for (final s in _subtitles) (isOff: false, label: s.label, sub: s),
    ];
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.appSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.65,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Subtitles',
                    style: context.appTextTheme.titleMedium?.copyWith(
                      color: context.appOnSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 4),
                  children: [
                    for (final item in items)
                      ListTile(
                        title: Text(
                          item.label,
                          style: context.appTextTheme.bodyMedium?.copyWith(
                            color: context.appOnSurface,
                          ),
                        ),
                        trailing: _activeSubtitleUrl == null && item.isOff
                            ? Icon(
                                PhosphorIcons.check(),
                                color: context.appAccent,
                              )
                            : (item.sub != null &&
                                  item.sub!.url == _activeSubtitleUrl)
                            ? Icon(
                                PhosphorIcons.check(),
                                color: context.appAccent,
                              )
                            : null,
                        onTap: () {
                          Navigator.pop(sheetContext);
                          final sub = item.sub;
                          if (sub == null) {
                            setState(() => _activeSubtitleUrl = null);
                            unawaited(
                              player.setSubtitleTrack(SubtitleTrack.no()),
                            );
                          } else {
                            setState(() => _activeSubtitleUrl = sub.url);
                            unawaited(
                              player.setSubtitleTrack(
                                SubtitleTrack.uri(
                                  sub.url,
                                  title: sub.label,
                                  language: sub.label,
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showAudioSheet(BuildContext context, Player player) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.appSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) => StreamBuilder<Tracks>(
        stream: player.stream.tracks,
        initialData: player.state.tracks,
        builder: (context, snapTracks) {
          return StreamBuilder<Track>(
            stream: player.stream.track,
            initialData: player.state.track,
            builder: (context, snapTrack) {
              final tracks = snapTracks.data ?? player.state.tracks;
              final selectedId = snapTrack.data?.audio.id;
              final realAudio = [
                for (final a in tracks.audio)
                  if (a.id != 'auto' && a.id != 'no') a,
              ];
              return SafeArea(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(sheetContext).size.height * 0.65,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Audio',
                            style: context.appTextTheme.titleMedium?.copyWith(
                              color: context.appOnSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      Flexible(
                        child: ListView(
                          shrinkWrap: true,
                          padding: const EdgeInsets.only(bottom: 4),
                          children: [
                            for (final audio in realAudio)
                              ListTile(
                                title: Text(
                                  _audioLabel(audio),
                                  style: context.appTextTheme.bodyMedium
                                      ?.copyWith(color: context.appOnSurface),
                                ),
                                trailing: audio.id == selectedId
                                    ? Icon(
                                        PhosphorIcons.check(),
                                        color: context.appAccent,
                                      )
                                    : null,
                                onTap: () {
                                  Navigator.pop(sheetContext);
                                  unawaited(player.setAudioTrack(audio));
                                },
                              ),
                            const SizedBox(height: 8),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  /// Human-readable audio track name: title or language, then codec and
  /// channel count, instead of the raw numeric track id.
  String _audioLabel(AudioTrack audio) {
    final parts = <String>[];
    final title = audio.title?.trim();
    final language = audio.language?.trim();
    if (title != null && title.isNotEmpty) {
      parts.add(title);
    } else if (language != null && language.isNotEmpty) {
      parts.add(language);
    } else {
      parts.add('Track ${audio.id}');
    }
    final codec = audio.codec?.trim();
    if (codec != null && codec.isNotEmpty) parts.add(codec.toUpperCase());
    final channels = audio.channelscount;
    if (channels != null && channels > 0) parts.add('$channels ch');
    return parts.join(', ');
  }

  Widget _videoBody() {
    final player = _player;
    final controller = _videoController;
    if (player == null || controller == null) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    return Center(
      child: Video(
        controller: controller,
        controls: NoVideoControls,
        fit: BoxFit.contain,
        fill: const Color(0xFF000000),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    return CallbackShortcuts(
      bindings: {
        // Hardware keys from TV remotes act on the native player.
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause): () {
          if (player != null) unawaited(player.playOrPause());
        },
        const SingleActivator(LogicalKeyboardKey.mediaFastForward): () {
          if (player != null) {
            _seekBy(player, 10);
            _showSeekEffect(forward: true);
          }
        },
        const SingleActivator(LogicalKeyboardKey.mediaRewind): () {
          if (player != null) {
            _seekBy(player, -10);
            _showSeekEffect(forward: false);
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleControls,
          child: Scaffold(
            backgroundColor: const Color(0xFF0B0B10),
            body: SafeArea(
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFF0B0B10), Color(0xFF1C1C2B)],
                  ),
                ),
                child: Padding(
                  padding: EdgeInsets.all(_framed ? 10 : 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(_framed ? 24 : 0),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onDoubleTapDown: (details) {
                              final player = _player;
                              if (_mode != _PlayerMode.native ||
                                  player == null) {
                                return;
                              }
                              final forward =
                                  details.localPosition.dx >
                                  MediaQuery.sizeOf(context).width / 2;
                              _hideTimer?.cancel();
                              _seekBy(player, forward ? 10 : -10);
                              _showSeekEffect(forward: forward);
                              _scheduleHide();
                            },
                            onDoubleTap: () {},
                            child: _buildPlayerArea(),
                          ),
                        ),
                        Positioned.fill(child: _seekEffectOverlay()),
                        if (_nativeFailed)
                          Positioned(
                            top: 10,
                            left: 12,
                            right: 12,
                            child: _fallbackBanner(context),
                          ),
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: IgnorePointer(
                            ignoring: !_controlsVisible,
                            child: AnimatedOpacity(
                              opacity: _controlsVisible ? 1 : 0,
                              duration: const Duration(milliseconds: 200),
                              child: _topBar(context),
                            ),
                          ),
                        ),
                        Positioned(
                          bottom: 0,
                          left: 0,
                          right: 0,
                          child: IgnorePointer(
                            ignoring: !_controlsVisible,
                            child: AnimatedOpacity(
                              opacity: _controlsVisible ? 1 : 0,
                              duration: const Duration(milliseconds: 200),
                              child: _bottomControls(context),
                            ),
                          ),
                        ),
                        // TV builds surface WebView errors directly, since the
                        // set has no usable debug console.
                        if (kTvMode &&
                            _mode == _PlayerMode.embed &&
                            _diagnostics.isNotEmpty)
                          Positioned(
                            top: 64,
                            left: 12,
                            right: 12,
                            child: IgnorePointer(
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.6),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  [
                                    if (_webViewUa.isNotEmpty)
                                      'webview: ${_webViewUa.replaceAll(RegExp(r'.*AppleWebKit'), '...').split(' ').take(8).join(' ')}',
                                    ..._diagnostics.take(2),
                                  ].join('\n'),
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 10,
                                    height: 1.3,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPlayerArea() {
    switch (_mode) {
      case _PlayerMode.loading:
        return const Center(
          child: CircularProgressIndicator(color: Colors.white),
        );
      case _PlayerMode.native:
        return _videoBody();
      case _PlayerMode.embed:
        final web = _web;
        if (web == null) {
          return const Center(
            child: CircularProgressIndicator(color: Colors.white),
          );
        }
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleControls,
          child: WebViewWidget(controller: web),
        );
    }
  }

  Widget _fallbackBanner(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(PhosphorIcons.info(), size: 16, color: context.appAccent),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _fallbackNotice,
                  style: context.appTextTheme.bodySmall?.copyWith(
                    color: Colors.white,
                  ),
                ),
                // Per-source failures, so a broken source can be reported
                // from the TV itself.
                for (final line in _diagnostics.take(4))
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      line,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.appTextTheme.bodySmall?.copyWith(
                        color: Colors.white54,
                        fontSize: 11,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            onPressed: _retryPlayback,
            tooltip: 'Retry',
            icon: Icon(
              PhosphorIcons.arrowsClockwise(),
              size: 16,
              color: Colors.white70,
            ),
          ),
          IconButton(
            onPressed: () => setState(() => _nativeFailed = false),
            tooltip: 'Dismiss',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            icon: Icon(PhosphorIcons.x(), size: 16, color: Colors.white70),
          ),
        ],
      ),
    );
  }

  Widget _topBar(BuildContext context) {
    final subtitle = widget.media == 'tvplay'
        ? 'Season ${widget.season}, Episode ${widget.episode}'
        : (_nativeLabel.isNotEmpty ? 'Playing via $_nativeLabel' : null);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black.withValues(alpha: 0.55), Colors.transparent],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(6, 6, 12, 32),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.pop(context),
            tooltip: 'Back',
            icon: Icon(
              PhosphorIcons.caretLeft(),
              color: Colors.white,
              size: 26,
            ),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.appTextTheme.titleMedium?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 17,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.appTextTheme.bodySmall?.copyWith(
                      color: Colors.white60,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum _PlayerMode { loading, native, embed }
