# Задачи

- [x] 1. Перевести `Info.plist` на боевую ленту: `SUFeedURL` = `https://github.com/AndreyVGo/avedo/releases/latest/download/appcast.xml`, новый `SUPublicEDKey`, `SUScheduledCheckInterval` 86400, версия 0.4.0 и номер сборки 7; убрать loopback-адрес и ключи спайка.
  Проверка: `plutil -lint app/Support/Info.plist`; `plutil -extract SUFeedURL raw app/Support/Info.plist`; `grep -R "127.0.0.1:8765\|SUEnableAutomaticChecks" app/Support` не находит совпадений.
- [x] 2. Сгенерировать боевой EdDSA-ключ Sparkle и положить приватный ключ вне репозитория с правами 0600; публичный ключ записать в `Info.plist`.
  Проверка: `stat -f '%Lp' "$HOME/Library/Application Support/Avedo/signing/sparkle-eddsa.key"` = 600; `app/.build/artifacts/sparkle/Sparkle/bin/generate_keys --account com.avedo.mac -p` совпадает с `SUPublicEDKey`; `git status` не содержит файла ключа.
- [x] 3. Добавить в `DeskCore` чистое состояние обновления: `UpdatePhase`, `UpdateAvailability` и `UpdatePreferences` с автообновлением по умолчанию и отметкой показанных заметок.
  Проверка: `swift test --package-path app --filter 'UpdatePhaseTests|UpdateAvailabilityTests|UpdatePreferencesTests'`.
- [x] 4. Добавить `PendingUpdateNotesStore` в `DeskData`: атомарная запись заметок с правами 0600, чтение битого файла как отсутствия и удаление после показа.
  Проверка: `swift test --package-path app --filter UpdateNotesStoreTests`.
- [x] 5. Поднять Sparkle через `AvedoUpdater` и собственный `AvedoUpdateUserDriver`: проверка раз в 24 часа и вручную; Avedo сам скачивает архив, хранит его между запусками в `Application Support/Avedo/updates` и передаёт Sparkle короткой локальной лентой только после кнопки установки; отмена, понятные ошибки, выход до кнопки не устанавливает обновление.
  Проверка: `swift build --package-path app`; просмотр `app/Sources/Desk/DeskUpdates.swift`, `DeskUpdateUserDriver.swift`, `UpdateDownloader.swift`, `UpdateFileServer.swift`; `swift test --package-path app --filter 'UpdateAppcastTests|UpdatePackageStoreTests|UpdateFileServerTests'`; полный `swift test --package-path app`.
- [x] 6. Добавить интерфейс: кнопка «Обновить» в шапке только при доступном обновлении с прогрессом и отменой, блок «Обновления» в «Настройки → О Avedo» (версия, статус, «Проверить обновления», «Автообновление», «Обновить и перезапустить») и пункт меню «Avedo → Проверить обновления…».
  Проверка: `swift build --package-path app`; просмотр `app/Sources/Desk/UpdateViews.swift`, `RootView.swift`, `TodaySetup.swift`, `DeskApp.swift`; строки есть в `ru` и `en` (`plutil -lint`).
- [x] 7. Сохранять заметки из appcast до установки и один раз показывать окно «Что изменилось» после запуска новой версии на языке `AppLanguage`, с разбором разделов `### English` и `### Русский` и отметкой показанной версии.
  Проверка: `swift test --package-path app --filter 'UpdateNotesTests|UpdateNotesStoreTests'`; просмотр `UpdateViews.swift` и `DeskUpdates.swift`.
- [x] 8. Отключать проверку обновлений для `--render-dir` и `AVEDO_UPDATE_DISABLED`.
  Проверка: `swift test --package-path app --filter UpdateAvailabilityTests`; просмотр `AvedoUpdater.start()` и `canCheckForUpdates`.
- [x] 9. Добавить релизный пайплайн: `release-avedo.sh` собирает пакет с `AVEDO_SIGN_IDENTITY="Avedo Local Signer"` и `AVEDO_RELEASE=1`, ZIP через `ditto -c -k --sequesterRsrc --keepParent`, DMG, `SHA256SUMS` и `appcast.xml` с EdDSA-подписью; заметки выпуска 0.4.0.
  Проверка: `zsh -n app/scripts/release-avedo.sh app/scripts/package-dmg.sh`; `AVEDO_RELEASE_DIR=app/.build/release-check AVEDO_SIGN_IDENTITY="Avedo Local Signer" app/scripts/release-avedo.sh` собирает ZIP, DMG, `SHA256SUMS` и `appcast.xml`, а `xmllint --noout appcast.xml` проходит.
- [x] 10. Обновить README, CHANGELOG и AGENTS: автообновление, ключ, релизный скрипт, версия 0.4.0 и образ `Avedo-0.4.0-macOS-arm64.dmg`.
  Проверка: просмотр `README.md`, `CHANGELOG.md`, `AGENTS.md`; `grep -R "спайк\|sparkle-spike\|127.0.0.1:8765" README.md AGENTS.md app/Sources app/Support` не находит следов спайка (локальная лента установки на 127.0.0.1 не относится к спайку и описана в тексте).
- [x] 11. Полный прогон тестов, сборка пакета и строгая проверка OpenSpec.
  Проверка: `swift test --package-path app`; `app/scripts/package-avedo.sh`; `openspec validate app-auto-update --strict --no-interactive`; `openspec validate --all`.
- [ ] 12. Ручной смоук автообновления: поставить 0.4.0 build 7 с боевым ключом, собрать обновление 0.4.0 build 8 с тем же `SUPublicEDKey`, поднять appcast и архив, обновить по кнопке; проверить сохранение DR, скачанный архив после перезапуска и установку без сети, окно «Что изменилось», отсутствие установки при выходе до кнопки. Первый прогон 0.4.0/7 → 0.4.0/8 нашёл замечания из задач 13–15 (окно до установки, остатки файлов в `updates/`); смоук повторяется после них.
  Проверка: ручной запуск владельцем; до проверки изменение не архивируется.
- [x] 13. Хранить в сохранённых заметках номер сборки и показывать окно «Что изменилось» только когда запущена та же сборка (версия + `CFBundleVersion`); не ставить отметку показанных и не удалять файл заметок, пока запущена другая сборка. Сравнение вынесено в `DeskCore` (`UpdateBuild`, `UpdateVersionComparison`, `UpdateLaunchPlanner`), отметка в `UpdatePreferences` хранится парой «версия/сборка».
  Проверка: `swift test --package-path app --filter 'UpdateLaunchTests|UpdatePreferencesTests|UpdateNotesTests|UpdateNotesStoreTests'`.
- [x] 14. Приводить `Application Support/Avedo/updates` к запущенной сборке при запуске: `AvedoUpdater.reconcileLaunchState()` удаляет установленный или старый архив с `pending-update.json`, показывает заметки своей сборки один раз и удаляет их, а архив и заметки более новой сборки оставляет; проверочные запуски окно не показывают.
  Проверка: `swift test --package-path app --filter UpdateLaunchReconciliationTests`.
- [x] 15. Повторить в тестах логику выхода до кнопки: при запуске старой сборки обновление не устанавливается, окно не показывается, заметки не помечаются показанными, а архив остаётся готовым.
  Проверка: `swift test --package-path app --filter UpdateLaunchReconciliationTests` (тесты `exitBeforeInstallDoesNotShowOrConsumeNotes`, `installedBuildShowsNotesOnceAndClearsUpdates`, `alreadyShownNotesAreClearedWithoutShowingWindow`, `disabledUpdaterLeavesNotesForRealLaunch`).
