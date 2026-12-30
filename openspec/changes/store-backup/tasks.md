# Tasks: store-backup

- [x] 1. `AvedoCore`: `StoreBackupSchema`, `StoreBackupManifest`, `StoreBackupPath` (zip-slip, symlink, `.env`/`data/`), `StoreBackupManifestValidator`, `StoreBackupNaming`, `ZipEntryList`; тесты на путях, manifest, именах и центральном каталоге ZIP.
  Проверка: `swift test --package-path app --filter 'StoreBackupPathTests|StoreBackupManifestValidatorTests|StoreBackupNamingTests|ZipEntryListTests'`.

- [x] 2. `AvedoData`: `StoreBackupService.export` через `/usr/bin/ditto`, копирование только разрешённых файлов, пустые `tasks/`/`decisions/`, `manifest.json`, проверка архива, атомарная запись; отказ пустому Store и пути внутрь Store; тесты на временных каталогах.
  Проверка: `swift test --package-path app --filter 'StoreBackupServiceTests'`; просмотр `StoreBackupService.swift`.

- [x] 3. `AvedoData`/`AvedoCore`: `StoreBackupService.restore` с проверкой путей и symlink до распаковки, manifest/файлов/размеров, `FileAvedoStore.load()`, резервной копией `Store-backup-...zip`, временным каталогом на том же томе, заменой с откатом; `AvedoModel.beginStoreRestore/finishStoreRestore/reloadFromStore`, `storeDirectory`; тесты на восстановлении, чужом архиве, zip-slip, нечитаемом Store и перезагрузке модели.
  Проверка: `swift test --package-path app --filter 'StoreBackupServiceTests|StoreBackupModelReloadTests'`; просмотр `AvedoModel+Persistence.swift`, `AvedoStore.swift`.

- [x] 4. «Настройки → Интеграции»: блок «Данные» с `store-export`, `store-restore`, `store-status`, `store-restart`, `NSSavePanel`/`NSOpenPanel` с ZIP, фоновые задачи, статусы и перезапуск при неудачной перезагрузке; локализация ru/en.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; просмотр `TodaySetup.swift`; `plutil -lint` ru/en и `diff` ключей.

- [x] 5. Полный прогон, OpenSpec и сборка бандла без запуска Avedo.
  Проверка: `env -u DEVELOPER_DIR swift build --package-path app`; `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app`; `openspec validate store-backup --strict --no-interactive`; `openspec validate --all`; `plutil -lint`; `app/scripts/package-avedo.sh`.

- [ ] 6. Ручной смоук владельца: экспортировать копию в ZIP, изменить задачу, восстановить копию — данные вернулись, рядом появился `Store-backup-...zip`, разделы актуальны; попробовать чужой или битый ZIP — текущие данные не меняются и видна ошибка; закрыть и открыть приложение после восстановления.
  Проверка: владелец открывает собранное приложение (запуск агентом не выполняется) и проверяет блок «Данные».
