# Tasks

- [x] 1.1 Расширить `EmbeddingProvider` (Ollama, LM Studio, OpenAI, Anthropic → Voyage AI, OpenAI-совместимый API), добавить адреса/модели по умолчанию и подсказки.
- [x] 1.2 Добавить `EmbeddingChoice.baseURL` и `DeskModel.embeddingBaseURL`, чтение/запись `embeddingBaseURL` в `settings.json` без миграции.
- [x] 1.3 Реализовать `EmbeddingHTTPClient` для Ollama, OpenAI-совместимых API и Voyage AI; `EmbeddingKeychain` для ключей в связке ключей macOS.
- [x] 1.4 Переделать форму эмбеддингов в настройках: провайдер, адрес, модель, ключ, «Сохранить ключ», «Проверить подключение», статус.
- [x] 1.5 Тесты `EmbeddingClientTests` для форматов запросов/ответов, ключей, ошибок и endpoint; полный `swift test` зелёный.
- [x] 1.6 Убрать автозаполнение адреса и модели; инструкцию перенести в кнопку «?» рядом с провайдером.
- [ ] 1.7 Следующая волна: векторная индексация заметок/писем/задач и гибридный поиск.
