// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'News';

  @override
  String get appSubtitle => 'AI news';

  @override
  String get navToday => 'Today';

  @override
  String get navSources => 'Sources';

  @override
  String get navSaved => 'Saved';

  @override
  String get navMe => 'Settings';

  @override
  String get actionRefresh => 'Refresh';

  @override
  String get actionRetry => 'Retry';

  @override
  String get actionBack => 'Back';

  @override
  String get actionSearch => 'Search';

  @override
  String get actionSettings => 'Settings';

  @override
  String get actionSave => 'Save';

  @override
  String get actionUnsave => 'Unsave';

  @override
  String get actionMarkRead => 'Mark read';

  @override
  String get actionOpenOriginal => 'Open original';

  @override
  String get actionShare => 'Share';

  @override
  String get shareCopied => 'Title and link copied';

  @override
  String get actionLanguage => 'Language';

  @override
  String get actionTheme => 'Theme';

  @override
  String get themeLight => 'Paper';

  @override
  String get themeSepia => 'Sepia';

  @override
  String get themeMist => 'Mist';

  @override
  String get themeDark => 'Ink';

  @override
  String get themeDusk => 'Dusk';

  @override
  String get themePine => 'Pine';

  @override
  String get langZh => '中文';

  @override
  String get langEn => 'English';

  @override
  String get fontSize => 'Body size';

  @override
  String get snapshotRepo => 'Snapshot repo (owner/repo)';

  @override
  String get snapshotHint =>
      'On desktop, overseas feeds are fetched live. On phones, the bundled snapshot is used; set a repo to refresh via jsDelivr.';

  @override
  String get snapshotUrl => 'Custom snapshot URL';

  @override
  String get sourcesManage => 'Manage sources';

  @override
  String get sourcesEnabled => 'Enabled';

  @override
  String get emptyToday => 'Nothing yet. Pull to refresh.';

  @override
  String get emptyFilter =>
      'Nothing from this source. Pick another, or pull to refresh.';

  @override
  String get feedAll => 'All sources';

  @override
  String get feedDomestic => 'China';

  @override
  String get feedWorld => 'World';

  @override
  String get regionDomestic => 'China';

  @override
  String get regionWorld => 'World';

  @override
  String feedCount(int n) {
    return '$n stories';
  }

  @override
  String get emptySaved => 'Saved stories will land here.';

  @override
  String get emptySearch => 'No titles or summaries matched.';

  @override
  String get emptyArticle =>
      'Pick a story on the left. You\'ll see the excerpt until you fetch the full article.';

  @override
  String get emptySource => 'This source has no items right now.';

  @override
  String get errorPartial => 'Some sources failed. Cached items are shown.';

  @override
  String get errorNetwork =>
      'Network unreachable. Showing local cache when possible.';

  @override
  String get errorSnapshot =>
      'Snapshot URL was rejected or failed. Using the local cache.';

  @override
  String get errorTranslate => 'Translation failed. Try again in a moment.';

  @override
  String get errorBody =>
      'Could not fetch the article body. The original site is still available.';

  @override
  String get refreshing => 'Updating…';

  @override
  String lastUpdated(String time) {
    return 'Updated $time';
  }

  @override
  String get unreadDot => 'Unread';

  @override
  String get searchHint => 'Search titles, summaries, and bodies';

  @override
  String get categoryLabs => 'Labs';

  @override
  String get categoryChina => 'China press';

  @override
  String get categoryPapers => 'Papers';

  @override
  String get categoryIndustry => 'Industry';

  @override
  String get categoryGlobal => 'World';

  @override
  String get sourceFailed => 'Failed';

  @override
  String get sourceOk => 'OK';

  @override
  String get aboutBody =>
      'A daily brief of AI news. Domestic stories update on the device, and overseas news stays current. Open a story for the summary, then read the full text or a translation when you want it.';

  @override
  String get settingsAdvanced => 'Advanced';

  @override
  String get closeToTray => 'Keep running in the tray when the window closes';

  @override
  String get trayShow => 'Show window';

  @override
  String get trayExit => 'Quit';

  @override
  String get settingsSaved => 'Saved';

  @override
  String get settingsInvalid =>
      'That address does not look valid, so it was not saved.';

  @override
  String get aboutTitle => 'About';

  @override
  String get authorQq => 'Author QQ';

  @override
  String get qqCopied => 'QQ number copied';

  @override
  String get cancel => 'Cancel';

  @override
  String get done => 'Done';

  @override
  String get openInBrowser => 'Open in browser';

  @override
  String get noExcerpt => 'No excerpt. Open the original article.';

  @override
  String get briefTitle => 'Today\'s brief';

  @override
  String get boardsTitle => 'Hot lists';

  @override
  String get bySource => 'By source';

  @override
  String get sourcesReorderHint => 'Hold and drag to reorder';

  @override
  String get checkSources => 'Check sources';

  @override
  String checkingSources(int done, int total) {
    return 'Checking $done/$total';
  }

  @override
  String sourcesDeactivated(int n) {
    return 'Turned off $n sources that failed';
  }

  @override
  String get sourcesAllReachable => 'Every source opened';

  @override
  String get sourcesCheckOutage =>
      'Network is down. No sources were turned off';

  @override
  String get sourcesCheckBusy =>
      'An update is running. Try the check again in a moment';

  @override
  String get sourcesCheckFailed => 'The check did not finish';

  @override
  String get sourcesCheckNone => 'No sources are turned on';

  @override
  String sourcesCheckUnchecked(int n) {
    return '$n sources could not be checked, so they stayed on';
  }

  @override
  String get markAllRead => 'Mark all read';

  @override
  String get newBadge => 'New';

  @override
  String get readingBody => 'Loading article…';

  @override
  String get fetchFullText => 'Fetch full text';

  @override
  String get refetchFullText => 'Fetch again';

  @override
  String get showSummary => 'Summary';

  @override
  String get showFullText => 'Show full text';

  @override
  String get translateArticle => 'Translate';

  @override
  String get translatingArticle => 'Translating…';

  @override
  String get copyArticle => 'Copy';

  @override
  String get articleCopied => 'Title and article copied';

  @override
  String get copyTranslation => 'Copy translation';

  @override
  String get copyOriginalText => 'Copy original';

  @override
  String get copyBilingual => 'Copy bilingual';

  @override
  String get copyArticleShot => 'Copy article image';

  @override
  String get articleShotCopied => 'Article image copied';

  @override
  String get articleShotFailed => 'Couldn\'t copy the article image';

  @override
  String get exportArticle => 'Export';

  @override
  String get exportingArticle => 'Exporting…';

  @override
  String get exportMarkdown => 'Markdown';

  @override
  String get exportHtml => 'HTML';

  @override
  String get exportDocx => 'Word';

  @override
  String get exportPdf => 'PDF';

  @override
  String get exportSaved => 'Document saved';

  @override
  String get exportFailed => 'Couldn\'t export the document';

  @override
  String get exportEmpty => 'Nothing to export';

  @override
  String get ttsVoicesZh => 'Chinese voices';

  @override
  String get ttsVoicesEn => 'English voices';

  @override
  String get listenArticle => 'Listen';

  @override
  String get stopListening => 'Stop';

  @override
  String get pauseSpeech => 'Pause';

  @override
  String get resumeSpeech => 'Resume';

  @override
  String get speechVolume => 'Volume';

  @override
  String get preparingSpeech => 'Generating...';

  @override
  String ttsChunkLabel(int current, int total) {
    return '$current/$total';
  }

  @override
  String ttsChunkRemaining(String time) {
    return '$time left in this segment';
  }

  @override
  String ttsPreparingChunk(int current, int total) {
    return 'Preparing $current/$total…';
  }

  @override
  String get listenFailed =>
      'Couldn\'t read this aloud. Check the network or proxy.';

  @override
  String get downloadSpeech => 'Download audio';

  @override
  String downloadingSpeech(int done, int total) {
    return 'Synthesizing $done/$total…';
  }

  @override
  String get audioSaved => 'Audio saved';

  @override
  String get audioSaveFailed =>
      'Couldn\'t save the audio. Check the network or proxy.';

  @override
  String get nothingToListen => 'Nothing to read aloud.';

  @override
  String get translationCopied => 'Translation copied';

  @override
  String get originalCopied => 'Original copied';

  @override
  String get bilingualCopied => 'Bilingual copy copied';

  @override
  String get originalBody => 'Original';

  @override
  String get bodyUnavailable =>
      'Couldn\'t load the article. Summary below — or open the original.';

  @override
  String get bodyFetchFailed =>
      'Couldn\'t fetch the full article. The original site is still available.';

  @override
  String get bodyExcerptOnly =>
      'Only the summary is available, not the full article. Open the original if you need more.';

  @override
  String get imageLoadFailed => 'Image couldn\'t load';

  @override
  String get copyImage => 'Copy image';

  @override
  String get imageCopied => 'Image copied';

  @override
  String get imageCopyFailed => 'Couldn\'t copy the image';

  @override
  String relatedSources(int n) {
    return '$n sources';
  }

  @override
  String unreadCount(int n) {
    return '$n unread';
  }

  @override
  String get sourceFragile => 'Fragile';

  @override
  String get settingsSectionAppearance => 'Appearance';

  @override
  String get settingsSectionNetwork => 'Network';

  @override
  String get useSystemProxy => 'Use system proxy';

  @override
  String get proxyUrl => 'HTTP proxy';

  @override
  String get proxyHint =>
      'This app does not pick up Windows system proxy by default, which often breaks overseas RSS. Enable to read env vars and Windows proxy, or set Clash/V2Ray HTTP port such as 127.0.0.1:7890. SOCKS is not supported.';

  @override
  String get settingsSectionData => 'Data';

  @override
  String get settingsSectionSources => 'Sources';

  @override
  String get settingsSectionTranslate => 'Chinese translation';

  @override
  String get autoTranslate =>
      'Translate overseas titles and excerpts into Chinese';

  @override
  String get showOriginal => 'Also show the English original';

  @override
  String get translationHint =>
      'Translation follows the list from top to bottom and falls through when one fails.';

  @override
  String get translateOrderHint =>
      'Drag the free translators to reorder them. A service with a key and the switch on joins the same order. Each service can store several keys. An OpenAI-compatible service can also list several models, tried in the order you enter them.';

  @override
  String get translateAdd => 'Add a translation service';

  @override
  String get translateApply => 'Apply';

  @override
  String get translateEdit => 'Edit';

  @override
  String get translateDelete => 'Remove';

  @override
  String get translateFree => 'Free';

  @override
  String get translateInactive => 'No key yet, so this service is skipped';

  @override
  String get translateReady => 'Ready';

  @override
  String get translateName => 'Name';

  @override
  String get translateKeys => 'keys';

  @override
  String get translateApiKey => 'API Key';

  @override
  String get translateApiKeyHint =>
      'Add several API keys. Translation and the test try them from top to bottom.';

  @override
  String get translateAddApiKey => 'Add API Key';

  @override
  String get translateTestTranslation => 'Test translation';

  @override
  String get translateSecretHint =>
      'The developer secret. Leave it empty when you only use API keys.';

  @override
  String get translateMonthlyFree => 'Monthly free characters';

  @override
  String get translateMonthlyFreeHint =>
      'After this many source characters, this service is skipped for the rest of the month so a used-up free allowance does not keep billing. Leave it empty for no local cap. Counting starts from successful translations on this device and does not include usage already shown in the vendor console. Baidu personal and Alibaba general are usually 1,000,000; DeepL Free is 500,000. Raise the number if you bought a package.';

  @override
  String get translateQuotaResume => 'Resume';

  @override
  String get translateYoudaoKey => 'App secret';

  @override
  String get translateYoudaoHint =>
      'Youdao uses an app ID and an app secret. There is no separate API key. Put the console app ID above and the app secret here.';

  @override
  String get translateModels => 'Models';

  @override
  String get translateAddKey => 'Add a key';

  @override
  String get translateAddModel => 'Add a model';

  @override
  String get translateFetchModels => 'Fetch models';

  @override
  String get translateTestConnection => 'Test connection';

  @override
  String get translateModelSearch => 'Search or type a model id';

  @override
  String get translateModelSelected => 'Selected models, tried in this order';

  @override
  String translateModelsFetched(int count) {
    return 'Fetched $count models';
  }

  @override
  String get translateTestOk => 'Connection works';

  @override
  String get translateNeedBase => 'Enter the base URL first';

  @override
  String get translateNeedKey => 'Enter a key first';

  @override
  String get translateNeedAppId => 'Enter the App ID first';

  @override
  String get translateNeedModel => 'Add a model first';

  @override
  String get translateNoMatch => 'No matching models';

  @override
  String get translateCatalog => 'Models on this service';

  @override
  String get translateCatalogHint =>
      'Fetch models, then search and tick them here. Ticked models appear on the left.';

  @override
  String get translateAppId => 'App ID';

  @override
  String get translationApiKey => 'API key (optional)';

  @override
  String get translationBaseUrl => 'API base URL';

  @override
  String get translationModel => 'Model';

  @override
  String get translating => 'Translating overseas stories into Chinese…';

  @override
  String get relativeJustNow => 'Just now';

  @override
  String relativeMinutes(int n) {
    return '$n min ago';
  }

  @override
  String relativeHours(int n) {
    return '$n hr ago';
  }

  @override
  String relativeDays(int n) {
    return '$n days ago';
  }

  @override
  String currentVersion(String version) {
    return 'Version $version';
  }

  @override
  String get checkForUpdate => 'Check for updates';

  @override
  String get checkingForUpdate => 'Checking for updates';

  @override
  String get upToDate => 'You are up to date';

  @override
  String updateAvailable(String version) {
    return 'New version $version';
  }

  @override
  String get updateLater => 'Later';

  @override
  String get updateDownload => 'Download and open installer';

  @override
  String get updateDownloading => 'Downloading the installer';

  @override
  String get updateOpened =>
      'The installer is open. Finish it in that window. Windows will ask for administrator approval. Nothing is installed automatically.';

  @override
  String get updatePromptBody =>
      'When the download finishes, News closes and the installer window opens. You confirm the installation there.';

  @override
  String get updateNoInstaller => 'This version has no Windows installer.';

  @override
  String get updateCheckFailed =>
      'Could not read the latest version. The app tries a GitHub mirror when the system proxy is unreachable, and the mirror did not answer either.';

  @override
  String get updateDownloadFailed =>
      'The installer did not finish downloading.';

  @override
  String get updateBadPackage => 'The downloaded file is not an installer.';

  @override
  String get loadEarlier => 'Earlier stories';

  @override
  String get loadingEarlier => 'Loading earlier stories…';

  @override
  String get noEarlier => 'No earlier stories';
}
