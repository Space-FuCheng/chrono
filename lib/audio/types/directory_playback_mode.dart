import 'package:clock_app/settings/types/setting.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';

enum DirectoryPlaybackMode {
  sequential,
  shuffle,
}

List<SelectSettingOption<DirectoryPlaybackMode>>
    getDirectoryPlaybackModeOptions() {
  return [
    SelectSettingOption(
      (context) =>
          AppLocalizations.of(context)!.directoryPlaybackModeSequential,
      DirectoryPlaybackMode.sequential,
      getDescription: (context) => AppLocalizations.of(context)!
          .directoryPlaybackModeSequentialDescription,
    ),
    SelectSettingOption(
      (context) => AppLocalizations.of(context)!.directoryPlaybackModeShuffle,
      DirectoryPlaybackMode.shuffle,
      getDescription: (context) => AppLocalizations.of(context)!
          .directoryPlaybackModeShuffleDescription,
    ),
  ];
}
