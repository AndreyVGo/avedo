# Tasks: notes-mail-cache

- [x] 1. `AvedoCacheFile` 0700/0600; `Codable` для DTO заметок/почты.
- [x] 2. `notes-cache.json`: гидрация, single-flight, `notesLoadedAt` снимка, 7 дней, единая точка записи, сброс при ошибке, индикатор загрузки.
- [x] 3. `mail-cache.json`: гидрация без `knownMailIDs`, `mailLastLoaded` снимка, TTL 180 с, фоновое обновление, сброс при отказе автоматизации, защита от второго JXA при предзагрузке.
- [x] 4. Тесты `MailTests`, `NotesTests`, сборка, замеры.
- [x] 5. Тест «открытие Почты во время предзагрузки не запускает второй JXA-запрос» и тест гидрации Notes/Mail с явными `*CacheFileURL` добавлены в `MailTests`/`NotesTests`.
