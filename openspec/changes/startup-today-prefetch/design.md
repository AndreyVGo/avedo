# Design: startup-today-prefetch

`AvedoModel.startOnToday()` выставляет `place.section = .today`, сбрасывает выделение и сохраняет позицию. `AvedoApp.makeModel()` вызывает его после настройки хранилищ, если среди аргументов нет навигационных и `--render-dir`.

`AvedoModel.prefetchMail()` доступен вне раздела «Почта»: проверяет, что почтовый store подключён, кеш текущего ящика пуст и чтение не идёт, затем запускает существующий `startMailLoad` с origin `.prefetch`. Результат складывается в общий кеш и обновляет `mailLink`, поэтому переход в «Почту» сразу использует готовый снимок. В `AvedoApp` фоновая задача запускается в `Window.onAppear` через 350 мс, только без `--render-dir`.
