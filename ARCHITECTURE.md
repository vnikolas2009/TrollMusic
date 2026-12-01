# Архитектура TrollMusic

Flutter-приложение: локальные файлы и плейлисты YouTube Music, импортированные по ссылке (играют по сети). Аккаунтов приложения нет; единственный вход — необязательный вход в YouTube Music через WebView (личная библиотека), сеанс хранится только в защищённом хранилище устройства. Сеть используется для: импорта и воспроизведения YouTube Music (в том числе через обход блокировок), поиска текстов песен (LRCLIB, Kugou, QQ Music, Lyrics.ovh), перевода текстов (бесплатная точка Google Translate без ключа), автопоиска обложек (iTunes Search и Deezer, без ключей) и встроенного браузера, из которого можно скачать аудиофайл в медиатеку. Бэкенда нет.

## Карта файлов

```
lib/
  main.dart                      инициализация Hive, audio_service, DI, стартовые задачи
  app/
    app.dart, app_shell.dart     MaterialApp, нижний док (5 вкладок), мини-плеер
    providers.dart               Riverpod: библиотека, хранилище, импорт, плеер, текущий трек
    settings_provider.dart       settingsProvider, lyricsServiceProvider
    lyrics_job.dart              пакетный поиск текстов (3 параллельных запроса, отмена)
    tab_provider.dart, theme_controller.dart
    lyrics_style_provider.dart   стиль текстов песен (spotify / minimal / classic), хранится в настройках
    appearance_controller.dart   косметика: толщина и размер шрифта, анимации, эффекты, форма обложек, размер текста песен
    font_controller.dart         выбранный шрифт (стандартный / импортированный), применяется в теме
  core/
    config/app_config.dart       расширения файлов, таймауты, user-agent
    network/http_client.dart     createDio() для запросов текстов
    network/artwork/artwork_search.dart   поиск и загрузка обложки (iTunes, Deezer); выбор совпадения — core/utils/artwork_match
    network/lyrics/lyrics_providers.dart   LRCLIB, Lyrics.ovh (Kugou и QQ — в asia_providers.dart)
    storage/settings.dart        настройки и история прослушивания (Hive)
    utils/lrc_parser.dart        разбор/запись LRC и enhanced LRC, plainLines для текста без таймкодов
    theme/appearance.dart        AnimationMode, EffectsLevel, CoverShape и AppAppearance (читается виджетами статически)
    theme/app_fonts.dart         встроенные шрифты Inter и Manrope (assets/fonts, лицензия OFL)
    utils/loop_range.dart        LoopRange и loopRangeForLine: повтор строки текста (долгое нажатие на строку)
    utils/font_check.dart        проверка TTF/OTF (заголовок, таблицы, имя семейства) до загрузки
    utils/lyric_style.dart       LyricsStyle: вид строк и яркость по расстоянию до текущей
    utils/lyrics_match.dart      чистка названий, варианты запросов, выбор кандидата, сопоставление .lrc с треком
    utils/track_sort.dart        сортировка, группировка по альбомам
    utils/track_search.dart      поиск по медиатеке и по текстам
    utils/track_groups.dart      исполнители, подборка дня
    utils/path_repair.dart       починка путей после смены контейнера iOS
  data/
    models/                      Track, Playlist, Lyrics (LyricLine, LyricWord)
    repositories/library_repository.dart   Hive: треки, плейлисты, тексты, избранное
  services/
    audio/audio_handler.dart     just_audio + audio_service: очередь, таймер сна, кроссфейд
    storage/storage_service.dart файлы приложения, импорт тегов/обложек, сохранение текста
    storage/import_service.dart  выбор файлов и папок, привязка .lrc, онлайн-поиск текста
    fonts/font_service.dart      импорт шрифтов: проверка, копия в <root>/fonts, регистрация через FontLoader
    lyrics/lyrics_service.dart   перебор источников, выбор лучшего текста
    ytmusic/yt_services.dart     запуск и связка: прокси обхода, Dio, InnerTube, получение потоков, шлюз; переключатели обхода (Settings.ytBypass, ytBypassSplit)
    ytmusic/yt_auth.dart         сеанс YouTube Music: cookie в flutter_secure_storage (SecureYtCookieStore), подпись SAPISIDHASH, заголовки для `browse`; при нечитаемом сеансе сбрасывается (тесты: yt_auth_test)
    ytmusic/yt_innertube.dart    запросы `browse` (плейлист, библиотека, продолжения; с сеансом — от имени аккаунта), `search` с фильтром «Песни» (searchSongs, страницы по токену) и `player` всегда без входа; язык и регион из системной локали
    ytmusic/yt_clients.dart      профили клиентов InnerTube (WEB_REMIX, ANDROID_VR, VISIONOS) — значения из InnerTubeX (Metrolist), могут устареть
    ytmusic/yt_parser.dart       разбор ответов: ссылка → id плейлиста, треки, результаты поиска (parseSearchTracks), токен продолжения, название (тесты: yt_parser_test)
    ytmusic/yt_stream.dart       выбор аудиоформата (AAC в MP4 в приоритете, без шифра подписи), срок жизни ссылки, YtStreamResolver (кэш, перебор клиентов) (тесты: yt_stream_test)
    ytmusic/yt_gateway.dart      локальный HTTP-сервер `127.0.0.1:<порт>/yt/<videoId>`: берёт прямую ссылку и отдаёт поток с диапазонами; к googlevideo ходит кусками по 512 КиБ (открытый `bytes=0-` даёт 403); при отказе сервера пробует следующего клиента из `YtClient.playbackOrder`; причина сбоя — `lastError`, её показывает audio_handler (тесты: yt_gateway_test)
    ytmusic/yt_import.dart       импорт плейлиста по ссылке: треки `yt:<videoId>`, обложки в artwork, плейлист `ytpl:<id>` (повторный импорт обновляет его); importTrack — один трек из поиска
    core/network/bypass/         обход без VPN: bypass_proxy (локальный CONNECT-прокси), doh_resolver (DNS поверх HTTPS по IP серверов), tls_split (разбиение ClientHello посреди SNI) (тесты: tls_split_test, doh_resolver_test)
    core/network/yt_http.dart    Dio для YouTube: HTTPS идёт через BypassProxy.proxyFor
    features/create/yt_import_screen  экран «Импорт из YouTube Music»: вход/выход, плейлисты библиотеки и «Понравившиеся» с выбором, ссылка, прогресс, переключатели обхода
    features/create/yt_login_screen   вход: страница Google в WebView, после music.youtube.com cookie берутся через webview_cookie_manager_plus и сохраняются в YtAuth
  features/search/search_screen  вкладка «Поиск»: переключатель «Медиатека» / «YouTube Music»; в YouTube Music запрос с задержкой 600 мс, «Показать ещё», нажатие добавляет трек в медиатеку (`yt:<videoId>`) и играет по сети, кнопка «+» только добавляет
  features/                      home, library (+track_list_screen), playlist, search, player,
                                 lyrics, create (импорт, теги, резервная копия), settings
  shared/widgets/                track_tile, track_actions (общее меню трека), cover_art, mini_player,
                                 mini_player_bar (мини-плеер для экранов поверх оболочки), tab_header
                                 (единый заголовок вкладок), rubber_dock, jelly_slider (+ JellyValueSlider), scale_slider_tile, ...
  features/lyrics/lyrics_backdrop      фон экрана текста: картинка/GIF под затемнением или градиентом, иначе цвет обложки (lyrics_background_provider, core/utils/lyrics_bg)
  features/browser/web_browser_screen  встроенный браузер (webview_flutter): готовые закладки на сайты со свободной музыкой + свои (Settings.browserBookmarks, core/utils/browser_bookmarks), JS-хук `play()`, перехват ссылок на аудио и кнопка «Найти аудио на странице» (скрипт + parseFoundAudio) → скачать → ImportService.importDownloaded
  services/web/web_download_service    скачивание по прямой ссылке (Dio), проверка типа ответа, имя файла
  core/utils/web_audio                 адресная строка → URL/поиск, признаки аудио, имя файла (тесты: web_audio_test)
  app/translation_provider.dart        перевод: включён ли и язык (настройки), lyricsTranslationProvider(trackId) — кэш, затем сеть
  services/lyrics/translation_service  перевод пакетами строк (Google, при сбое — Microsoft Edge Translator), кэш в <root>/translations (хэш исходных строк), исходный LRC не меняется
  core/utils/translation.dart          языки, исходные строки, пакеты, разбор ответа, выравнивание по строкам
  core/utils/smart_shuffle.dart        умное перемешивание (вес по истории, разведение исполнителей)
  core/utils/session.dart              restoreQueue/trimQueue: восстановление очереди без недоступных треков
  app/dock_provider.dart               порядок и скрытие вкладок нижней панели (dockLayoutProvider), описания вкладок
  core/utils/dock_layout.dart          normalizeDock/setTabHidden/reorderTabs: настройки скрыть нельзя, видимых ≥ 2
  features/settings/dock_settings_screen  перетаскивание и переключатели вкладок
  core/utils/track_filter.dart         lacksArtwork: фильтр «без обложек» в медиатеке (+ добавление по очереди)
  shared/widgets/confirm_dialog.dart   confirmAction: общий диалог подтверждения необратимых действий
  core/utils/sleep_fade.dart           громкость затухания таймера сна (последние 45 с; «до конца трека» — 20 с)
  core/utils/lyric_practice.dart       режим тренировки: слова для скрытия и фрагменты строки (скрытое слово — плашка по ширине слова, app/lyrics_practice_provider)
  shared/widgets/playlist_cover        обложка плейлиста: своя (Playlist.coverPath, файл в <root>/playlist_covers) или мозаика треков
  shared/widgets/pick_tracks_sheet     выбор нескольких треков: поиск, «Выбрать все» (core/utils/selection), счётчик
  shared/widgets/reveal, count_up      плавное появление и исчезновение (перевод строк) и «набегающее» число (статистика)
  shared/widgets/image_source_picker   выбор картинки/GIF: «Из медиатеки» или «Из файлов» (обложка трека, фон экрана текста)
  core/utils/play_counter.dart         когда засчитывать прослушивание (30 с или половина трека; дубли, перемотка, быстрые пропуски не считаются)
  core/utils/play_stats.dart           журнал прослушиваний (Settings.playLog, пишет PlayCounter через TrollAudioHandler) → cleanPlayLog (чистит дубли старой версии) → статистика за период (features/settings/stats_screen)
  shared/widgets/heart_button.dart     «Нравится» с частицами; пульс кнопки воспроизведения — в player_screen
  features/home/news_banner      синяя плашка с каналом t.me/TrollCerts (url_launcher, открывает внешнее приложение; сеть самим приложением не используется)
  features/player/lyric_preview  текущая строка под обложкой (или кнопка «Текст песни»); нажатие → openLyricsScreen (круговое раскрытие)
  features/lyrics/lyrics_settings_sheet  все настройки текста (стиль, размер, строка под обложкой); кнопка в шапке экрана текста
  core/utils/equalizer.dart            пресеты и пересчёт кривой (5 точек, -1..1) в усиление полос устройства + бас; применяет TrollAudioHandler.applyEqualizer (AndroidEqualizer через AudioPipeline, только Android), экран features/settings/equalizer_screen
  core/utils/crossfade.dart            shouldCrossfade (не гасить внутри альбома), fadeInDuration; длина перехода 0–12 с — Settings.crossfadeSeconds
  core/utils/duplicates.dart           findDuplicateGroups/pickKeeper/remapIds; слияние — LibraryRepository.mergeInto (плейлисты, избранное, текст) + StorageService.deleteTrack, экран features/create/duplicates_screen
  core/utils/id3_tags.dart             чтение и запись текстовых кадров ID3v2.3/2.4 в MP3 (чужие кадры копируются как есть; нестандартные теги не трогаются); ImportService.readFileTags/writeFileTags, поля в track_edit_sheet
  core/utils/quote_lines.dart          выбор строк для карточки с цитатой; features/lyrics/quote_card_screen (RepaintBoundary → PNG → share_plus)
  core/utils/backdrop_colors.dart      pickBackdropColors: различимые цвета палитры обложки; shared/widgets/living_backdrop — живой фон экрана плеера (Settings.livingBackground)
  services/widget/now_playing_widget   передаёт трек и состояние виджету Android через канал `trollmusic/widget`; нативная часть: android/.../NowPlayingWidget.kt (RemoteViews, кнопки шлют медиакоманды в audio_service), MainActivity.kt (канал), res/layout, res/xml. На iOS виджетов и Live Activity нет
test/                            чистая логика: LRC, сопоставление, сортировка, поиск, модели
```

## Данные

- `Track.id` вида `local:<uuid>` или `yt:<videoId>` (у второго есть `ytId`, `isRemote`, файла нет); файл копируется в `<support>/trollmusic/audio`, обложки в `artwork`, тексты в `lyrics`.
- Хранилище Hive: боксы `tracks`, `playlists`, `lyrics` (сырой LRC/текст по id трека), `settings`.
- Нижняя панель: `AppShell` строит док и `IndexedStack` из видимых вкладок (`visibleDockTabs`), состояние вкладок сохраняется по `ValueKey(id)`. Номера вкладок (`AppTab`) постоянны, меняются только порядок и видимость. Если «Импорт» скрыт, пустая главная открывает его отдельным экраном.
- Переходы между экранами: `AppPageTransitionsBuilder` (въезд снизу с масштабом, нижний экран уходит вглубь); при отключённых анимациях переход мгновенный.
- Старые записи стриминговых версий читаются без ошибок (лишние ключи JSON игнорируются); записи без файла и без `ytId` удаляются при запуске (`pruneUnplayable`).
- Путь файла на iOS меняется при переустановке: `StorageService.repairPaths` ищет файл по имени в новой папке.

## Поток импорта и текстов

1. `ImportService.pickAndImport` копирует аудио, читают теги (`audio_metadata_reader`).
2. Текст для трека берётся в порядке: `.lrc` рядом с аудио → тег файла → (после импорта, если включено) онлайн-поиск.
3. Оставшиеся `.lrc` привязываются к трекам: по имени аудиофайла, названию, «Артист - Название», тегам `[ti:]`/`[ar:]` (`lyricsFileMatchesTrack`).
4. Онлайн: `LyricsService.find` строит до трёх запросов (`buildQueries`), опрашивает источники по очереди, `pickBest` оценивает кандидатов (название, исполнитель, длительность, наличие меток; enhanced > LRC > обычный).
5. `LrcParser.parse` разбирает текст при показе; пословные метки попадают в `LyricLine.words`.

## Воспроизведение

- `TrollAudioHandler` принимает треки с существующим файлом и треки YouTube Music (`LibraryRepository.isAvailable`). Для второго `_source` берёт адрес `YtGateway.streamUri(ytId)`: нативный плеер ходит на локальный шлюз, а шлюз получает данные тем же Dio, поэтому обход работает и для звука.
- Позицию (`positionProvider`) слушайте только в узких виджетах (`_SeekBar`, `_MiniProgress`), не в `build` экранов.
- Таймер сна «до конца трека» следит за позицией: `completed` в just_audio наступает только в конце очереди.
- Ошибка файла: `_skipBroken` включает следующий трек.
- Сессия: `queue` и индекс сохраняются в настройках (`sessionQueue`, `sessionIndex`) при любом изменении, позиция — раз в 5 с, при паузе и при уходе в фон (`flushSession` из `app.dart`). Пока трек не загружен или идёт восстановление, позиция не записывается; `restoreLastPlayed` читает её до загрузки очереди.
- `playShuffled` при включённом «умном перемешивании» готовит порядок сам (`smartShuffle`) и выключает случайный режим плеера, иначе он перемешал бы его заново.

## Ограничения

- Обход без VPN (DNS поверх HTTPS и разбиение TLS) работает не у всех провайдеров: при блокировке по IP или при DPI, который собирает TLS-записи, поможет только VPN. Он действует на запросы YouTube, но не на поиск текстов и встроенный браузер.
- YouTube Music: плейлисты по ссылке работают без входа; после входа доступны личные плейлисты и «Понравившиеся» (`FEmusic_liked_playlists`, `VLLM`). Вход не проверен на реальных устройствах: Google может отказать WebView, на iOS задан Safari-подобный user-agent, а Keychain при установке не через App Store может не работать (тогда сеанс не сохраняется и вход не засчитывается). Выход стирает все cookie WebView, в том числе встроенного браузера. Использование неофициального клиента с аккаунтом может привести к ограничениям со стороны Google. Ответы `player` и профили клиентов YouTube меняет без предупреждения: если треки перестали играть, сначала обновите `yt_clients.dart`. Локальные файлы от этого не зависят.
- Онлайн-источники текстов (Kugou, QQ Music) неофициальные и могут измениться или быть недоступны в вашей сети; остальное работает офлайн.
- Пропуск тишины, эквалайзер и виджет домашнего экрана работают только на Android.
- Теги в сам файл записываются только для MP3 (ID3v2); у других форматов правка остаётся в медиатеке.
- Перед коммитом: `flutter pub get`, `flutter analyze`, `flutter test`.
