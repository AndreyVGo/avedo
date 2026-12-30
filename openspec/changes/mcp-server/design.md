# Design: mcp-server

## Пакеты MCP

`mcp/shared` (`AvedoMCPShared`, tools 6.0, macOS 13):

- `ToolContract.swift` — `MCPToolDefinition` (с признаком `readOnly`) и `AvedoMCPTools.catalog` с фиксированным порядком: `avedo_search`, `avedo_list_tasks`, `avedo_get_task`, `avedo_list_projects`, `avedo_get_project`, `avedo_list_companies`, `avedo_get_company`, `avedo_list_people`, `avedo_get_person`, `avedo_create_task`, `avedo_update_task`, `avedo_move_task`, `avedo_delete_task`; схемы — JSON-строки с `"type": "object"`, `additionalProperties: false`; у `avedo_update_task` и `avedo_move_task` `parent_id` имеет тип `["string", "null"]`, а `avedo_move_task` требует хотя бы одно из полей `column`/`quadrant`/`parent_id` (`anyOf` + `minProperties: 2`).
- `WireProtocol.swift` — `MCPJSONValue` (Sendable/Codable), `MCPWireRequest`/`MCPWireResponse` (`v: 1`, `id`, `method` = `ping`/`call`, `token`, `tool`, `arguments`, `ok`, `result`, `error { code, message }`), кодирование JSON-строк с `sortedKeys` и без экранирования слэшей.
- `LocalAPIClient.swift` — `MCPPaths` (`~/Library/Application Support/Avedo`, override `AVEDO_MCP_DIR` для тестов), `MCPClientError` с кодами и текстами, `MCPLocalAPIClient`: проверка `stat` сокета и токена (тип, `st_uid == getuid()`, права `& 0o077 == 0`), одно подключение на запрос, `SO_RCVTIMEO/SO_SNDTIMEO`, `SO_NOSIGPIPE`, лимит 1 MiB, сопоставление ответа по `id` и версии.

`mcp/modern` (tools 6.2.3, macOS 15, swift-sdk exact 1.0.0):

- `Sources/avedo-mcp/main.swift` — `Server(name: "avedo-mcp", version: "1.0.0")`, для каждого элемента каталога `addTool(Tool(... inputSchema: Value ... annotations: ...))`: для read-only — `[.readOnly, .nonDestructive, .idempotent, .closedWorld]`, для write — `[.readOnly(false), .nonDestructive, .idempotent(false), .closedWorld]`; обработчик кодирует аргументы `[String: Value]` в JSON, вызывает `MCPLocalAPIClient.call` в `Task.detached`, возвращает `CallTool.Result` с JSON-текстом и `structuredContent`, ошибки — `.text(..., isError: true)`.
- `StdioTransport` + `waitUntilFinished()`: нормальный EOF/stdin завершает процесс с кодом 0, ошибка запуска пишется в stderr и даёт код 1.
- `mcp/scripts/test-helper.py` проверяет оба протокола (2026-07-28 и handshake 2025-11-25) против фальшивого Unix-socket сервера, порядок инструментов, проксирование, `isError`, выход по EOF.

`mcp/legacy` (tools 6.0, macOS 13, swift-sdk exact 0.12.1):

- `Sources/avedo-mcp-legacy/main.swift` — `Server(name:version:capabilities: .init(tools: .init(listChanged: false)))`, ручные `withMethodHandler(ListTools.self)` и `withMethodHandler(CallTool.self)`. Схемы из `AvedoMCPTools.catalog` разбираются в `MCPJSONValue` и строго переводятся в `Value` SDK через `.object`/`.array`/скаляры, без подстановки JSON строкой; инструменты отдаются в порядке каталога с `readOnlyHint: definition.readOnly`, `destructiveHint: false`, `idempotentHint: definition.readOnly`, `openWorldHint: false`. Неизвестный инструмент и ошибки локального API возвращаются как `isError: true`; результат содержит JSON-текст и `structuredContent`. `StdioTransport` + `await server.waitUntilCompleted()`: EOF/stdin даёт код 0, ошибка запуска — код 1.
- `mcp/scripts/test-legacy-helper.py` проверяет handshake-протокол против фальшивого Unix-socket сервера: `initialize`, порядок `tools/list` и схемы, проксирование `tools/call`, `isError` для ошибки API и неизвестного инструмента, недоступный Avedo, выход по EOF с кодом 0.

## Локальный API Avedo

`app/Sources/AvedoCore/MCPLocalAPIServer.swift`:

- Каталог по умолчанию `~/Library/Application Support/Avedo` (создаётся 0700). Токен — 32 случайных байта hex, файл `mcp.token` пишется через `open(..., 0600)` и `fchmod(0600)`. Сокет `mcp.sock` — `AF_UNIX/SOCK_STREAM`, после `bind` `chmod 0600`, `listen(16)`, неблокирующий `accept` через `DispatchSourceRead`.
- Для каждого подключения: `getpeereid` и сверка UID с `getuid()`, таймауты 5 с, `SO_NOSIGPIPE`, чтение одной JSON-строки до 1 MiB, проверка `v == 1`, сравнение токена за постоянное время, `ping` отвечает `{status: ok, version: 1}`, `call` передаёт `MCPAPIRequest` в `handler`.
- `handler` в `AvedoMCPController` уходит на главный актор через `MainActor.run { model.mcpHandle(request) }`; ответы больше 4 MiB заменяются структурированной ошибкой.
- `AvedoMCPController` (`@MainActor`) подписан на `model.$mcpEnabled` (без первого события), при `attach` применяет текущее значение. Включение создаёт сервер и ставит `mcpStatus = .running` или `.error(...)`; выключение и `stop()` останавливают сервер, удаляют сокет и токен, ставят `.off`. В `AvedoAppDelegate.applicationShouldTerminate` вызывается `stop()`. При `--render-dir` контроллер не подключается.
- `AvedoModel` не создаёт сокет сам: только тумблер, сохранение в `settings.json` и `mcpStatus`; при выключенном MCP файлов сокета/токена нет.

## Протокол и ошибки

Запрос: `{"v":1,"id":"<uuid>","method":"call","tool":"avedo_...","arguments":{...},"token":"..."}`. Ответ: `{"v":1,"id":"...","ok":true,"result":{...}}` или `{"v":1,"id":"...","ok":false,"error":{"code":"...","message":"..."}}`. Коды: `unauthorized`, `invalid_request`, `version_unsupported`, `unknown_tool`, `invalid_arguments`, `not_found`, `unavailable`, `internal_error`. Helper переводит `unauthorized` и остальные ошибки в `isError: true` с понятным текстом; отсутствие сокета/токена даёт «Avedo недоступен…».

## Инструменты и данные

`app/Sources/AvedoCore/MCPTools.swift` — `AvedoModel.mcpHandle` и чистые сборщики ответов:

- `avedo_search` — `GlobalSearchLexicon` по задачам, проектам, компаниям, людям и решениям; заметки и письма не входят; `kinds`, `limit` 1–20 (по умолчанию 8) на вид; группы в порядке task → project → company → person → decision.
- `avedo_list_tasks` — фильтры `status` (`new/back/work/wait/done/open/closed`), `project` (ветка project/contract по имени), `parent_id` (пустая строка — корень), `query`, `offset`, `limit` 1–100; ответ `items` (id, title, column, quadrant, parent_id, closed, needs_triage, who, comments), `total`, `offset`, `limit`, `has_more`.
- `avedo_get_task` — описание, колонка, квадрант, родитель, ветки, пользовательские поля с названием и видом, счётчик комментариев и связи только идентификаторами (`mail`, `letters`, `notes`, `artifacts`) без тем писем, заголовков заметок и путей.
- `avedo_list_projects` / `avedo_get_project` — плоский обход дерева `contracts` в документном порядке, фильтры `query/kind/parent_id`, участники с разрешёнными именами и ролями, прямые дети, id артефактов.
- `avedo_list_companies` / `avedo_get_company` — фильтры `query/kind`, поля справочника (без аватара), связанные люди и проекты в `get`.
- `avedo_list_people` / `avedo_get_person` — фильтры `query/kind/company_id`, поля контакта (без аватара), компания по id/названию.
- Во время `storeRestoreInProgress` любой вызов возвращает `unavailable`.
- `avedo_create_task`, `avedo_update_task`, `avedo_move_task` и `avedo_delete_task` проверяют `mcpAllowTaskWrites`: при выключенном праве возвращается `write_disabled` с понятным текстом. Валидация: `title` 1–200 после trim, `description` до 10000, `column` из `new/back/work/wait/done`, `quadrant` 1–4, неизвестные аргументы отклоняются, `id`/`parent_id` должны существовать (`not_found`), родитель не сама задача и не потомок (`invalid_arguments`, как в `setTreeParent`); при ошибке карточка и Store не меняются. Создание идёт через `AvedoModel.createTask(title:...)` без перехода/окна, изменение — одним `updateCard` (одна запись и один undo-шаг); `column: done` ставит `closed`, выход из `done` снимает `closed`; `parent_id: null` или пустая строка убирает родителя, отсутствие поля его не меняет. `avedo_move_task` требует хотя бы одно из полей `column`/`quadrant`/`parent_id`, не меняет `title`/`description` и UI-состояние, делает один `updateCard`; `avedo_delete_task` принимает только `id`, удаляет карточку, делает детей корнями, пишет Store один раз без изменения раздела, выбранной карточки, выделения, `expanded`, `query`, `channelText` и окна задачи и возвращает исходный payload удалённой задачи; undo возвращает задачу и её родителя. Ответ — `mcpTaskPayload` в формате `avedo_get_task`.

## Настройки и упаковка

- `AvedoSettings.mcpEnabled` и `AvedoSettings.mcpAllowTaskWrites` (default false), `FileAvedoStore` читает `?? false` и пишет `true` только при включении; `AvedoModel.mcpEnabled`/`mcpAllowTaskWrites` сохраняют через `persistPlace`, `snapshot`/`reloadFromStore` переносят поля. `mcpAllowTaskWrites` не влияет на жизненный цикл сокета.
- `MCPConfiguration` строит пути обоих helper (`Helper.modern` → `Bundle.main.bundleURL/Contents/Helpers/avedo-mcp`, `Helper.legacy` → `.../avedo-mcp-legacy`), JSON `{"mcpServers":{"avedo":{"command":"...","args":[]}}}` для выбранного варианта, метки/идентификаторы вариантов и признак доступности по мажорной версии macOS (modern — 15+, legacy — 13+).
- `TodaySetup.mcpSettingsSection` в «Интеграции» на всех поддерживаемых macOS показывает `Toggle` (`mcp-enabled`), статус `mcp-status` из `MCPServerStatus.title`, `Toggle` «Разрешить изменение задач» (`mcp-allow-task-writes`, недоступен при выключенном MCP) с коротким статусом `mcp-task-writes-status` («Только чтение» / «Изменение задач разрешено») и два варианта подключения: «Современный · macOS 15+» (`mcp-variant-modern`, кнопка `mcp-copy-config`) и «Совместимый · macOS 13+» (`mcp-variant-legacy`, кнопка `mcp-copy-legacy-config`). На macOS 13–14 строка modern показывает «Требуется macOS 15», а кнопка modern недоступна; legacy доступен; на 15+ доступны оба. Автоматический выбор не делается.
- `package-avedo.sh`: собирает `mcp/modern` (при наличии Xcode — тулчейном Xcode, иначе `swift build`) и `mcp/legacy` отдельно, копирует бинарники в `Contents/Helpers/avedo-mcp` и `Contents/Helpers/avedo-mcp-legacy`, подписывает оба той же identity с идентификаторами `<bundle-id>.mcp-helper` и `<bundle-id>.mcp-helper-legacy` до подписи приложения; в dev при неудаче любого — предупреждение и сборка того, что получилось; при `AVEDO_RELEASE=1` отсутствие любого helper — выход с ошибкой.

## Тесты

- `mcp/shared`: каталог/порядок/схемы 13 инструментов, `readOnly`-признаки, схемы write-инструментов (обязательные поля, границы, `parent_id: string|null`, `anyOf`/`minProperties` у move), кодирование протокола, отсутствие сокета, права токена, вызов фальшивого сокета с токеном, `unauthorized`.
- `AvedoCoreTests/MCPToolTests`: поиск только разрешённых видов, фильтры/пагинация/лимиты задач, карточка без тем/заголовков заметок, проекты/компании/люди, структурированные ошибки, `storeRestoreInProgress`, настройка по умолчанию, JSON конфигурации обоих helper, метки/доступность вариантов.
- `AvedoCoreTests/MCPWriteTests`: запись выключена/включена (`write_disabled`), create со всеми полями и дефолтами, update title/description/column/quadrant/parent (null/пустая строка), move column/quadrant/parent (done/closed, null/пустая строка, запрет вызова без полей, цикла и отсутствующих ссылок), delete (дети становятся корнями, payload, undo возвращает задачу и родителя, запись/перезагрузка Store), notFound/invalid args, одна запись/один undo-шаг, undo создания, неизменность места/выделения/`expanded`/`query`/`channelText`/окна, `storeRestoreInProgress`, `setTitle`.
- `AvedoCoreTests/MCPLocalAPITests`: выключенный MCP не создаёт файлов; включение создаёт сокет/токен 0600, `ping`, `call`, неверный токен, неизвестный инструмент, выключение и `stop()` удаляют файлы.
- `AvedoDataTests/MCPPersistTests`: `mcpEnabled` и `mcpAllowTaskWrites` в `settings.json` пишутся только при `true` и читаются обратно.
- `AvedoTests/MCPLocalizationTests`: метки и строки блока MCP, включая «Разрешить изменение задач» и статусы записи, есть в ru/en `Localizable.strings`.
- `mcp/scripts/test-helper.py`: сквозной stdio-тест modern helper (2026-07-28, handshake, ошибки, EOF).
- `mcp/scripts/test-legacy-helper.py`: сквозной stdio-тест legacy helper (handshake, порядок, ошибки, EOF).
