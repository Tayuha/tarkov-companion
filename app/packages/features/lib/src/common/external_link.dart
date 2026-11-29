import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_tokens.dart';

/// Opens [url] in the user's default browser.
///
/// The production seam for [ExternalLink]. It uses
/// [LaunchMode.externalApplication] so Linux hands the URL to `xdg-open`
/// instead of trying to render it inside the Flutter surface. Tests replace it
/// with a fake that records the [Uri] and returns a chosen result.
typedef ExternalUrlLauncher = Future<bool> Function(Uri url);

/// The production launcher: the system browser, never an in-app web view.
Future<bool> launchExternalUrlInBrowser(Uri url) {
  return launchUrl(url, mode: LaunchMode.externalApplication);
}

/// Whether [value] is an absolute `http` or `https` URL worth launching.
///
/// Other schemes (`file:`, `javascript:`, `mailto:`, …) are rejected before the
/// platform is asked, so a malformed upstream value cannot escape the app.
bool isSupportedExternalUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null) {
    return false;
  }
  if (uri.scheme != 'http' && uri.scheme != 'https') {
    return false;
  }
  return uri.host.isNotEmpty;
}

/// An underlined, keyboard-focusable link that opens a URL in the browser.
///
/// The link uses the info colour at rest and the accent colour while hovered
/// or focused, and draws the shared focus ring when it owns keyboard focus.
/// Enter and Space activate it. [launcher] is injectable so tests can assert
/// the exact [Uri] without touching a platform channel.
///
/// A rejected scheme or a failed platform launch never blocks the screen: the
/// widget keeps its layout and renders a small inline error below the label
/// (also exposed as a live-region announcement). The error clears on the next
/// successful launch attempt. The label is capped at [maxLines] so a long URL
/// ellipsizes instead of overflowing its row.
class ExternalLink extends StatefulWidget {
  const ExternalLink({
    super.key,
    required this.url,
    required this.label,
    this.launcher = launchExternalUrlInBrowser,
    this.errorKey,
    this.maxLines = 2,
  });

  /// The URL written by upstream. It is validated before any launch.
  final String url;

  /// The visible link text. Normally the URL itself.
  final String label;

  /// The launcher seam. Defaults to [launchExternalUrlInBrowser].
  final ExternalUrlLauncher launcher;

  /// Key placed on the inline failure text, if the caller wants to find it.
  final Key? errorKey;

  /// Maximum lines before the label ellipsizes.
  final int maxLines;

  @override
  State<ExternalLink> createState() => _ExternalLinkState();
}

class _ExternalLinkState extends State<ExternalLink> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'ExternalLink');

  bool _hovered = false;
  bool _focused = false;
  bool _launching = false;
  String? _error;

  static const String _invalidMessage =
      'Only http and https links can be opened.';
  static const String _failureMessage =
      "Couldn't open this link in your browser.";

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _launch() async {
    if (_launching) {
      return;
    }
    final raw = widget.url.trim();
    if (!isSupportedExternalUrl(raw)) {
      setState(() => _error = _invalidMessage);
      return;
    }
    setState(() {
      _launching = true;
      _error = null;
    });
    var opened = false;
    try {
      opened = await widget.launcher(Uri.parse(raw));
    } on Object {
      opened = false;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _launching = false;
      _error = opened ? null : _failureMessage;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final active = _hovered || _focused;
    final color = active ? tokens.accent : tokens.info;
    final style = tokens.bodyStyle.copyWith(
      color: color,
      decoration: TextDecoration.underline,
      decorationColor: color,
    );
    final error = _error;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FocusableActionDetector(
          focusNode: _focusNode,
          onShowFocusHighlight: (value) {
            if (value != _focused) {
              setState(() => _focused = value);
            }
          },
          shortcuts: const <ShortcutActivator, Intent>{
            SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
            SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          },
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                _launch();
                return null;
              },
            ),
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) {
              if (!_hovered) {
                setState(() => _hovered = true);
              }
            },
            onExit: (_) {
              if (_hovered) {
                setState(() => _hovered = false);
              }
            },
            child: Semantics(
              container: true,
              link: true,
              label: widget.label,
              onTap: _launch,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _launch,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 90),
                  padding: EdgeInsets.symmetric(
                    horizontal: tokens.spaceXs / 2,
                    vertical: tokens.spaceXs / 2,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: _focused
                          ? tokens.focusRing
                          : tokens.focusRing.withValues(alpha: 0),
                      width: tokens.focusRingWidth,
                    ),
                    borderRadius: BorderRadius.circular(tokens.radiusSm),
                  ),
                  child: Text(
                    widget.label,
                    maxLines: widget.maxLines,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
              ),
            ),
          ),
        ),
        if (error != null) ...[
          SizedBox(height: tokens.spaceXs),
          Semantics(
            liveRegion: true,
            child: Text(
              error,
              key: widget.errorKey,
              style: tokens.bodyStyle.copyWith(color: tokens.danger),
            ),
          ),
        ],
      ],
    );
  }
}
