/// Профили клиентов InnerTube. Значения (версии, устройства, user-agent)
/// взяты из InnerTubeX, на котором работает Metrolist; YouTube может их
/// менять, поэтому для воспроизведения перебирается несколько профилей.
class YtClient {
  const YtClient({
    required this.name,
    required this.version,
    required this.id,
    required this.userAgent,
    this.osName,
    this.osVersion,
    this.deviceMake,
    this.deviceModel,
    this.androidSdkVersion,
    this.platform,
    this.userAgentInContext = false,
    this.musicEndpoint = false,
  });

  final String name;
  final String version;
  final String id;
  final String userAgent;
  final String? osName;
  final String? osVersion;
  final String? deviceMake;
  final String? deviceModel;
  final String? androidSdkVersion;
  final String? platform;

  /// Передавать ли user-agent внутри `context.client`.
  final bool userAgentInContext;

  /// Запрос `player` уходит на music.youtube.com, а не на www.youtube.com.
  final bool musicEndpoint;

  String get origin =>
      musicEndpoint || name == 'WEB_REMIX' ? 'https://music.youtube.com' : 'https://www.youtube.com';

  /// Блок `context.client`. Язык и регион добавляются, только если известны.
  Map<String, dynamic> toContextClient({String? hl, String? gl, String? visitorData}) => {
        'clientName': name,
        'clientVersion': version,
        if (userAgentInContext) 'userAgent': userAgent,
        if (osName != null) 'osName': osName,
        if (osVersion != null) 'osVersion': osVersion,
        if (deviceMake != null) 'deviceMake': deviceMake,
        if (deviceModel != null) 'deviceModel': deviceModel,
        if (androidSdkVersion != null) 'androidSdkVersion': androidSdkVersion,
        if (platform != null) 'platform': platform,
        if (gl != null && gl.isNotEmpty) 'gl': gl,
        if (hl != null && hl.isNotEmpty) 'hl': hl,
        if (visitorData != null && visitorData.isNotEmpty) 'visitorData': visitorData,
      };

  Map<String, String> headers({String? acceptLanguage, String? visitorData}) => {
        'user-agent': userAgent,
        'x-goog-api-format-version': '1',
        'x-youtube-client-name': id,
        'x-youtube-client-version': version,
        'origin': origin,
        'x-origin': origin,
        'referer': '$origin/',
        if (acceptLanguage != null && acceptLanguage.isNotEmpty) 'accept-language': acceptLanguage,
        if (visitorData != null && visitorData.isNotEmpty) 'x-goog-visitor-id': visitorData,
      };

  /// Основной клиент YouTube Music: каталог, плейлисты, поиск.
  static const webRemix = YtClient(
    name: 'WEB_REMIX',
    version: '1.20260707.12.00',
    id: '67',
    userAgent: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0',
  );

  /// Свежая версия профиля ANDROID_VR: у 1.65.10 в 2026 году часть потоков
  /// стала отвечать 403. Если и она устарела, шлюз перейдёт к следующему.
  static const androidVr1_73_21 = YtClient(
    name: 'ANDROID_VR',
    version: '1.73.21',
    id: '28',
    userAgent: 'com.google.android.apps.youtube.vr.oculus/1.73.21 '
        '(Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
    osName: 'Android',
    osVersion: '12L',
    deviceMake: 'Oculus',
    deviceModel: 'Quest 3',
    androidSdkVersion: '32',
    userAgentInContext: true,
    musicEndpoint: true,
  );

  static const androidVr1_65_10 = YtClient(
    name: 'ANDROID_VR',
    version: '1.65.10',
    id: '28',
    userAgent: 'com.google.android.apps.youtube.vr.oculus/1.65.10 '
        '(Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
    osName: 'Android',
    osVersion: '12L',
    deviceMake: 'Oculus',
    deviceModel: 'Quest 3',
    androidSdkVersion: '32',
    userAgentInContext: true,
    musicEndpoint: true,
  );

  static const androidVr1_61_48 = YtClient(
    name: 'ANDROID_VR',
    version: '1.61.48',
    id: '28',
    userAgent: 'com.google.android.apps.youtube.vr.oculus/1.61.48 '
        '(Linux; U; Android 12; en_US; Quest 3; Build/SQ3A.220605.009.A1; Cronet/132.0.6808.3)',
    osName: 'Android',
    osVersion: '12',
    deviceMake: 'Oculus',
    deviceModel: 'Quest 3',
    androidSdkVersion: '32',
    userAgentInContext: true,
    musicEndpoint: true,
  );

  static const visionOs = YtClient(
    name: 'VISIONOS',
    version: '1.02',
    id: '101',
    userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
        '(KHTML, like Gecko) Version/26.0 Safari/605.1.15',
    osName: 'visionOS',
    osVersion: '26.5.23O471',
    deviceMake: 'Apple',
    deviceModel: 'RealityDevice17,1',
    musicEndpoint: true,
  );

  /// Нужен менее частый битрейт: без адаптивного потока, меньше заиканий.
  static const androidVr1_43_32 = YtClient(
    name: 'ANDROID_VR',
    version: '1.43.32',
    id: '28',
    userAgent: 'com.google.android.apps.youtube.vr.oculus/1.43.32 '
        '(Linux; U; Android 12; en_US; Quest 3; Build/SQ3A.220605.009.A1; Cronet/107.0.5284.2)',
    osName: 'Android',
    osVersion: '12',
    deviceMake: 'Oculus',
    deviceModel: 'Quest 3',
    androidSdkVersion: '32',
    userAgentInContext: true,
    musicEndpoint: true,
  );

  /// Клиенты для получения аудиопотока без входа и токенов, по порядку.
  static const playbackOrder = <YtClient>[
    androidVr1_73_21,
    androidVr1_65_10,
    androidVr1_61_48,
    visionOs,
    androidVr1_43_32,
  ];
}
