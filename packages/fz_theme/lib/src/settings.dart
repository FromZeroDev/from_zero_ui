import 'dart:io';

import 'package:bitsdojo_window/bitsdojo_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_font_icons/flutter_font_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fz_app_update/fz_app_update.dart';
import 'package:fz_combo/fz_combo.dart';
import 'package:fz_localizations/fz_localizations.dart';
import 'package:fz_scaffold/fz_scaffold.dart';
import 'package:fz_theme/src/storage.dart';
import 'package:fz_tooltip/fz_tooltip.dart';
import 'package:fz_ui_utility/fz_ui_utility.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';

bool alreadyInitedHive = false;
Future<void> initHive([String? subdir]) async {
  // resolveHivePath talks to path_provider over a platform channel.
  WidgetsFlutterBinding.ensureInitialized();
  if (!alreadyInitedHive) {
    final String? path = await resolveHivePath(subdir);
    alreadyInitedHive = true;
    if (path == null) {
      await Hive.initFlutter(subdir);
    } else {
      Hive.init(path);
      hiveHomePath = path;
    }
  }
  if (kIsWeb) {
    await Hive.openBox<dynamic>("settings");
  } else {
    File file = File('update_temp_args.txt');
    if (file.existsSync()) {
      final lines = file.readAsLinesSync();
      file.delete();
      runApp(const LoadingApp());
      doWhenWindowReady(() {
        appWindow.title = "Finishing Update...";
        const initialSize = Size(512, 112);
        appWindow.minSize = initialSize;
        appWindow.size = initialSize;
        appWindow.alignment = Alignment.center;
        appWindow.show();
      });
      await UpdateFromZero.finishUpdate(
        lines[0].replaceAll('%20', ' '),
        lines[1].replaceAll('%20', ' '),
      );
    } else {
      await Hive.openBox<dynamic>("settings");
    }
  }
}

class ThemeParametersFromZero extends ChangeNotifier {
  ThemeData get lightTheme => themes[selectedTheme] == null || themes[selectedTheme]!.brightness != Brightness.light
      ? defaultLightTheme
      : themes[selectedTheme]!;
  ThemeData get darkTheme => themes[selectedTheme] == null || themes[selectedTheme]!.brightness != Brightness.dark
      ? defaultDarkTheme
      : themes[selectedTheme]!;
  ThemeMode get themeMode => themes[selectedTheme] == null
      ? ThemeMode.system
      : themes[selectedTheme]!.brightness == Brightness.light
      ? ThemeMode.light
      : ThemeMode.dark;

  ThemeData get defaultLightTheme => ThemeData();
  ThemeData get defaultDarkTheme => ThemeData.dark();

  /// override for custom choices
  List<Widget> get themeIcons => [
    const Icon(MaterialCommunityIcons.theme_light_dark),
    const Icon(Icons.wb_sunny),
    const Icon(MaterialCommunityIcons.weather_night),
  ];
  List<String> Function(BuildContext context) get themeNames =>
      (context) => [
        FromZeroLocalizations.of(context).translate("default_theme"),
        FromZeroLocalizations.of(context).translate("light_theme"),
        FromZeroLocalizations.of(context).translate("dark_theme"),
      ];
  List<ThemeData?> get themes => [null, defaultLightTheme, defaultDarkTheme];

  int get selectedTheme => Hive.box<dynamic>("settings").get("theme", defaultValue: 0);
  set selectedTheme(int value) {
    Hive.box<dynamic>("settings").put("theme", value);
    notifyListeners();
  }

  Locale? get appLocale => supportedLocales[selectedLocale];

  List<Locale?> get supportedLocales => [
    null,
    const Locale('en'),
    const Locale('es'),
  ];
  List<String> Function(BuildContext context) get supportedLocaleTitles =>
      (context) => [
        FromZeroLocalizations.of(context).translate("language_default"),
        "English",
        "Español",
      ];
  List<Widget> get supportedLocaleIcons => supportedLocales
      .map(
        (e) => e == null
            ? const Icon(
                Icons.settings,
              )
            : TextIcon(e.languageCode),
      )
      .toList();

  int get selectedLocale => Hive.box<dynamic>("settings").get("locale", defaultValue: 0);
  set selectedLocale(int value) {
    Hive.box<dynamic>("settings").put("locale", value);
    notifyListeners();
  }

  //TODO: 2 ??? implement UI scale
}

class ThemeSwitcher extends StatelessWidget {
  final ThemeParametersFromZero themeParameters;

  const ThemeSwitcher(this.themeParameters, {super.key});

  @override
  Widget build(BuildContext context) {
    return ComboFromZero<int>(
      title: FromZeroLocalizations.of(context).translate("theme"),
      value: themeParameters.selectedTheme,
      showSearchBox: false,
      clearable: false,
      popupRowHeight: 48,
      possibleValues: List.generate(themeParameters.themes.length, (index) => index),
      onSelected: (int? value) {
        if (value != null && value != themeParameters.selectedTheme) {
          themeParameters.selectedTheme = value;
        }
        return true;
      },
      buttonChildBuilder:
          (
            context, {
            required title,
            required hint,
            required value,
            required enabled,
            required clearable,
            showDropdownIcon = false,
          }) {
            return IconTheme(
              data: Theme.of(context).iconTheme,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const SizedBox(
                      width: 6,
                    ),
                    themeParameters.themeIcons[themeParameters.selectedTheme],
                    const SizedBox(
                      width: 12,
                    ),
                    Expanded(
                      child: MaterialKeyValuePair(
                        title: title,
                        value: themeParameters.themeNames(context)[themeParameters.selectedTheme],
                        valueStyle: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    const SizedBox(
                      width: 4,
                    ),
                    // Icon(Icons.arrow_drop_down, color: Theme.of(context).textTheme.bodyLarge!.color,),
                    // const SizedBox(width: 4,),
                  ],
                ),
              ),
            );
          },
      popupWidgetBuilder: (value) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const SizedBox(
              width: 4,
            ),
            themeParameters.themeIcons[value],
            const SizedBox(
              width: 12,
            ),
            Expanded(
              child: Text(
                themeParameters.themeNames(context)[value],
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        );
      },
    );
  }
}

class UiScalePicker extends ConsumerStatefulWidget {
  const UiScalePicker({
    super.key,
  });

  @override
  ConsumerState<UiScalePicker> createState() => _UiScalePickerState();
}

class _UiScalePickerState extends ConsumerState<UiScalePicker> {
  double? value;

  @override
  void initState() {
    super.initState();
    value = Hive.box<dynamic>('settings').get('ui_scale');
  }

  @override
  Widget build(BuildContext context) {
    // ignore: deprecated_member_use // this is fucking retarded, if they ever remove this maybe we have to do textScaler.scale(kDefFontSize); and get an approximated factor from there??
    final defaultValue = MediaQuery.textScalerOf(context).textScaleFactor.clamp(1.0, 1.5);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Transform.translate(
            offset: const Offset(0, 8),
            child: Text(
              'Zoom',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ),
        Row(
          children: [
            SizedBox(
              width: 140,
              child: CheckboxListTile(
                value: value == null,
                dense: true,
                contentPadding: const EdgeInsets.only(left: 8, right: 8),
                controlAffinity: ListTileControlAffinity.leading,
                title: Transform.translate(
                  offset: const Offset(-8, 0),
                  child: Text(
                    'Por Defecto',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                onChanged: (value) {
                  setState(() {
                    this.value = (value ?? false) ? null : defaultValue;
                    commitValue();
                  });
                },
              ),
            ),
            Expanded(
              child: TooltipFromZero(
                waitDuration: value == null ? Duration.zero : const Duration(seconds: 1),
                message: value == null
                    ? 'Zoom por defecto del sistema operativo: ${NumberFormat('0.00').format(defaultValue)}\nPara cambiar el zoom manualmente desmarque "Por Defecto"'
                    : null, // 'Zoom: ${NumberFormat('0.00').format(value)}',
                child: Stack(
                  children: [
                    Positioned.fill(
                      left: 6,
                      right: 6,
                      child: Center(
                        child: Container(
                          width: double.infinity,
                          height: 8,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            color: Theme.of(context).dividerColor,
                          ),
                        ),
                      ),
                    ),
                    Slider(
                      // ignore: deprecated_member_use // this is fucking retarded, if they ever remove this maybe we have to do textScaler.scale(kDefFontSize); and get an approximated factor from there??
                      value: value ?? MediaQuery.textScaleFactorOf(context).clamp(1, 1.5),
                      min: 1,
                      max: 1.5,
                      divisions: 10,
                      label: value == null ? null : 'Zoom: ${NumberFormat('0.00').format(value)}',
                      onChanged: value == null
                          ? null
                          : (value) {
                              setState(() {
                                this.value = value;
                              });
                            },
                      onChangeEnd: (value) {
                        commitValue();
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(
              width: 12,
            ),
          ],
        ),
      ],
    );
  }

  void commitValue() {
    Hive.box<dynamic>('settings').put('ui_scale', value);
    ref.read(fromZeroScreenProvider).scale = value;
  }
}

class LocaleSwitcher extends StatelessWidget {
  final ThemeParametersFromZero themeParameters;

  const LocaleSwitcher(this.themeParameters, {super.key});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton(
      itemBuilder: (context) => List.generate(
        themeParameters.supportedLocales.length,
        (index) => PopupMenuItem(
          value: index,
          child: ListTile(
            title: Text(themeParameters.supportedLocaleTitles(context)[index]),
            leading: themeParameters.supportedLocaleIcons[index],
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ),
      initialValue: themeParameters.selectedLocale,
      onSelected: (int value) =>
          value != themeParameters.selectedLocale ? themeParameters.selectedLocale = value : null,
      child: ListTile(
        title: Text(FromZeroLocalizations.of(context).translate("language")),
        subtitle: Text(themeParameters.supportedLocaleTitles(context)[themeParameters.selectedLocale]),
        leading: themeParameters.supportedLocaleIcons[themeParameters.selectedLocale],
        trailing: const Icon(Icons.arrow_drop_down),
      ),
    );
  }
}

class LoadingApp extends StatelessWidget {
  const LoadingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: "Finishing Update...",
      builder: (context, child) {
        return Container(
          color: Colors.white,
          alignment: Alignment.center,
          //                child: Row(
          //                  mainAxisAlignment: MainAxisAlignment.center,
          //                  children: [
          //                    CircularProgressIndicator(
          //                      valueColor: ColorTween(begin: Theme.of(context).primaryColor, end: Theme.of(context).primaryColor).animate(kAlwaysDismissedAnimation),
          //                    ),
          //                    SizedBox(width: 16,),
          //                    Text(
          //                      "Procesando...",
          //                      style: Theme.of(context).textTheme.titleLarge,
          //                    ),
          //                  ],
          //                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LinearProgressIndicator(
                valueColor:
                    ColorTween(
                          begin: Theme.of(context).primaryColor,
                          end: Theme.of(context).primaryColor,
                        ).animate(kAlwaysDismissedAnimation)
                        as Animation<Color>,
              ),
              Expanded(
                child: Text(
                  "Finishing Update...",
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        );
      },
      debugShowCheckedModeBanner: false,
    );
  }
}
