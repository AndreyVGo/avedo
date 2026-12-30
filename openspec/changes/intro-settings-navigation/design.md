# Design: intro-settings-navigation

`RootView` хранит `@AvedoState settingsCategory: SetupView.SetupCategory = .general` и передаёт его в `SetupView(category:)` как `@Binding`. В `IntroView` кнопка «Настроить разделы» после закрытия окна знакомства постит `Notification.Name.avedoOpenSettingsSections`; `RootView` в `.onReceive` выставляет `settingsCategory = .sections` и вызывает `model.show(section: .setup)`. У кнопки добавлен идентификатор `intro-configure-sections`.
