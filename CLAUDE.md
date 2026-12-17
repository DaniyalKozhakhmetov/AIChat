# CLAUDE.md

Тестовое задание: iOS-приложение — чат с AI.
Правила в разделе «Требования» обязательны. Всё, что помечено **[предложение]**, — разумный выбор по умолчанию, его можно поменять.

## Требования (обязательно)

### Платформа и сборка
- Минимальная версия: **iOS 18.0** (`deploymentTarget: iOS: "18.0"`).
- Проект генерируется через **XcodeGen** из `project.yml`. Файл `.xcodeproj` руками не править и не коммитить — он генерируется.
- В корне репозитория лежит `Build.command`: двойной клик в Finder запускает `xcodegen generate`.
- Зависимости — **только через Swift Package Manager** (секция `packages:` в `project.yml`). CocoaPods, Carthage и вложенные бинарники запрещены.

### Чат
- Ответ AI отображается **динамически, по мере генерации** (streaming): текст дописывается в сообщение токен за токеном, без ожидания полного ответа.
- Состояние показывается в поле статуса с текстами:

| Состояние | Текст в поле |
|---|---|
| `idle` (новый/пустой чат) | `Добро пожаловать` |
| `thinking` (запрос отправлен, идёт генерация) | `Думаем` |
| `done` (ответ получен) | `Готово, ещё вопросы?` |
| `error` | Причина ошибки (например, `Ошибка: нет соединения с интернетом`) |

- При ошибке всегда выводить **причину**, понятную человеку (нет сети, таймаут, неверный ключ API, ответ сервера с кодом и сообщением и т. п.), а не общее «что-то пошло не так».

### Функции
- Текстовое поле для ввода вопроса.
- **Отправка** вопроса.
- **Остановка** генерации AI: прерывает стрим, уже полученный текст остаётся в сообщении, статус → `done`.
- **Повтор отправки**: повторно отправляет последний вопрос (после ошибки или остановки), заменяя неудачный/прерванный ответ.
- Во время генерации кнопка «Отправить» заменяется на «Стоп»; повторная отправка недоступна, пока идёт генерация.

### Сайдбар и история
- Сайдбар со списком чатов: выбор и переключение между чатами, создание нового чата.
- **История чатов сохраняется** между запусками приложения.
- Чат можно **удалить вручную** (свайп или контекстное меню в сайдбаре, с подтверждением).

## Предложения по реализации **[предложение]**
- UI: **SwiftUI**, `NavigationSplitView` (сайдбар + экран чата).
- Архитектура: MVVM, `@Observable` (Observation), Swift Concurrency (`async/await`, `Task` для генерации; стоп = `task.cancel()`).
- Хранение истории: **SwiftData** (`Chat`, `Message`), без внешних зависимостей.
- AI API: сервис за протоколом `AIService` с методом, возвращающим `AsyncThrowingStream<String, Error>`. Реализация — через `URLSession.bytes(for:)` и разбор SSE. Конкретный провайдер и модель выбираются отдельно.
- Ключ API не хардкодить и не коммитить: `Secrets.xcconfig` в `.gitignore`, пример — `Secrets.example.xcconfig`.
- Внешних пакетов по умолчанию нет; если понадобятся — только SPM.

## Структура проекта **[предложение]**
```
.
├── Build.command
├── project.yml
├── CLAUDE.md
├── Secrets.example.xcconfig
├── AIChat/
│   ├── App/            # AIChatApp.swift, точка входа, ModelContainer
│   ├── Models/         # Chat, Message (SwiftData), ChatStatus
│   ├── Services/       # AIService (протокол), реализация со streaming
│   ├── ViewModels/     # ChatViewModel: отправка, стоп, повтор, статус
│   ├── Views/          # SidebarView, ChatView, MessageRow, InputBar, StatusField
│   └── Resources/      # Assets, Info.plist
└── AIChatTests/
```

Статус удобно описать одним enum:
```swift
enum ChatStatus: Equatable {
    case idle, thinking, done
    case error(String)

    var text: String {
        switch self {
        case .idle: "Добро пожаловать"
        case .thinking: "Думаем"
        case .done: "Готово, ещё вопросы?"
        case .error(let reason): "Ошибка: \(reason)"
        }
    }
}
```

## Сборка

### Build.command
```bash
#!/bin/bash
# Двойной клик в Finder: генерирует Xcode-проект через XcodeGen.
cd "$(dirname "$0")" || exit 1
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "XcodeGen не найден. Установите: brew install xcodegen"
  read -n 1 -s -r -p "Нажмите любую клавишу для выхода..."
  exit 1
fi

xcodegen generate && echo "Готово: проект сгенерирован."
```
- Файл должен быть исполняемым: `chmod +x Build.command`.
- Чтобы бит сохранился в git: `git update-index --chmod=+x Build.command`.
- `PATH` выставляется явно, потому что при запуске из Finder Homebrew может быть не в `PATH`.

### project.yml (минимальный каркас) **[предложение]**
```yaml
name: AIChat
options:
  bundleIdPrefix: com.example
  deploymentTarget:
    iOS: "18.0"
packages: {}            # только Swift Packages
targets:
  AIChat:
    type: application
    platform: iOS
    sources: [AIChat]
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.example.aichat
        SWIFT_VERSION: "6.0"
  AIChatTests:
    type: bundle.unit-test
    platform: iOS
    sources: [AIChatTests]
    dependencies:
      - target: AIChat
```

### Порядок работы
1. Двойной клик по `Build.command` (или `./Build.command` в терминале).
2. Открыть `AIChat.xcodeproj`, выбрать симулятор с iOS 18+, Run.
3. После добавления/удаления файлов или изменения `project.yml` — снова запустить `Build.command`.

## Правила для агента
- Не добавлять функции сверх требований без запроса.
- Новые файлы класть в существующие папки `AIChat/...`; после изменения структуры перегенерировать проект.
- Не коммитить `*.xcodeproj`, `Secrets.xcconfig`, `DerivedData`.
- Тексты статусов — строго как в таблице выше.
- Любая ошибка сети/API должна дойти до поля статуса с причиной; не глотать ошибки.
- Отмена (`CancellationError`) при нажатии «Стоп» — это не ошибка: статус `done`, не `error`.
- Покрыть тестами `ChatViewModel`: переходы статусов, стоп, повтор, обработку ошибок (с мок-реализацией `AIService`).
