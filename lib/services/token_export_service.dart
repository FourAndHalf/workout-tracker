import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/models/milestone_token.dart';
import 'token_card_renderer.dart';

/// Outcome of exporting and optionally launching the platform share sheet for
/// a milestone token card.
class TokenShareResult {
  final File file;
  final Uint8List pngBytes;
  final bool openedShareSheet;

  const TokenShareResult({
    required this.file,
    required this.pngBytes,
    required this.openedShareSheet,
  });
}

/// Renders and exports/shares earned Calibrated Foundry Plate milestone cards.
abstract class TokenExportService {
  Future<File> exportPng(
    EarnedMilestoneToken token, {
    String? athleteName,
    Brightness brightness = Brightness.dark,
  });

  Future<TokenShareResult> shareToken(
    EarnedMilestoneToken token, {
    String? athleteName,
    Brightness brightness = Brightness.dark,
  });
}

/// Default [TokenExportService] backed by [TokenCardRenderer] and the
/// platform share `MethodChannel`.
class PlatformTokenExportService implements TokenExportService {
  static const MethodChannel _defaultChannel = MethodChannel(
    'com.fourandhalf.fitness_tracker/share',
  );

  final TokenCardRenderer _renderer;
  final Future<Directory> Function() _directoryProvider;
  final Future<bool> Function(File file, String title, String text)
  _platformSharer;

  PlatformTokenExportService({
    TokenCardRenderer? renderer,
    Future<Directory> Function()? directoryProvider,
    Future<bool> Function(File file, String title, String text)? platformSharer,
  }) : _renderer = renderer ?? const TokenCardRenderer(),
       _directoryProvider = directoryProvider ?? _defaultDirectoryProvider,
       _platformSharer = platformSharer ?? _defaultPlatformSharer;

  static Future<Directory> _defaultDirectoryProvider() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory(p.join(docs.path, 'milestone_exports'));
  }

  static Future<bool> _defaultPlatformSharer(
    File file,
    String title,
    String text,
  ) async {
    try {
      final result = await _defaultChannel.invokeMethod<bool>('shareImage', {
        'path': file.path,
        'title': title,
        'text': text,
      });
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static String fileNameFor(EarnedMilestoneToken token) =>
      'foundry_token_${token.spec.milestoneCount}_workouts.png';

  @override
  Future<File> exportPng(
    EarnedMilestoneToken token, {
    String? athleteName,
    Brightness brightness = Brightness.dark,
  }) async {
    final written = await _renderAndWrite(
      token,
      athleteName: athleteName,
      brightness: brightness,
    );
    return written.file;
  }

  @override
  Future<TokenShareResult> shareToken(
    EarnedMilestoneToken token, {
    String? athleteName,
    Brightness brightness = Brightness.dark,
  }) async {
    final written = await _renderAndWrite(
      token,
      athleteName: athleteName,
      brightness: brightness,
    );

    final count = token.spec.milestoneCount;
    final title = token.spec.title;
    final text =
        '$title · $count ${count == 1 ? 'workout' : 'workouts'} logged';

    var openedShareSheet = false;
    try {
      openedShareSheet = await _platformSharer(written.file, title, text);
    } on MissingPluginException {
      openedShareSheet = false;
    } on PlatformException {
      openedShareSheet = false;
    }

    return TokenShareResult(
      file: written.file,
      pngBytes: written.pngBytes,
      openedShareSheet: openedShareSheet,
    );
  }

  Future<({File file, Uint8List pngBytes})> _renderAndWrite(
    EarnedMilestoneToken token, {
    String? athleteName,
    required Brightness brightness,
  }) async {
    final pngBytes = await _renderer.renderPng(
      token,
      athleteName: athleteName,
      brightness: brightness,
    );
    final directory = await _directoryProvider();
    await directory.create(recursive: true);
    final file = File(p.join(directory.path, fileNameFor(token)));
    await file.writeAsBytes(pngBytes, flush: true);
    return (file: file, pngBytes: pngBytes);
  }
}

final tokenExportServiceProvider = Provider<TokenExportService>(
  (ref) => PlatformTokenExportService(),
);
