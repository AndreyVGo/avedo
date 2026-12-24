# Design: app-localization

## Строки

- Ключ — точная русская строка из исходника (включая регистр и пунктуацию). SwiftUI `Text`/`Button`/`Label`/`Picker` с `LocalizedStringKey` локализуются системой автоматически.
- Динамические строки моделей и `return`-строки вьюх оборачиваются в `deskLocalized(_ key: String)` (`DeskCore/Localization.swift`): `Bundle.main.localizedString(forKey:value:table:)`. В тестах и при отсутствии перевода возвращается ключ.
- `Localizable.strings` лежат в `app/Support/Localization/ru.lproj` и `en.lproj`; сборка приложения копирует их в `Contents/Resources`, откуда их читает `Bundle.main`.

## Переключение языка

`AppLanguage` содержит только `ru` и `en`. При первом запуске `prepareForLaunch()` определяет язык по системе: `ru`/`ru-*` → русский, всё остальное (включая неподдерживаемые языки) → английский; результат сохраняется в `UserDefaults` ключом `avedo.language`, а `AppleLanguages` приводится к нему, чтобы macOS не выбирала русский из `CFBundleDevelopmentRegion` для неподдерживаемых языков. При выборе в настройках `avedo.language` и `AppleLanguages` обновляются; показывается предупреждение с кнопками «Перезапустить Avedo» и «Позже»; `AppLanguage.relaunch()` открывает новый экземпляр `Bundle.main.bundleURL` через `NSWorkspace` и завершает текущий. В тестовом рендере с аргументом `-AppleLanguages` автоприменение пропускается.

## Формат и проверка

`plutil -lint` для `.strings`; рендер с `-AppleLanguages '(en)'` даёт английские экраны, без аргумента — русские. Тесты с `deskLocalized` при запуске из тест-раннера видят русский ключ, поэтому существующие ожидания не ломаются.
