import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../edition.dart';
import 'store.dart';

/// Choices that belong to this phone rather than to an account.
@immutable
final class AppSettings {
  const AppSettings({
    this.theme = ThemeMode.system,
    this.textScale = 1,
    this.lessMotion = false,
    this.haptics = true,
    this.welcomed = false,
    this.lively = true,
    this.streetMap = true,
    this.privateAlerts = false,
    this.ringForWork = true,
    this.server = '',
    this.serverName = '',
  });

  /// What was saved on this phone. A new one opens at the pharmacy that the app belongs to, or in
  /// the demo when it belongs to none.
  factory AppSettings.read(Store store, Edition edition) {
    final Edition(:server, :serverName) = edition;
    final fresh = AppSettings(server: server, serverName: serverName);
    final saved = store.read(_key);
    if (saved == null) return fresh;
    try {
      final own = AppSettings.fromJson(asJson(jsonDecode(saved)));
      if (!edition.forStore || own.server.isEmpty) return own;
      // No page of an app from a store leads to another pharmacy. So whoever has the app would stay
      // at the old address for good, when an update was built with a new one.
      return own.copyWith(
        server: own.server == edition.reviewServer ? own.server : server,
        serverName: serverName,
      );
    } on FormatException {
      return fresh;
    }
  }

  factory AppSettings.fromJson(Json j) => AppSettings(
    theme: j.pick('theme', ThemeMode.values, or: ThemeMode.system),
    textScale: j.number('textScale', or: 1),
    lessMotion: j.flag('lessMotion', or: false),
    haptics: j.flag('haptics', or: true),
    welcomed: j.flag('welcomed', or: false),
    privateAlerts: j.flag('privateAlerts', or: false),
    ringForWork: j.flag('ringForWork', or: true),
    server: j.str('server', or: ''),
    serverName: j.str('serverName', or: ''),
  );

  static const _key = 'settings';

  final ThemeMode theme;

  /// Multiplies the phone's own text size.
  final double textScale;

  /// Leave out what slides, bounces or flies. The phone's own setting for that counts as well.
  final bool lessMotion;

  /// Let the phone vibrate a little for taps and results.
  final bool haptics;

  /// The welcome tour has been seen.
  final bool welcomed;

  /// Demo mode: play the other people in the shop. No page offers to change this, and it is not
  /// saved: tests and films switch it off, so that everything holds still.
  final bool lively;

  /// Load street map tiles. Without them a drawn map is used and nothing is downloaded. Like
  /// [lively], only tests and films switch it off.
  final bool streetMap;

  /// Notifications name no medicine and quote no message, because anybody can read them on a lock
  /// screen.
  final bool privateAlerts;

  /// At work the phone rings for what comes in, and stays awake to be seen.
  final bool ringForWork;

  /// Address of the pharmacy's server. Empty means demo mode.
  final String server;

  /// What that pharmacy is called, for before anyone has signed in.
  final String serverName;

  /// Keeps them on this phone, where [AppSettings.read] finds them.
  void save(Store store) => store.write(_key, jsonEncode(toJson()));

  Json toJson() => {
    'theme': theme.name,
    'textScale': textScale,
    'lessMotion': lessMotion,
    'haptics': haptics,
    'welcomed': welcomed,
    'privateAlerts': privateAlerts,
    'ringForWork': ringForWork,
    'server': server,
    'serverName': serverName,
  };

  AppSettings copyWith({
    ThemeMode? theme,
    double? textScale,
    bool? lessMotion,
    bool? haptics,
    bool? welcomed,
    bool? lively,
    bool? streetMap,
    bool? privateAlerts,
    bool? ringForWork,
    String? server,
    String? serverName,
  }) => AppSettings(
    theme: theme ?? this.theme,
    textScale: textScale ?? this.textScale,
    lessMotion: lessMotion ?? this.lessMotion,
    haptics: haptics ?? this.haptics,
    welcomed: welcomed ?? this.welcomed,
    lively: lively ?? this.lively,
    streetMap: streetMap ?? this.streetMap,
    privateAlerts: privateAlerts ?? this.privateAlerts,
    ringForWork: ringForWork ?? this.ringForWork,
    server: server ?? this.server,
    serverName: serverName ?? this.serverName,
  );
}

/// The settings of this phone, see [AppSettings].
final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

/// Changes the settings and saves them right away.
final class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => AppSettings.read(ref.watch(storeProvider), ref.watch(editionProvider));

  void change(AppSettings Function(AppSettings now) edit) {
    state = edit(state);
    state.save(ref.read(storeProvider));
  }
}
