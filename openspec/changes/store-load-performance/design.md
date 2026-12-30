# Design: store-load-performance

В `FileAvedoStore.readCards` файлы из `markdownFiles` читаются в `DispatchQueue.concurrentPerform`; результаты складываются в `raw: [Data?]` и `failed: [Bool]` под `NSLock`. Затем последовательный проход в исходном порядке файлов: `fileReads += 1`, проверка ошибки, `writtenBytes[url.path] = data`, декодирование UTF-8, `AvedoMarkdown.parse`, `card(from:)`, проверка имени/id, ранжирование. Сортировка по `(order, id)` и возврат не изменились. `fileReads` отражает число обработанных файлов, `writtenBytes` содержит байты прочитанных файлов.
