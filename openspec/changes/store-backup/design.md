# Design: store-backup

## Формат копии

`app/Sources/AvedoCore/StoreBackup.swift` — чистые типы и проверки:

- `StoreBackupSchema` — версия схемы `1`, имена `Store`, `manifest.json`, маркер `settings.json`, лимиты manifest и числа файлов.
- `StoreBackupManifest` — `schemaVersion`, `createdAt`, `appVersion`, `[StoreBackupFile]` (`path`, `bytes`).
- `StoreBackupPath` — нормализация относительных путей: без `/` в начале, `..`, `.`, `\`, NUL и пустых компонентов; отдельно исключаются `.env*`, `.git`, `data/`, `.DS_Store`, `._*`, `__MACOSX`.
- `StoreBackupManifestValidator` — схема, непустой список, лимит, уникальные безопасные пути, неотрицательные размеры, обязательный `settings.json`.
- `StoreBackupNaming` — `Avedo-yyyy-MM-dd.zip` и `Store-backup-yyyy-MM-dd-HHmmss.zip`; часовой пояс передаётся параметром, тесты не зависят от машины.
- `ZipEntryList` — разбор центрального каталога ZIP: имена и признак Unix-symlink по external attributes. ZIP64 не поддерживается.

## Сервис

`app/Sources/AvedoData/StoreBackupService.swift` использует системный `/usr/bin/ditto` через `Process`:

- Экспорт: перечисляет файлы Store (`StoreBackupSnapshot`), отклоняет symlink и необычные файлы, копирует только разрешённые файлы в временный `Store/` (с пустыми `tasks/` и `decisions/`), пишет `manifest.json` с ISO8601-датой, собирает ZIP без `--keepParent` (корень архива — `manifest.json` и `Store/`), проверяет имена, пишет во временный `.tmp` рядом с выбранным путём и атомарно заменяет им существующий файл.
- Восстановление: разбирает имена ZIP до распаковки, отклоняет `../`, абсолютные пути и symlink; распаковывает во временный каталог; находит `manifest.json` в корне или в одной вложенной папке; проверяет manifest, набор файлов и размеры; читает Store через `FileAvedoStore.load()`, чтобы битый JSON/Markdown не заменил рабочие данные; делает `Store-backup-...zip` текущего Store; копирует новый Store в `.avedo-restore-...` на том же томе; заменяет каталог через перемещение с откатом при ошибке.
- Ошибки типизированы (`StoreBackupError`) и не содержат тел заметок или писем. UI показывает короткие локализованные причины.

## Модель и интерфейс

- `AvedoModel.storeDirectory` берёт каталог через `StoreDirectoryProviding` (реализует `FileAvedoStore`), не раскрывая `AvedoStoring`.
- `beginStoreRestore()` поднимает `persistSuppressed` и `storeRestoreInProgress`; пока флаг включён, `cards`/`people` не запускают Reminders/Contacts, а `persist()`/`persistPlace()` не пишут. Это не даёт старому снимку затереть восстановленные файлы.
- `reloadFromStore()` перечитывает snapshot и analytics, заменяет поля, сбрасывает undo и `lastSaved`; при ошибке оставляет модель заблокированной и просит перезапуск.
- `SetupView` в «Интеграции» показывает блок «Данные» (`store-export`, `store-restore`, `store-status`, `store-restart`), запускает сервис в `Task.detached`, показывает «Экспортирую…»/«Восстанавливаю…» и короткий результат. `NSSavePanel` предлагает `Avedo-<дата>.zip`; `NSOpenPanel` принимает только ZIP.

## Безопасность

- Сети нет; `ditto` только создаёт и распаковывает локальные ZIP.
- В копию не попадают `.env`, `.git`, `data/` и служебные файлы Finder; manifest не содержит тел и секретов.
- До замены проверяются пути, symlink, manifest, размеры и читаемость Store; текущий Store сохраняется отдельным ZIP; замена идёт перемещением каталогов с откатом.

## Ограничения

- ZIP64 не поддерживается: для Store с миллионами файлов или архивом больше 4 ГБ восстановление вернёт понятную ошибку.
- Если перечитать Store в работающей модели не удалось, приложение просит перезапуск и не пишет на диск до него.
