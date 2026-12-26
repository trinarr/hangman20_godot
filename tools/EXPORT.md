# Сборка Android

Целевая платформа — Android; команды приведены для PowerShell на Windows. Начало работы — в [README](../README.md). Прежние параметры и изменения фильтров доступны в истории Git.

## Подготовка среды

1. Установите Godot **4.8 stable** и export templates **той же версии**. Статус приёмки Android приведён в [аудите](../docs/PROJECT_AUDIT.md).
2. Установите OpenJDK 17 и Android SDK. В Editor Settings → Export → Android задайте Java SDK Path и Android SDK Path. Подготовка описана в [документации Godot](https://docs.godotengine.org/en/latest/tutorials/export/exporting_for_android.html).
3. Через меню Project установите Android/Gradle Build Template выбранного редактора. Он создаёт `android/build/`, где Gradle собирает подключённые Android-библиотеки. Перед заменой вручную изменённого шаблона сохраните нужные локальные правки. [Gradle builds](https://docs.godotengine.org/en/latest/tutorials/export/android_gradle_build.html)
4. Установите Platform Tools, Command-line Tools, SDK Platform и Build Tools, требуемые фактическим `android/build/config.gradle`. Для NDK/CMake сверяйтесь с шаблоном и выбранным редактором. Пример из документации другой версии не задаёт параметры локальной сборки.

`android/` игнорируется Git и создаётся при установке шаблона. У шаблона 4.8 `android/.build_version` содержит `4.8.stable`, а `config.gradle` задаёт compile SDK 36, Build Tools 36.1.0, Java 17 и NDK 29.0.14206865. После переустановки сверяйте параметры с установленным шаблоном.

## Облегчённый движок для release

[godot_android_release_profile.py](godot_android_release_profile.py) — общий SCons-профиль
для release: `target=template_release`, `optimize=size`, `disable_3d=yes`,
`disable_physics_2d=yes`, `disable_navigation_2d=yes`. Он применяется при компиляции
движка, а не при экспорте проекта. Четыре ABI, Mobile renderer, 2D-отрисовка,
шейдеры, шрифты и SVG сохраняются; конфетти рассчитывает движение в собственном
2D-скрипте и не требует физического движка.

Для воспроизведения нужны исходники тега `4.8-stable`, SCons 4.4+,
NDK версии из `platform/android/detect.py` этих исходников и официальный
`android/build/libs/release/godot-lib.template_release.aar` той же версии.
В исходниках предварительно выполните `python misc/scripts/install_swappy_android.py`.
Затем из корня проекта:

```powershell
python tools/build_godot_android_release.py --source 'C:/path/to/godot-4.8' --android-sdk 'C:/path/to/Android/Sdk' --jobs 6
```

Запускатель компилирует ARM32, ARM64, x86 и x86_64, затем создаёт
`builds/godot-lib.optimized_release.aar`: Java-обёртка и остальные файлы исходного
AAR сохраняются, все четыре пары нативных библиотек заменяются вместе.
Убираются лишние символы из `libc++_shared.so`. Для каждого ABI после успешной
компиляции записывается `hangman-native-build.json` с профилем, commit исходников
и SHA-256 библиотек. `--package-only` разрешён только при совпадении этих записей
с текущим профилем и файлами. ELF-формат, ABI, загрузочные сегменты и выравнивание
64-битных библиотек на 16 КиБ проверяются до упаковки. Исходники должны быть
чистыми на закреплённом commit тега `4.8-stable`, без `custom.py`. Версия Java-обёртки
в manifest входного AAR должна быть `4.8.0.stable`.
После успешной сборки сохраните оригинальный AAR в `builds/` и скопируйте новый
в `android/build/libs/release/godot-lib.template_release.aar`. Эту общую библиотеку
используют существующие release-пресеты RuStore и Google Play; новый пресет не нужен.
Debug/DEV продолжают использовать `libs/debug/`. Не выбирайте release-экспорт
из Debug/DEV-пресетов.

Переустановка Android/Gradle Build Template восстанавливает стандартный движок:
после неё повторите подготовку `prepare_startup_android.py` и установку облегчённого release AAR. На чистом checkout сначала
нужно собрать и установить его; наличие Python-профиля само по себе экспорт
не меняет. Для отката верните сохранённый официальный AAR. При обновлении Godot
нужно обновить закреплённые версию, commit и NDK в запускателе и пересобрать библиотеку
из совпадающих исходников. После замены необходимы release-экспорт, проверка состава APK/AAB и
проверка на Android: запуск, тексты RU/EN, переходы, награды/конфетти и реклама.

Проверка установленной библиотеки без компиляции:

```powershell
python tools/build_godot_android_release.py --verify-installed
```

AAR содержит `hangman-engine-build.json` с записями сборок и хешами всех файлов.
Обычный или изменённый AAR, другая версия/профиль, неверный ELF либо неполный набор
ABI отклоняются. `export_android.py` выполняет эту проверку перед реальным release-
экспортом; `--check-only` по-прежнему проверяет только настройки магазина/Firebase
без Android SDK. Подготовка startup также устанавливает `release_engine_guard.gradle`:
он запускает тот же валидатор для release-задач при прямом экспорте из редактора
или Gradle. Нужен Python в PATH; нестандартный путь задаётся `HANGMAN_PYTHON` либо
Gradle property `hangman_python`. Debug/DEV не требуют облегчённого release AAR.
После переустановки Gradle template подготовку нужно повторить до прямого экспорта.

## Пресет и зависимости

Текущие значения определяет [export_presets.cfg](../export_presets.cfg):

- Release-пресет — `Hangman 2.0 RuStore`, формат AAB; отладочный — `Hangman 2.0 RuStore Debug`, формат APK. Для Google Play предусмотрены `Hangman 2.0 Google Play` (AAB) и `Hangman 2.0 Google Play Debug` (APK). Пятый пресет `Hangman 2.0 DEV Debug` экспортирует APK с консолью для параллельной установки. Шестой пресет `Hangman 2.0 AppGallery` экспортирует релизный AAB без Play Asset Delivery. Во всех шести включён Gradle. Расширение выходного файла должно соответствовать формату выбранного пресета. При изменении общих Android-параметров обновляйте все шесть пресетов; DEV отличается package ID, названием и feature `dev`.
- Package ID пяти store-пресетов — `com.trinarr.Hangman20`; не меняйте его для очередной версии приложения. DEV использует `com.trinarr.Hangman20.dev`, отдельные сохранения и launcher-имя с `DEV` в EN/RU. Однокнопочный запуск Android из редактора направлен на DEV. Версии и Android version code сверяйте в пресете перед релизом; для обновления нужен новый version code.
- Все шесть пресетов задают minimum SDK 24 и target SDK 36. Target SDK берётся из пресета, compile SDK — из Gradle-шаблона; сверяйте их отдельно. Перед публикацией отдельно сверяйте требования выбранного магазина.
- Включены четыре ABI и Internet, Android backup выключен. Выбор ABI меняйте осознанно под канал распространения.
- Пути `export_path` ведут в игнорируемый `builds/` и различаются по магазину и типу сборки.

`addons/GodotAndroidYandexAds/export_plugin.gd` подключает debug/release AAR из `bin/` и Maven-зависимость Yandex Mobile Ads. Текущую версию зависимости читайте в этом файле; описание SDK — в [README плагина](../addons/GodotAndroidYandexAds/README.md). Первая Gradle-сборка требует доступа к репозиториям зависимостей. Изменение Java в `source/` не пересобирает AAR автоматически.

Покупок в игре нет. Экспортный плагин удаляет `com.android.vending.BILLING`, добавляемое зависимостью myTarget → MyTracker → Google Play Billing, из manifest всех Android-сборок через `tools:node="remove"`. Сами SDK сохраняются. `verify_release_export.py` отклоняет APK/AAB с этим разрешением; при добавлении покупок потребуется пересмотреть этот контракт.

## Магазины и рекламные ID

Ответ поддержки «Простой монетизации» от 03.11.2026: для каждого магазина приложение добавляется отдельно. Пресеты задают ровно одну метку магазина (`rustore`, `google_play` или `appgallery`). AppGallery сохраняет общий с Google Play рекламный профиль. Runtime выбирает профиль из `data/ad_store_profiles.json`; отсутствие или конфликт меток не подставляет ID другого магазина. Редактор и debug-сборки используют demo-ID независимо от магазина.

Боевые ID обоих магазинов настроены раздельно в `data/ad_store_profiles.json`. Для Google Play по письму «Простой монетизации» подключены AdMob, Pangle и Bigo; профиль содержит выданные отдельные блоки Rewarded и Interstitial, `google_ads_enabled=true` и AdMob App ID. Экспортный плагин добавляет `com.google.android.gms.ads.APPLICATION_ID` в Android manifest только выбранного магазина. RuStore сохраняет собственные блоки без Google App ID. Firebase `google-services.json` и рекламный Google Application ID — разные настройки.

Корневой [app-ads.txt сайта разработчика](https://trinarr.github.io/app-ads.txt) хранится в [отдельном репозитории](https://github.com/trinarr/trinarr.github.io/blob/main/app-ads.txt). Строка Bigo DIRECT из письма добавлена туда; push в `main` публикует файл через GitHub Pages. Наличие строки проверяйте по опубликованному URL, а не только в Git.

Перед выпуском используйте проверяющий запускатель, который отказывается экспортировать незаполненный профиль, повторно использованные RuStore-ID в Google Play и Google Ads без Application ID:

```powershell
python tools/export_android.py --preset 'Hangman 2.0 RuStore' --check-only
python tools/export_android.py --preset 'Hangman 2.0 Google Play' --check-only
```

Обе команды должны проходить. Debug Google Play проверяйте с `--debug --check-only`. Прямой экспорт через Godot обходит эту предварительную проверку; готовность к публикации им не подтверждается. Четыре store-пресета сохраняют общий package ID и данные: они не создают две параллельные установки. Пятый DEV-пресет имеет другой ID и собственные данные, поэтому устанавливается рядом с release; его обновления не обновляют release.

### Нативный запрос оценки

В Google Play без признака `appgallery` попадает Play In-App Review, в экспорт с `rustore` — RuStore SDK «Отзывы и оценки». Пресет с `dev` собирается без обоих SDK оценки. Игра вызывает запрос на свободном главном экране через две секунды после появления логотипа при возврате с награды за шестой пройденный уровень. Номер уровня задаёт `progression.in_app_review.after_completed_levels` в `data/game_design_config.json`. Попытка запуска сохраняется на установке отдельно для каждого магазина. Решение о фактическом показе принимает магазин с учётом доступности и квоты.

В AppGallery адаптер вызывает [нативное окно Huawei](https://developer.huawei.com/consumer/en/doc/AppGallery-connect-Guides/agc-comments-develop-0000001062858332) через `com.huawei.appmarket.intent.action.guidecomment` с явным пакетом `com.huawei.appmarket`. Отдельный SDK оценки не нужен. При отсутствии обработчика игра остаётся на главном экране. Проверяйте опубликованную или открытую тестовую версию с AppGallery 11.3.2.302 или новее и авторизованным HUAWEI ID. Для повторной проверки используйте чистую тестовую установку.

Google Play проверяйте на устройстве с учётной записью, получившей приложение из внутреннего трека. Для RuStore используйте устройство с Android 8+, актуальным RuStore и авторизованной учётной записью. Проверьте опубликованный пакет с релизной подписью. [Тестирование Google Play](https://developer.android.com/guide/playcore/in-app-review/test), [условия RuStore](https://www.rustore.ru/help/guides/sdk-reviews-ratings).

## Проверки и экспорт

После установки или замены Android-шаблона подготовьте единую медиацию Яндекса и Firebase:

```powershell
python tools/prepare_yandex_android.py
python tools/prepare_yandex_android.py --check
python tools/prepare_startup_android.py
python tools/prepare_startup_android.py --check
```

При подготовке стандартного шаблона `android/build` скрипт также обновляет список зависимостей Main в `scripts/core/startup_assets.gd`. Режим `--check` проверяет его актуальность. После изменений статических ссылок можно отдельно выполнить `python tools/generate_startup_assets.py` и повторить импорт Godot перед экспортом.

`prepare_startup_android.py` устанавливает мост загрузки `HomeStartupGate` и мост нативной оценки в `android/build/dataLib/src/main/java/com/godot/game/GodotApp.java`. Модуль `dataLib` компилирует адаптер выбранного магазина, а Godot включает SDK оценки Google Play или RuStore в соответствующий пакет через `fusedDepsLib`. Повторите команду после правок мостов или замены Android-шаблона. `export_android.py` проверяет исходники перед экспортом, затем методы мостов и состав SDK оценки в DEX готового APK/AAB. Режим `--check-only` проверяет настройки магазина и выбранного Firebase-клиента без SDK. Для прямого экспорта из редактора подготовьте шаблон заранее.

После правок запуска проверьте на DEV APK холодный старт и возврат в приложение во время загрузки, включая выключение и включение экрана. Поиск `[Startup] phase=` в `adb logcat` показывает, на каком этапе остановился загрузчик. Проверьте снятие Android-сплеша, появление обязательного попапа на чистом профиле и восстановление существующей партии. Контракт фаз описан в [архитектуре загрузчика](../docs/ARCHITECTURE.md#контент-и-ресурсы).

Подготовщик подключает `dev_build_guard.gradle`. Пакет с суффиксом `.dev` допускается только в Debug. Release-экспорт из редактора и командной строки, включая вручную запрошенные Gradle-задачи, завершается `GradleException`. Два общих MSDF-профиля экспортируются с заранее отрисованными глифами RU/EN. После изменения переводов выполните `python tools/build_ui_msdf_fonts.py --imports-only --godot <path>` и проверку `--check`.

Подготовка Яндекса закрепляет AGP и Gradle wrapper; используемая связка указана ниже в разделе пересборки Android-мостов. Экспортный плагин подключает `mobileads-mediation:8.8.1.0`, Maven-репозиторий Яндекса `https://ads.maven.yandex.net/` и репозитории адаптеров. Android-мост компилируется против базового API `mobileads:8.8.1` из того же репозитория Яндекса. Полный набор адаптеров разрешается при экспорте приложения.

Для выпуска в RuStore Google App ID не требуется: по подтверждению менеджера «Простой монетизации» от 03.11.2026 сеть Google в этом канале не используется. Не добавляйте тестовый Google App ID в RuStore-сборку. Если для другого канала менеджер подключит Google Ads, потребуется выданный им `com.google.android.gms.ads.APPLICATION_ID`; ID продавца из app-ads.txt его не заменяет. Инструкция: [единая медиация](https://ads.yandex.com/helpcenter/ru/easy/integration/android/integration/single-mediation).

Подготовка Firebase:

```powershell
python tools/prepare_firebase_android.py
python tools/prepare_firebase_android.py --check
python tools/prepare_firebase_android.py --preset 'Hangman 2.0 DEV Debug'
python tools/prepare_firebase_android.py --preset 'Hangman 2.0 DEV Debug' --check
```

Скрипт проверяет package ID выбранного `--preset` (без флага используется первый release-пресет), требует ровно один соответствующий Android-клиент в JSON, копирует клиентский `config/firebase/google-services.json` в app-модуль и подключает Google Services Gradle plugin 4.6.0. Повторный запуск обновляет версию плагина в установленном шаблоне. Манифесты вариантов `standardDebug` и `standardRelease` выбирают `AnalyticsApplication` при слиянии с автоматически генерируемыми манифестами Godot 4.8. Этот класс отслеживает жизненный цикл Activity для отложенной инициализации SDK после согласия. Скрипт подготовки можно запускать повторно. `export_android.py --check-only` проверяет магазин и Firebase-клиента без SDK, а настоящий экспорт дополнительно проверяет подготовку Gradle-шаблона.

Каталог `android/` генерируется локально. Git отслеживает исходную конфигурацию и скрипт подготовки. Правила экспорта исключают исходный JSON и файлы addon из игровых assets. Нативные ресурсы Firebase и классы входят в APK через Gradle. Google Analytics должен быть включён в консоли Firebase. Для DEV используется тот же Firebase-проект `hangman20godot`, а текущий клиентский JSON содержит `com.trinarr.Hangman20` и `com.trinarr.Hangman20.dev`. При добавлении package ID зарегистрируйте Android-приложение в Firebase и скачайте обновлённую конфигурацию.

Для пересборки **обоих** Android-мостов (Firebase и Yandex ILRD), укажите Gradle 8.14.9 и Android SDK 36; JDK 17 должен быть доступен через `JAVA_HOME`/`PATH` (текущий патч — Temurin 17.0.21+9). В Godot задайте тот же JDK через Java SDK Path:

```powershell
python tools/build_android_plugins.py --gradle 'C:/path/to/gradle-8.14.9/bin/gradle.bat' --sdk 'C:/SDK/Android'
```

Скрипт собирает debug/release и обновляет AAR в `addons/*/bin/`. Определения сборки — `tools/android_plugins/`, временные результаты — `builds/android-plugins/`. Для приложения и Android-мостов используется AGP 8.13.2. Мосты компилируются с Godot 4.8.0.stable. Пресеты RuStore подключают SDK отзывов 11.0.0. Подготовка Яндекса закрепляет также Gradle 8.14.9 и SHA-256 его дистрибутива в wrapper; `--check` проверяет оба инструмента и контрольную сумму. `export_android.py` проверяет эту подготовку перед реальным экспортом. Для мостов явно закреплены Build Tools 36.1.0, как в шаблоне приложения, чтобы AGP не запрашивал дополнительную установку версии 35. После замены шаблона повторяйте подготовку Яндекса и Firebase.

Подробная рекламная диагностика выключена по умолчанию. Для её проверки добавьте `logging_enabled=true` в секцию `[yandex_ads]` перед debug-экспортом, затем верните настройку. Один флаг управляет AdsDiag, подробными сообщениями Java-моста и `YandexAds.enableLogging`; release принудительно выключает их. Ошибки загрузки рекламы сохраняют код без описания SDK, описание доступно только при включённой диагностике. Флаг не гарантирует отключение собственных логов всех сторонних SDK.

Для проверки Firebase на Android явно разрешите тестовый сбор настройкой `firebase_analytics/debug_enabled=true` перед debug-экспортом (секция `[firebase_analytics]`, строка `debug_enabled=true` в `project.godot`). Примите новую редакцию документов в тестовой установке и включите DebugView:

```powershell
adb shell setprop debug.firebase.analytics.app com.trinarr.Hangman20
# После проверки:
adb shell setprop debug.firebase.analytics.app .none.
```

Отмечайте тестовый трафик фильтром разработчика в Google Analytics; настройку `firebase_analytics/debug_enabled` удаляйте после проверки. Без неё Android debug не отправляет события. Проверьте отсутствие Firebase до принятия документов, события прогресса, поздние/повторные рекламные callback, реальные ILRD value/currency для обоих форматов. Политики из `docs/` должны быть опубликованы по адресам приложения до выпуска версии с новой редакцией. Локальное изменение HTML не публикует GitHub Pages.

Для отчётов GA4 зарегистрируйте нужные параметры `placement`, `ad_format`, `stage_type`, `hint_type`, `game_mode`, `content_language`, `ui_language`, `outcome`, `source`, `purpose`, `currency`, `level_number` как event-scoped custom dimensions; `wait_ms`, `amount`, `completed`, `perfect`, `won_stages`, `total_stages` — как custom metrics по потребности отчёта. `amount` суммируйте отдельно по `currency`; суммирование монет с жизнями или подсказками не имеет смысла. В DebugView параметры доступны для первичной проверки до настройки отчётов. Не используйте отдельные имена событий для каждого уровня или рекламного запроса. Настройки консоли не создаются изменением клиентского кода.

Google Analytics доступен без оплаты в Spark; экономить общий объём событий ради отдельного Spark-пакета не требуется. Сохраняйте небольшой фиксированный набор имён, значения режима/исхода/назначения передавайте параметрами, не регистрируйте ID и seed как измерения. Основные лимиты сбора: 500 различных имён событий на пользователя приложения, 25 параметров на событие и 100 000 событий на пользователя в сутки; это ограничения Analytics, а не квота платных записей Firestore. Дедупликация UI и объединение одинаковых экономических операций одного сохранения сокращают шум без выборочного удаления результатов/дохода. Актуальные условия: [Firebase Analytics](https://firebase.google.com/products/analytics), [лимиты сбора GA4](https://support.google.com/analytics/answer/9267744).

**AppGallery из редактора.** После установки или замены Android-шаблона выполните обычную подготовку выше, включая `python tools/prepare_startup_android.py`. Откройте Project → Export → `Hangman 2.0 AppGallery`, проверьте version code и локальную подпись, выберите Export Project и снимите Export With Debug. Путь по умолчанию — `builds/wordtrials_appgallery.aab`. Эквивалентная команда для подготовленного проекта — `python tools/export_android.py --godot $godotExe --preset "Hangman 2.0 AppGallery" --output builds/wordtrials_appgallery.aab`.

Оставьте только `appgallery`. Эта метка выбирает оценку Huawei и канал сборки для аналитики. По ней плагин GodotAndroidYandexAds отмечает исходный release-манифест комментарием `godot-appgallery`. При сборке `bundleStandardRelease` подготовленный Gradle-шаблон переносит ресурсы в `base/assets/` без модуля `assetPackInstallTime`. Имя файла не влияет на выбор упаковки. Проверяйте AAB через `verify_release_export.py` с `--check-presets` и bundletool.

После изменения `project.godot`, плагинов или `export_presets.cfg` закройте и заново откройте Godot: уже открытый редактор может экспортировать прежние настройки и перезаписать обновлённый пресет. Включите плагин Release Guard и убедитесь, что доступны шесть пресетов, а runnable Android указывает на `Hangman 2.0 DEV Debug`. Выполните нужные [проверки проекта](TESTS.md) и разберите ошибки. Затем импортируйте ресурсы и создайте каталог сборок:

```powershell
$godotExe = 'C:/path/to/Godot.exe'
& $godotExe --headless --editor --import --path .
if ($LASTEXITCODE -ne 0) { throw 'Godot import failed' }
New-Item -ItemType Directory -Force builds
python tools/export_android.py --godot $godotExe --preset 'Hangman 2.0 DEV Debug' --debug --output 'builds/Hangman20_dev.apk'
# Прежняя debug-сборка с release package ID остаётся доступна:
python tools/export_android.py --godot $godotExe --preset 'Hangman 2.0 RuStore Debug' --debug --output 'builds/Hangman20_rustore_debug.apk'
if ($LASTEXITCODE -ne 0) { throw 'Android debug export failed' }
```

После каждого вызова проверяйте журнал и `$LASTEXITCODE`; при ошибке остановитесь. Скрипт проверяет наличие импортированных текстур билетов внутри APK/AAB. Если Android-запуск из открытого редактора пропустил новые ресурсы, дождитесь импорта в редакторе или пересоберите через команды выше. Для release сначала настройте собственный keystore и подпись в диалоге экспорта либо через поддерживаемые [переменные окружения](https://docs.godotengine.org/en/4.7/tutorials/export/exporting_for_android.html#environment-variables). Ключи и пароли храните вне Git и журналов; `export_credentials.cfg` и локальные `.env` игнорируются.

```powershell
python tools/export_android.py --godot $godotExe --preset 'Hangman 2.0 RuStore' --output 'builds/Hangman20_rustore.aab'
if ($LASTEXITCODE -ne 0) { throw 'Android release export failed' }
```

### Подпись AAB для RuStore

RuStore требует два файла: ZIP с зашифрованным закрытым ключом подписи приложения и PEM-сертификат открытого ключа загрузки. AAB подписывается ключом загрузки; APK для пользователей подписывает RuStore ключом приложения. Если приложение уже опубликовано, для ZIP используйте ключ прежних release APK, иначе обновление существующей установки не сохранит подпись. Не используйте debug-keystore. См. [инструкцию RuStore](https://www.rustore.ru/help/developers/publishing-and-verifying-apps/app-publication/new-version-app/upload-aab).

1. Скачайте `pepk.jar` из окна загрузки подписи в консоли RuStore. Скопируйте оттуда полную команду PEPK: значение `--encryptionkey` индивидуально, его нельзя брать из примера или другого магазина.
2. В команде замените `--keystore` на путь к существующему ключу приложения, `--alias` на его alias, а `--output` на путь к новому ZIP. Сохраните остальные параметры консоли, включая `--include-cert`. Пути с пробелами заключайте в кавычки; запускайте из каталога с `pepk.jar` либо задайте полный путь к JAR. Пароли вводите в запросах терминала, не в аргументах команды.
3. Для AAB подготовьте отдельный ключ загрузки и экспортируйте его открытый сертификат. Пример ниже использует новый файл; замените пути на собственные, вне репозитория. Если ключ загрузки уже есть, выполните только экспорт сертификата:

```powershell
& 'C:/path/to/jdk-17/bin/keytool.exe' -genkeypair -keystore 'C:/private-keys/rustore-upload.keystore' -alias upload -keyalg RSA -keysize 2048 -validity 10000
& 'C:/path/to/jdk-17/bin/keytool.exe' -exportcert -rfc -keystore 'C:/private-keys/rustore-upload.keystore' -alias upload -file 'C:/private-keys/rustore-upload.pem'
```

После каждой команды проверяйте `$LASTEXITCODE`. Сохраните резервные копии ключей и паролей. В release-пресете RuStore задайте keystore и alias **ключа загрузки**, затем соберите AAB командой выше. Настройки подписи храните в локальном `export_credentials.cfg` Godot либо поддерживаемых переменных окружения. Исходный ключ подписи APK сохраните отдельно для PEPK и прямых release APK.

4. В консоль RuStore загрузите новый ZIP из PEPK и PEM ключа загрузки. Передача ZIP передаёт RuStore закрытый ключ приложения в зашифрованном виде; проверьте выбранное приложение перед отправкой. После настройки подписи загрузите AAB, подписанный соответствующим PEM ключом загрузки. ZIP, keystore и пароли не добавляйте в Git; не публикуйте приложение до проверки сборки. Если version code уже использован, увеличьте его перед экспортом во всех связанных пресетах.

Для отдельной проверки ресурсов:

```powershell
& $godotExe --headless --path . --export-pack 'Hangman 2.0 RuStore' 'builds/Hangman20_release_resources.zip'
if ($LASTEXITCODE -ne 0) { throw 'PCK export failed' }
python tools/verify_release_export.py 'builds/Hangman20_release_resources.zip' --check-presets
if ($LASTEXITCODE -ne 0) { throw 'Release resource verification failed' }
```

Флаг `--check-presets` проверяет общие Android options пяти store-пресетов, их release-фильтры и отсутствие dev-features в release; для DEV — отдельный package ID/имя/APK, сохранение консоли и совпадение остальных options с Debug. Формат экспорта проверяется отдельно: AAB для release и APK для debug.

ZIP/PCK не заменяет APK/AAB и не подтверждает подключение Android SDK или рекламы. `verify_release_export.py` поддерживает ZIP ресурсов, APK и AAB, включая Godot assets в `assetPackInstallTime`. Для AAB укажите `--bundletool 'C:/path/to/bundletool-all.jar' --java 'C:/path/to/java.exe'`: проверяются ресурсы, структура bundle и базовый release-манифест без ранних providers. Подпись AAB и установку/запуск APK, полученных из него, проверяйте отдельно. Несколько `project.binary` в разных модулях отклоняются как неоднозначный пакет.

Если для распространения или проверки нужен release APK, создайте копию release-пресета `Hangman 2.0 RuStore` с именем `Hangman 2.0 RuStore APK`, выберите в ней формат APK и сохраните те же фильтры ресурсов, общие Android-параметры и release-подпись. Затем экспортируйте и проверьте APK:

```powershell
python tools/export_android.py --godot $godotExe --preset 'Hangman 2.0 RuStore APK' --output 'builds/Hangman20_rustore_release.apk'
if ($LASTEXITCODE -ne 0) { throw 'Android release APK export failed' }
python tools/verify_release_export.py 'builds/Hangman20_rustore_release.apk' --aapt 'C:/SDK/Android/build-tools/36.1.0/aapt.exe'
if ($LASTEXITCODE -ne 0) { throw 'Release APK verification failed' }
```

Путь к `aapt.exe` берите из установленного SDK. Проверка APK дополнительно запрещает `application-debuggable` и сверяет package ID.

## Содержимое экспорта

Фильтры задаёт `export_presets.cfg`, а не `.gitignore`. Исключены инструменты, документация разработки, редакторские каталоги и манифесты, локальные сборки/секреты, исходники Java и AAR как ресурсы игры. Нативный рекламный AAR подключается отдельно Android export plugin: release-вариант для release, debug-вариант для debug. Миграция контента и лицензионные уведомления явно включены; не удаляйте их вместе с редакторскими исходниками.

Release-пресет исключает `addons/dev-console/*` и `scripts/debug/*` до компиляции скриптов. `addons/release_guard/` включён только как плагин редактора: при release-экспорте удаляет из упакованных настроек autoload консоли/логгера, параметры dev-сервисов, настройки консоли и устаревшие demo-ID. Из экспортируемого JSON удаляются два тестовых поля турнира с сохранением полной точности остальных чисел. Исходные настройки и порядок игровых autoload сохраняются; плагин не записывает `project.godot`. Для параллельной отладочной установки с консолью используйте `Hangman 2.0 DEV Debug` и флаг `--debug`. Release Guard временно добавляет `DEV` также к локализованным launcher-именам, восстанавливая ProjectSettings после экспорта; исходный `project.godot` не меняется. Консоль открывается четырьмя быстрыми нажатиями в правом верхнем углу. Реклама сохраняет стандартный debug-режим с demo-ID. Firebase-сбор сохраняет текущую политику Debug: до согласия он выключен, а для отправки событий дополнительно нужен `firebase_analytics/debug_enabled=true`. Для DebugView DEV используйте `adb shell setprop debug.firebase.analytics.app com.trinarr.Hangman20.dev`; режим сборки и Firebase-проект — независимые настройки.

`verify_release_export.py` требует новую точку входа `Startup.tscn` и ресурсы загрузчика, читает фактический ZIP/APK, включая `project.binary`, ищет исходные и скомпилированные debug-файлы, проверяет autoload, кеш классов, назначения remap/import, обязательные runtime-данные и лицензии. Экспортный баланс сверяется с исходным за исключением удалённых debug-полей. Ошибка проверки блокирует приёмку артефакта, даже если Godot завершился с кодом 0.

При изменении фильтров проверьте реальный пакет: необходимые ресурсы доступны, служебные документы и секреты отсутствуют. Корневые README/AGENTS сами по себе не подтверждают включение или исключение из пакета. Размер исходных PNG и историческая экономия PCK не равны размеру текущего APK.

## Проверка на Android

На устройстве проверьте установку и запуск, оба языка, портретную адаптацию, сохранение/продолжение после перезапуска и выдачу наград. После изменения ресурсов проверьте шрифты, логотипы, сундук и иконки из экспортированной сборки.

Отдельно проверьте interstitial и rewarded-рекламу через нативный SDK, согласие и повторные/поздние сигналы награды. `yandex_ads.gd` выбирает боевые ID по placement в release, demo-ID — только в debug/editor; устаревшие demo-настройки из `project.godot` в release удаляются. Backend выбирает production RPC и обычный порог статистики, турнир использует release-длительность. Настольные mocks и проверка архива не подтверждают SDK на телефоне.

Для проверенной сборки фиксируйте commit, версию Godot, параметры шаблона/SDK, debug/release, устройство и результат. Пока такого отчёта нет, Android-экспорт на текущей версии остаётся непроверенным. Лицензии и уведомления перечислены в [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md).

## Конфиденциальность при выпуске единой медиации

Редакция документов 3 описывает сторонние рекламные сети и передачу рекламного выбора в медиацию. До выпуска опубликуйте обе страницы `docs/privacy-policy.html` и `docs/privacy-policy-en.html` по действующим адресам приложения. Принятие старой редакции не открывает рекламу и Firebase. При успешном принятии редакции 3 прежний положительный выбор персонализации сбрасывается, прежний отказ сохраняется; далее применяется существующая региональная модель. Ошибка сохранения откатывает и принятие, и рекламный выбор.

Проверьте декларации данных в используемых магазинах по фактическому составу адаптеров в итоговом APK/AAB: идентификаторы устройства, IP/приблизительный регион, взаимодействия с рекламой, назначение обработки и передача рекламным партнёрам. Описание только Yandex больше не покрывает всю медиацию. Для Google Ads сверяйте требования к форме согласия с менеджером и правилами выбранного магазина; наличие `setUserConsent` само по себе не подтверждает выполнение требований каждого партнёра. Не заявляйте отсутствие сбора данных всеми сторонними SDK на основании настроек Firebase: его рекламный ID и персонализация отключены отдельно.

На чистой тестовой установке подтвердите по Android Logcat отсутствие рекламной инициализации/запросов до принятия текущих документов и игрового разрешения рекламы. Экспортный плагин задаёт `com.yandex.mobile.ads.AUTOMATIC_SDK_INITIALIZATION=false` и удаляет startup providers Yandex/AppLovin/BidMachine/StartApp, сохраняя SDK и адаптеры. У Yandex 8.6.0 debug-проверка интеграции запускает статическую подготовку Pangle даже при этом флаге; используется ручной публичный initialize после игрового gate. Для myTarget добавляется `com.my.target.autoInitMode` с целым значением `0`, не boolean false. В готовом APK проверьте отсутствие этих четырёх providers и числовой тип metadata. Перед инициализацией должны передаваться выбранные `true`/`false`; повторите запуск и отзыв через настройки. При принятии новой редакции документов уже разблокированная реклама должна запуститься без перезапуска приложения даже с кешированным регионом/явным отказом от персонализации. Desktop fake bridge не подтверждает отсутствие ранней активности нативных SDK. На устройстве проверьте закрытие без награды, полный просмотр, поздние/повторные callback и Firebase `ad_impression` с фактическими `network.name`, доходом и валютой ILRD. Значение за показ не делите на 1000 и не заменяйте отсутствующие доход/сеть вымышленными значениями.

Обычный запуск через `Startup.tscn` рисует загрузочный экран со шкалой и процентами с первого кадра, затем отпускает `HomeStartupGate` и запускает фоновую загрузку Main и базы. При смене `HomeStartupGate.java` обновите шаблон через `python tools/prepare_startup_android.py` и пересоберите пакет. Нативное окно удаляется сразу в callback выхода. На Android 12 и новее холодный запуск начинается с системного окна с однотонным фоном и иконкой. На устройстве проверяйте переход от системного окна сразу к загрузочному экрану и дальше к первому слову или Home. Прямой запуск `Main.tscn` в редакторе обходит этот маршрут.
