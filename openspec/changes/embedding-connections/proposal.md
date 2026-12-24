# Proposal

## Why

Одного поля «Имя модели» недостаточно: пользователь не понимает, куда вводить адрес сервиса, нужен ли ключ и работает ли подключение. Нужно универсальное простое решение, где пользователь сам выбирает провайдера — локальный или облачный — и сразу проверяет связь.

## What Changes

- `EmbeddingProvider` расширен вариантами: **Ollama**, **LM Studio**, **OpenAI**, **Anthropic (Voyage AI)** и **другой OpenAI-совместимый API**. У Anthropic нет собственного API эмбеддингов, поэтому вариант подписан честно: Anthropic рекомендует Voyage AI.
- Для каждого провайдера есть адрес по умолчанию, модель по умолчанию и подсказка; адрес и модель можно изменить.
- В `settings.json` хранятся только провайдер, адрес и модель (`embeddingProvider`, `embeddingBaseURL`, `embeddingModel`). Ключ API хранится только в связке ключей macOS (`EmbeddingKeychain`), в файлы и git не попадает.
- В настройках появляется единая форма: провайдер, адрес, модель, ключ (скрыто для Ollama), «Сохранить ключ» и **«Проверить подключение»**. Проверка отправляет один короткий текст в выбранный сервис и показывает модель, размерность вектора и время ответа либо точную ошибку.
- Универсальный `EmbeddingHTTPClient` поддерживает три формата: Ollama `/api/embed`, OpenAI-совместимый `/embeddings` (OpenAI, LM Studio, свой API) и Voyage AI `/embeddings` с `input_type`.
- По-прежнему при обычном поиске, открытии и сохранении модель не вызывается; сетевой запрос происходит только по явной кнопке «Проверить подключение». Смысловая индексация и гибридный поиск — следующая волна.

## Capabilities

### Modified Capabilities

- `embedding-model`: расширен список провайдеров, добавлен базовый адрес, ключ вынесен в связку ключей, явная проверка подключения разрешена и документирована.

## Impact

- `DeskCore`: `EmbeddingProvider` (новые варианты, адреса/модели по умолчанию, `requiresKey`/`allowsKey`), `EmbeddingChoice.baseURL`/`resolvedBaseURL`/`resolvedModel`, `DeskModel.embeddingBaseURL`.
- `DeskData`: `EmbeddingClient.swift` (`EmbeddingHTTPClient`, `EmbeddingConfiguration`, `EmbeddingKeychain`), чтение/запись `embeddingBaseURL` в `settings.json`.
- `Desk`: настройки эмбеддингов с провайдером, адресом, моделью, ключом и проверкой подключения.
- Тесты: `EmbeddingClientTests` (Ollama, LM Studio, OpenAI, Voyage, ошибки HTTP, адрес с готовым endpoint); старые тесты выбора модели и `fastembed` сохранены.
- Вне рамок: фактическая векторизация и гибридный поиск.
