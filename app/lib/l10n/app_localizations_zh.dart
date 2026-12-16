// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => '新闻';

  @override
  String get appSubtitle => 'AI 新闻';

  @override
  String get navToday => '今日';

  @override
  String get navSources => '来源';

  @override
  String get navSaved => '收藏';

  @override
  String get navMe => '设置';

  @override
  String get actionRefresh => '刷新';

  @override
  String get actionRetry => '重试';

  @override
  String get actionBack => '返回';

  @override
  String get actionSearch => '搜索';

  @override
  String get actionSettings => '设置';

  @override
  String get actionSave => '收藏';

  @override
  String get actionUnsave => '取消收藏';

  @override
  String get actionMarkRead => '标为已读';

  @override
  String get actionOpenOriginal => '打开原文';

  @override
  String get actionShare => '分享';

  @override
  String get shareCopied => '标题和链接已复制';

  @override
  String get actionLanguage => '语言';

  @override
  String get actionTheme => '主题';

  @override
  String get themeLight => '宣纸';

  @override
  String get themeSepia => '暖纸';

  @override
  String get themeMist => '雾灰';

  @override
  String get themeDark => '夜墨';

  @override
  String get themeDusk => '暮蓝';

  @override
  String get themePine => '松绿';

  @override
  String get langZh => '中文';

  @override
  String get langEn => 'English';

  @override
  String get fontSize => '正文字号';

  @override
  String get snapshotRepo => '快照仓库（owner/repo）';

  @override
  String get snapshotHint => '电脑会尽量直连海外源。手机使用内置快照；填仓库后可通过 jsDelivr 自动更新。';

  @override
  String get snapshotUrl => '自定义快照 URL';

  @override
  String get sourcesManage => '管理来源';

  @override
  String get sourcesEnabled => '已开启';

  @override
  String get emptyToday => '还没有条目。下拉刷新试试。';

  @override
  String get emptyFilter => '这个源暂时没有内容。换一个源或下拉刷新。';

  @override
  String get feedAll => '全部源';

  @override
  String get feedDomestic => '国内';

  @override
  String get feedWorld => '国际';

  @override
  String get regionDomestic => '国内新闻';

  @override
  String get regionWorld => '国际新闻';

  @override
  String feedCount(int n) {
    return '$n 篇';
  }

  @override
  String get emptySaved => '收藏的文章会出现在这里。';

  @override
  String get emptySearch => '没有匹配的标题或摘要。';

  @override
  String get emptyArticle => '从左侧选一篇。默认只显示摘要，需要时再获取全文。';

  @override
  String get emptySource => '这个源暂时没有内容。';

  @override
  String get errorPartial => '部分来源未能更新，已显示缓存。';

  @override
  String get errorNetwork => '网络不可达。已尽量使用本地缓存。';

  @override
  String get errorSnapshot => '快照地址无效或下载失败，已使用本地缓存。';

  @override
  String get errorTranslate => '翻译暂时失败，可稍后重试。';

  @override
  String get errorBody => '正文抓取失败，仍可打开原文。';

  @override
  String get refreshing => '正在更新…';

  @override
  String lastUpdated(String time) {
    return '更新于 $time';
  }

  @override
  String get unreadDot => '未读';

  @override
  String get searchHint => '搜索标题、摘要、正文';

  @override
  String get categoryLabs => '实验室';

  @override
  String get categoryChina => '国内媒体';

  @override
  String get categoryPapers => '论文';

  @override
  String get categoryIndustry => '产业';

  @override
  String get categoryGlobal => '国际';

  @override
  String get sourceFailed => '失败';

  @override
  String get sourceOk => '正常';

  @override
  String get aboutBody =>
      '每天把分散的 AI 资讯收成一份今日报。国内新闻直接更新，海外新闻自动跟上。点开先看摘要，需要时再读全文或翻译。';

  @override
  String get settingsAdvanced => '高级';

  @override
  String get closeToTray => '关闭窗口时留在托盘';

  @override
  String get trayShow => '显示窗口';

  @override
  String get trayExit => '退出';

  @override
  String get settingsSaved => '已保存';

  @override
  String get settingsInvalid => '这个地址看起来不正确，没有保存。';

  @override
  String get aboutTitle => '关于';

  @override
  String get authorQq => '作者 QQ';

  @override
  String get qqCopied => 'QQ 号码已复制';

  @override
  String get cancel => '取消';

  @override
  String get done => '完成';

  @override
  String get openInBrowser => '用浏览器打开';

  @override
  String get noExcerpt => '这篇没有摘要，请打开原文阅读。';

  @override
  String get briefTitle => '今日要点';

  @override
  String get boardsTitle => '热榜';

  @override
  String get bySource => '按来源';

  @override
  String get sourcesReorderHint => '长按拖动调整顺序';

  @override
  String get checkSources => '检测订阅源';

  @override
  String checkingSources(int done, int total) {
    return '正在检测 $done/$total';
  }

  @override
  String sourcesDeactivated(int n) {
    return '已关闭 $n 个打不开的订阅源';
  }

  @override
  String get sourcesAllReachable => '订阅源都可以打开';

  @override
  String get sourcesCheckOutage => '网络不通，没有关闭订阅源';

  @override
  String get sourcesCheckBusy => '正在更新，请稍后再检测';

  @override
  String get sourcesCheckFailed => '检测没有完成';

  @override
  String get sourcesCheckNone => '没有已开启的订阅源';

  @override
  String sourcesCheckUnchecked(int n) {
    return '有 $n 个源没能确认，没有关闭';
  }

  @override
  String get markAllRead => '全部标为已读';

  @override
  String get newBadge => '新';

  @override
  String get readingBody => '正在取正文…';

  @override
  String get fetchFullText => '获取全文';

  @override
  String get refetchFullText => '重新获取';

  @override
  String get showSummary => '简介';

  @override
  String get showFullText => '显示全文';

  @override
  String get translateArticle => '翻译';

  @override
  String get translatingArticle => '正在翻译…';

  @override
  String get copyArticle => '复制';

  @override
  String get articleCopied => '标题和正文已复制';

  @override
  String get copyTranslation => '复制译文';

  @override
  String get copyOriginalText => '复制原文';

  @override
  String get copyBilingual => '复制双语';

  @override
  String get copyArticleShot => '复制全文截图';

  @override
  String get articleShotCopied => '全文截图已复制';

  @override
  String get articleShotFailed => '全文截图没有复制成功';

  @override
  String get exportArticle => '导出';

  @override
  String get exportingArticle => '正在导出…';

  @override
  String get exportMarkdown => 'Markdown';

  @override
  String get exportHtml => 'HTML';

  @override
  String get exportDocx => 'Word';

  @override
  String get exportPdf => 'PDF';

  @override
  String get exportSaved => '文档已导出';

  @override
  String get exportFailed => '导出失败';

  @override
  String get exportEmpty => '没有可导出的正文';

  @override
  String get ttsVoicesZh => '中文朗读人';

  @override
  String get ttsVoicesEn => '英文朗读人';

  @override
  String get listenArticle => '朗读';

  @override
  String get stopListening => '停止';

  @override
  String get pauseSpeech => '暂停';

  @override
  String get resumeSpeech => '继续';

  @override
  String get speechVolume => '音量';

  @override
  String get preparingSpeech => '正在生成...';

  @override
  String ttsChunkLabel(int current, int total) {
    return '第 $current/$total 段';
  }

  @override
  String ttsChunkRemaining(String time) {
    return '本段剩余 $time';
  }

  @override
  String ttsPreparingChunk(int current, int total) {
    return '正在生成第 $current/$total 段…';
  }

  @override
  String get listenFailed => '朗读失败，请检查网络或代理。';

  @override
  String get downloadSpeech => '下载语音';

  @override
  String downloadingSpeech(int done, int total) {
    return '正在合成 $done/$total…';
  }

  @override
  String get audioSaved => '语音已保存';

  @override
  String get audioSaveFailed => '保存语音失败，请检查网络或代理。';

  @override
  String get nothingToListen => '没有可朗读的内容。';

  @override
  String get translationCopied => '译文已复制';

  @override
  String get originalCopied => '原文已复制';

  @override
  String get bilingualCopied => '双语已复制';

  @override
  String get originalBody => '原文';

  @override
  String get bodyUnavailable => '正文暂时读不到，摘要如下。可打开原站。';

  @override
  String get bodyFetchFailed => '未能获取全文。可打开原站。';

  @override
  String get bodyExcerptOnly => '只拿到摘要，不是完整正文。可打开原站。';

  @override
  String get imageLoadFailed => '图片无法加载';

  @override
  String get copyImage => '复制图片';

  @override
  String get imageCopied => '图片已复制';

  @override
  String get imageCopyFailed => '图片无法复制';

  @override
  String relatedSources(int n) {
    return '$n 家来源';
  }

  @override
  String unreadCount(int n) {
    return '$n 未读';
  }

  @override
  String get sourceFragile => '不稳定';

  @override
  String get settingsSectionAppearance => '外观';

  @override
  String get settingsSectionNetwork => '网络';

  @override
  String get useSystemProxy => '使用系统代理';

  @override
  String get proxyUrl => '手动代理（HTTP）';

  @override
  String get proxyHint =>
      'Dart 默认不读 Windows 系统代理，海外 RSS 会直连失败。开启后读取环境变量和 Windows 代理；也可填 Clash/V2Ray 的 HTTP 端口，例如 127.0.0.1:7890。不支持 SOCKS。';

  @override
  String get settingsSectionData => '数据';

  @override
  String get settingsSectionSources => '来源';

  @override
  String get settingsSectionTranslate => '中文翻译';

  @override
  String get autoTranslate => '自动把海外标题和摘要译成中文';

  @override
  String get showOriginal => '同时显示英文原文';

  @override
  String get translationHint => '按下面的顺序翻译，排在前面的优先。失败再试下一个。';

  @override
  String get translateOrderHint =>
      '免费翻译可以直接拖动排序。填好密钥并打开开关的接口会按同样的顺序加入。每个接口可以填多把密钥；OpenAI 兼容接口还可以填多个模型，按填写顺序尝试。';

  @override
  String get translateAdd => '添加翻译接口';

  @override
  String get translateApply => '申请接口';

  @override
  String get translateEdit => '编辑';

  @override
  String get translateDelete => '移除';

  @override
  String get translateFree => '免费';

  @override
  String get translateInactive => '未填写密钥，暂不参与翻译';

  @override
  String get translateReady => '已接入';

  @override
  String get translateName => '名称';

  @override
  String get translateKeys => '密钥';

  @override
  String get translateApiKey => 'API Key';

  @override
  String get translateApiKeyHint => '可添加多把 API Key。翻译和测试都会按从上到下的顺序逐个尝试。';

  @override
  String get translateAddApiKey => '添加 API Key';

  @override
  String get translateTestTranslation => '测试翻译';

  @override
  String get translateSecretHint => '开发者信息里的密钥。只用 API Key 时可以留空。';

  @override
  String get translateMonthlyFree => '每月免费字符';

  @override
  String get translateMonthlyFreeHint =>
      '达到这个字数后，本月不再调用，避免免费额度用完后继续扣费。留空表示不限制。计数从本机保存之后的成功翻译开始，读不到控制台里已经用掉的字数。百度个人认证和阿里云通用版一般是 100 万，DeepL 免费版是 50 万。买过资源包可以把数字调大。';

  @override
  String get translateQuotaResume => '恢复调用';

  @override
  String get translateYoudaoKey => '应用密钥';

  @override
  String get translateYoudaoHint =>
      '有道只有应用 ID 和应用密钥，没有单独的 API Key。上面填控制台的应用ID，这里填应用密钥。';

  @override
  String get translateModels => '模型';

  @override
  String get translateAddKey => '添加密钥';

  @override
  String get translateAddModel => '添加模型';

  @override
  String get translateFetchModels => '拉取模型';

  @override
  String get translateTestConnection => '测试连通性';

  @override
  String get translateModelSearch => '搜索或填写模型 ID';

  @override
  String get translateModelSelected => '已选模型，翻译时按这个顺序尝试';

  @override
  String translateModelsFetched(int count) {
    return '已拉取 $count 个模型';
  }

  @override
  String get translateTestOk => '连通正常';

  @override
  String get translateNeedBase => '先填写接口地址';

  @override
  String get translateNeedKey => '先填写密钥';

  @override
  String get translateNeedAppId => '先填写应用 ID';

  @override
  String get translateNeedModel => '先添加一个模型';

  @override
  String get translateNoMatch => '没有匹配的模型';

  @override
  String get translateCatalog => '接口上的模型';

  @override
  String get translateCatalogHint => '拉取后在这里搜索并勾选，勾中的会出现在左侧。';

  @override
  String get translateAppId => '应用 ID';

  @override
  String get translationApiKey => 'API Key（可选）';

  @override
  String get translationBaseUrl => '接口地址';

  @override
  String get translationModel => '模型名';

  @override
  String get translating => '正在把海外新闻译成中文…';

  @override
  String get relativeJustNow => '刚刚';

  @override
  String relativeMinutes(int n) {
    return '$n 分钟前';
  }

  @override
  String relativeHours(int n) {
    return '$n 小时前';
  }

  @override
  String relativeDays(int n) {
    return '$n 天前';
  }

  @override
  String currentVersion(String version) {
    return '当前版本 $version';
  }

  @override
  String get checkForUpdate => '检查更新';

  @override
  String get checkingForUpdate => '正在检查更新';

  @override
  String get upToDate => '已是最新版本';

  @override
  String updateAvailable(String version) {
    return '发现新版本 $version';
  }

  @override
  String get updateLater => '稍后';

  @override
  String get updateDownload => '下载并打开安装程序';

  @override
  String get updateDownloading => '正在下载安装包';

  @override
  String get updateOpened => '安装程序已打开。请在窗口里完成安装，安装时会请求管理员权限。程序不会自动安装。';

  @override
  String get updatePromptBody => '下载完成后会关闭新闻，并打开安装程序。你在安装窗口里自己确认安装即可。';

  @override
  String get updateNoInstaller => '这个版本没有 Windows 安装包。';

  @override
  String get updateCheckFailed => '没有检查到版本。系统代理连不上时会改用 GitHub 镜像，这次镜像也没有返回结果。';

  @override
  String get updateDownloadFailed => '安装包没有下载完。';

  @override
  String get updateBadPackage => '下载到的文件不是安装程序。';

  @override
  String get loadEarlier => '更早的文章';

  @override
  String get loadingEarlier => '正在加载更早的文章…';

  @override
  String get noEarlier => '没有更早的了';
}
