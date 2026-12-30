# Spec Delta

## ADDED Requirements

### Requirement: Контракт и helper MCP

Пакет `mcp/shared` SHALL определять Sendable-контракт 13 инструментов в фиксированном порядке (`avedo_search`, `avedo_list_tasks`, `avedo_get_task`, `avedo_list_projects`, `avedo_get_project`, `avedo_list_companies`, `avedo_get_company`, `avedo_list_people`, `avedo_get_person`, `avedo_create_task`, `avedo_update_task`, `avedo_move_task`, `avedo_delete_task`) с JSON-схемами объектов (`additionalProperties: false`) и признаком `readOnly` (true у девяти инструментов чтения, false у четырёх write), версионированный JSON-lines протокол (`v: 1`) и POSIX-клиент локального Unix-socket API с проверкой владельца и прав сокета и токена. Исполняемый файл `avedo-mcp` из `mcp/modern` SHALL собираться на MCP Swift SDK 1.0.0 для macOS 15+, поддерживать запросы 2026-07-28 и handshake; исполняемый файл `avedo-mcp-legacy` из `mcp/legacy` SHALL собираться на MCP Swift SDK 0.12.1 (tools 6.0, macOS 13+) и поддерживать handshake. Оба helper SHALL отдавать `tools/list` в порядке контракта с корректными JSON-схемами, строить схемы и значения SDK строго через типизированные объекты (не подставлять JSON строкой), проксировать `tools/call` в локальный API, возвращать ошибки как `isError: true` и завершаться по EOF/stdin с кодом 0. Helper MUST NOT читать Store, заметки, почту или файлы настроек и MUST NOT содержать бизнес-логику или дублировать каталог инструментов.

#### Scenario: Каталог инструментов

- **WHEN** MCP-клиент запрашивает `tools/list` по протоколу 2026-07-28 (modern), после handshake (modern) или после handshake (legacy)
- **THEN** helper возвращает 13 инструментов в фиксированном порядке, у девяти инструментов чтения `readOnlyHint: true`, у `avedo_create_task`, `avedo_update_task`, `avedo_move_task` и `avedo_delete_task` — `readOnlyHint: false`, у всех схема `type: object`

#### Scenario: Вызов инструмента

- **WHEN** MCP-клиент вызывает `avedo_get_task` с `id` в modern или legacy helper
- **THEN** helper передаёт инструмент и аргументы в локальный API Avedo с токеном и возвращает JSON-результат в тексте и `structuredContent`

#### Scenario: Ошибка и EOF

- **WHEN** локальный API вернул структурированную ошибку, запрошен неизвестный инструмент или закрыт stdin
- **THEN** на ошибку helper отвечает `isError: true` с понятным текстом, а по EOF завершается с кодом 0

### Requirement: Локальный API Avedo

При включённом `mcpEnabled` приложение SHALL поднимать Unix domain socket в `~/Library/Application Support/Avedo/mcp.sock` с правами 0600 и случайный токен в `mcp.auth` с правами 0600; при выключенном MCP и после выхода сокет и токен MUST NOT существовать. Сервер SHALL принимать только соединения того же UID (`getpeereid`), проверять права файлов, версию протокола и токен, выполнять вызовы на главном акторе через `AvedoModel` и возвращать структурированные ошибки (`unauthorized`, `invalid_request`, `version_unsupported`, `unknown_tool`, `invalid_arguments`, `not_found`, `unavailable`, `internal_error`). Во время `storeRestoreInProgress` вызовы SHALL возвращать `unavailable`. Внешние порты, сеть и запись в Store MUST NOT использоваться.

#### Scenario: Выключенный MCP

- **WHEN** тумблер MCP выключен
- **THEN** файлов `mcp.sock` и `mcp.auth` нет, а helper возвращает понятную ошибку недоступности Avedo

#### Scenario: Включение и выключение

- **WHEN** владелец включает тумблер MCP, а затем выключает его
- **THEN** сокет и токен создаются с правами 0600, статус становится «Запущен · ожидает подключения», а после выключения файлы удаляются и статус «Не запущен»

#### Scenario: Неверный токен

- **WHEN** запрос пришёл с неверным токеном
- **THEN** сервер отвечает ошибкой `unauthorized` и не выполняет инструмент

### Requirement: Инструменты чтения и записи задач

Локальный API SHALL поддерживать чтение: поиск по задачам, проектам, компаниям, людям и решениям без заметок и почты, списки и карточки задач, проектов, компаний и людей с фильтрами, пагинацией и лимитами. Ответы SHALL не содержать тел заметок и писем, заметок/тем писем, путей Store, файловых путей артефактов, аватаров, секретов и настроек. Инструменты запуска команд, заметок и почты MUST NOT существовать; удаление задачи доступно только через `avedo_delete_task`. Некорректные аргументы, неизвестный инструмент и отсутствующий объект SHALL возвращать структурированную ошибку.

Запись задач SHALL быть доступна только через `avedo_create_task`, `avedo_update_task`, `avedo_move_task` и `avedo_delete_task` и только при включённом `mcpAllowTaskWrites`; при выключенном праве все четыре инструмента MUST возвращать ошибку `write_disabled` с понятным текстом и MUST NOT менять модель или Store. `avedo_create_task` SHALL принимать `title` (обязательное, 1–200 символов после trim), `description` (до 10000), `column` (`new`/`back`/`work`/`wait`/`done`, по умолчанию `new`), `quadrant` (1–4, по умолчанию 4), необязательные `parent_id` и `who`; `avedo_update_task` SHALL принимать `id` и необязательные `title`, `description`, `column`, `quadrant`, `parent_id` (`string` или `null`; отсутствие поля — не менять, `null`/пустая строка — убрать родителя). `avedo_move_task` SHALL принимать `id` и хотя бы одно из полей `column`, `quadrant`, `parent_id` (`string` или `null`; `null`/пустая строка — убрать родителя), не менять `title` и `description` и отклонять вызов без этих полей; `avedo_delete_task` SHALL принимать только `id`, удалять задачу, делать её подзадачи корнями и возвращать исходную удалённую задачу. Все четыре инструмента SHALL возвращать задачу в формате `avedo_get_task`, выполнять запись через `AvedoModel` на главном акторе с одной записью в Store и одним undo-шагом, не менять текущий раздел, выбранную карточку, выделение, `expanded`, `query`, `channelText` и не открывать окно задачи, уважать `storeRestoreInProgress` (`unavailable`). Валидация MUST отклонять пустое/слишком длинное название, недопустимый статус/квадрант, несуществующий `id`/родитель, родителя-саму задачу или потомка (как в `setTreeParent`), неизвестные аргументы; при ошибке карточка и Store MUST NOT меняться. `column: done` SHALL выставлять `closed`, выход из `done` SHALL снимать `closed`; несколько полей одного `update` или `move` SHALL давать одну запись и один undo-шаг.

#### Scenario: Поиск без заметок и почты

- **WHEN** MCP-клиент вызывает `avedo_search` с запросом, совпадающим с заметкой или письмом
- **THEN** в выдаче есть только группы задач, проектов, компаний, людей и решений, а групп заметок и писем нет

#### Scenario: Фильтр и пагинация задач

- **WHEN** MCP-клиент вызывает `avedo_list_tasks` со статусом, проектом, родителем, `offset` и `limit`
- **THEN** возвращаются только подходящие задачи, `total`, `offset`, `limit` и `has_more`, а `limit` вне 1–100 даёт `invalid_arguments`

#### Scenario: Запись выключена

- **WHEN** `mcpAllowTaskWrites` выключен, а MCP-клиент вызывает `avedo_create_task`, `avedo_update_task`, `avedo_move_task` или `avedo_delete_task`
- **THEN** возвращается ошибка `write_disabled`, а модель и Store не меняются

#### Scenario: Создание и изменение задачи

- **WHEN** `mcpAllowTaskWrites` включён, а MCP-клиент создаёт задачу со всеми полями и затем меняет название, описание, колонку, квадрант и родителя одним вызовом
- **THEN** созданная и обновлённая задача возвращаются в формате `avedo_get_task`, сохраняются в Store, отменяются одним шагом undo у update, а раздел, выделение, `query`, `channelText` и окно задачи не меняются

#### Scenario: Запрет цикла и невалидных аргументов

- **WHEN** MCP-клиент пытается сделать задачу родителем самой себя или потомка, указать несуществующий `id`/родитель либо недопустимый статус/квадрант/пустое название
- **THEN** возвращается структурированная ошибка (`invalid_arguments` или `not_found`), а карточка и Store остаются прежними

#### Scenario: Перенос задачи

- **WHEN** `mcpAllowTaskWrites` включён, а MCP-клиент переносит задачу в другую колонку, квадрант или к родителю либо вызывает перенос без этих полей, с циклом или несуществующим родителем
- **THEN** успешный перенос возвращает задачу в формате `avedo_get_task`, сохраняется в Store и отменяется одним шагом undo, не меняя название, описание, раздел, выделение, `expanded`, `query`, `channelText` и окно задачи; вызов без полей, с циклом или недопустимыми значениями даёт `invalid_arguments`, а несуществующий `id`/родитель — `not_found` без изменения карточки и Store

#### Scenario: Удаление задачи

- **WHEN** `mcpAllowTaskWrites` включён, а MCP-клиент удаляет задачу с подзадачами
- **THEN** возвращается исходная удалённая задача в формате `avedo_get_task`, подзадачи становятся корнями, запись в Store и один шаг undo возвращает задачу и её родителя, а раздел, выбранная карточка, выделение, `expanded`, `query`, `channelText` и окно задачи не меняются; неизвестный `id` даёт `not_found`, лишние аргументы — `invalid_arguments`

#### Scenario: Неизвестный инструмент

- **WHEN** MCP-клиент вызывает неизвестный инструмент, например `avedo_run_command`
- **THEN** возвращается ошибка `unknown_tool`, а модель и Store не меняются

### Requirement: Сборка и поставка helper

`app/scripts/package-avedo.sh` SHALL собирать `mcp/modern` в release через Xcode/Swift 6.2.3+ и копировать бинарник в `Avedo.app/Contents/Helpers/avedo-mcp`, а `mcp/legacy` — через Swift 6.0+ в `Avedo.app/Contents/Helpers/avedo-mcp-legacy`, подписывая оба helper одной identity с приложением. При `AVEDO_RELEASE=1` отсутствие любого из helper SHALL быть ошибкой; dev-сборка без подходящего тулчейна SHALL предупреждать и собирать доступные helper. Основной `app/Package.swift` и минимальная версия приложения 13.0 MUST NOT меняться; modern helper SHALL иметь minOS 15.0, legacy helper — minOS 13.0, оба MUST NOT тянуть сторонние dylib.

#### Scenario: Собранный бандл

- **WHEN** выполняется `app/scripts/package-avedo.sh`
- **THEN** в `Avedo.app/Contents/Helpers/avedo-mcp` и `.../avedo-mcp-legacy` лежат подписанные helper с minOS 15.0 и 13.0, приложение имеет minOS 13.0, а `codesign --verify --deep --strict` проходит

#### Scenario: Релиз без helper

- **WHEN** `AVEDO_RELEASE=1`, а хотя бы один helper не собрался
- **THEN** скрипт завершается с ошибкой и не создаёт релизный бандл
