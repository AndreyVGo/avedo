# Design: notes-mail-cache

`AvedoCacheFile.write` создаёт каталог `Application Support/Avedo` с 0700, пишет атомарно и выставляет файлу 0600.

«Заметки»: `notesCacheFileURL` (или `notes-cache.json`, только при наличии `store`). `readNotesCache` проверяет возраст ≤ 7 дней. В `loadNotes` перед `notesStore.load` при `!force` и `.notConnected` снимок раскладывается в `.connected` с `notesLoadedAt = дата снимка`; `notesLoading = true` до ответа JXA. `setNotesPicture` — единая точка: сортировка `modified desc, id asc`, запись снимка с `notesLoadedAt`. Ошибка чтения → `.notConnected`, снимок удаляется. `NotesView` при `.notConnected` и `notesLoading` показывает «Читаю заметки…».

«Почта»: `MailCacheFile { picture, loadedAt }` в `mail-cache.json` (0600). `startMailLoad` после памяти проверяет диск: `applyCachedMail` ставит `mailLink`, `mailLastLoaded = loadedAt`, `mailHydratedFromCache = true`, не трогая `knownMailIDs`. Если возраст < `mailCacheTTL` — возврат без JXA; иначе продолжается сетевой запрос, ошибка оставляет снимок со старой плашкой, кроме `needsAutomationSettings` — тогда снимок сбрасывается. Успешный `applyMailLoad` пишет снимок и сбрасывает флаг. `loadMail` при `!force` и `mailChecking` возвращает управление, чтобы не запускать второй JXA-запрос во время предзагрузки.
