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
