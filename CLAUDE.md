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
- AI API: сервис за протоколом `AIService` с методом, возвращающим `AsyncThrowingStream<String, Error>`. Реализация — через `URLSession.bytes(for:)` и разбор SSE.
- Провайдеры переключаются глобально, меню «провайдер · модель» в шапке чата (`ModelPicker`), выбор (`ModelSelection`) хранится в UserDefaults. `ProviderRouter: AIService` на каждый запрос берёт текущий выбор и отдаёт работу `GeminiService` / `GroqService` / `OpenRouterService` / `AnthropicService`; начатый поток остаётся у прежнего провайдера, во время генерации меню недоступно.
  - **Gemini** (по умолчанию, `gemini-3.8-flash`): `…/v1beta/models/{model}:streamGenerateContent?alt=sse`, заголовок `x-goog-api-key`.
  - **Groq** (`groq/compound`, `llama-3.1-8b-instant`): OpenAI-совместимый `https://api.groq.com/openai/v1/chat/completions`, `stream: true`, конец потока `data: [DONE]`.
  - **OpenRouter** — только бесплатные модели (`:free`): `google/gemma-4-26b-a4b-it:free`, `z-ai/glm-5.3:free`, `nvidia/nemotron-3.5-lightning:free`, `nvidia/nemotron-3.5-super-vl:free`. Тот же формат, `https://openrouter.ai/api/v1/chat/completions`. Общий для Groq и OpenRouter код — `ChatCompletionsSSE` (у OpenRouter `error.code` — число, строки `: OPENROUTER PROCESSING` пропускаются).
  - **Anthropic** — «в работе»: виден в меню серым, выбрать нельзя. Код `AnthropicService` сохранён (`claude-opus-5-5`, `anthropic-version: 2026-10-21`, `anthropic-beta: server-side-fallback-2026-07-01`, `fallbacks: "default"`); чтобы включить, достаточно `AIProvider.isAvailable`.
  - Общая часть (HTTP, SSE по строкам, отмена, обрыв без признака конца) — `SSEStreamer`; у провайдера только сборка запроса, разбор строки и перевод HTTP-ошибок в `AIServiceError`. Новый провайдер — новый сервис, случай в `AIProvider` и в `ProviderRouter.service(for:)`.
- Ключи попадают в приложение так: `Secrets.xcconfig` (`GEMINI_API_KEY`, `GROQ_API_KEY`, `OPENROUTER_API_KEY`, `ANTHROPIC_API_KEY`) → фаза сборки «Obfuscate API key» в `project.yml` генерирует `AIChat/Services/ObfuscatedKey+Keys.generated.swift` (в `.gitignore`) с `ObfuscatedKey.gemini/.groq/.openRouter/.anthropic` (XOR со случайной солью, открытым текстом ключей нет ни в Info.plist, ни в бинарнике) → `APIKeys.fromBuild()`. Обфускация защищает только от поверхностного просмотра, не от реверса. Ключ внутри приложения допустим только для тестового задания; в продакшене запросы идут через свой сервер. Если ключ не задан, статус называет переменную, которую нужно заполнить.
- Строки SSE разбираются по одной: каждое событие Anthropic — одна строка `data: {json}`, а `AsyncBytes.lines` пропускает пустые строки-разделители.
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
│   │                   # ChatStore: создание/удаление чатов, ViewModel по id чата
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

pause() {
  read -n 1 -s -r -p "Нажмите любую клавишу для выхода..."
  echo
}

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "XcodeGen не найден. Установите: brew install xcodegen"
  pause
  exit 1
fi

# project.yml ссылается на Secrets.xcconfig, поэтому файл должен существовать.
if [ ! -f Secrets.xcconfig ]; then
  cp Secrets.example.xcconfig Secrets.xcconfig
  echo "Создан Secrets.xcconfig из примера. Впишите в него GEMINI_API_KEY, GROQ_API_KEY и OPENROUTER_API_KEY."
fi

if xcodegen generate; then
  echo "Готово: проект сгенерирован."
else
  echo "Ошибка: xcodegen generate завершился с ошибкой."
  pause
  exit 1
fi
```
- Файл должен быть исполняемым: `chmod +x Build.command`.
- Чтобы бит сохранился в git: `git update-index --chmod=+x Build.command`.
- `PATH` выставляется явно, потому что при запуске из Finder Homebrew может быть не в `PATH`.

### project.yml (минимальный каркас) **[предложение]**
Актуальная версия лежит в корне: там же `configFiles` для `Secrets.xcconfig`, `INFOPLIST_FILE` и схема с тестами.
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
1. Двойной клик по `Build.command` (или `./Build.command` в терминале). При первом запуске он создаст `Secrets.xcconfig` — впишите туда `GEMINI_API_KEY`, `GROQ_API_KEY` и `OPENROUTER_API_KEY`.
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
