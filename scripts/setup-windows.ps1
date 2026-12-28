# Интерактивный помощник для Windows: создаёт НОВЫЙ публичный репозиторий GitHub
# и отправляет в него проект.
# Не запускает локальную сборку, не использует Apple ID и секреты,
# не меняет глобальный git config и системные настройки.
$ErrorActionPreference = "Stop"

$RootDir = Split-Path -Parent $PSScriptRoot
Set-Location $RootDir

function Stop-WithError {
    param([string]$Message)
    Write-Host ""
    Write-Host "ОШИБКА: $Message" -ForegroundColor Red
    exit 1
}

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Stop-WithError "Git не найден. Установите Git for Windows (winget install --id Git.Git -e) и перезапустите PowerShell."
}
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    Stop-WithError "GitHub CLI (gh) не найден. Установите: winget install --id GitHub.cli -e, затем перезапустите PowerShell."
}

if (Test-Path -LiteralPath ".git") {
    Stop-WithError "В папке проекта уже есть каталог .git. Скрипт намеренно не трогает существующий репозиторий. Используйте свежую копию проекта без .git или работайте с существующим репозиторием вручную."
}

$authOutput = & gh auth status 2>&1
$authExit = $LASTEXITCODE
$authText = ($authOutput | Out-String)

if ($authExit -ne 0) {
    Write-Host "Вход в GitHub не выполнен. Запускаю вход через браузер (gh auth login --web --git-protocol https --scopes workflow)..."
    & gh auth login --hostname github.com --web --git-protocol https --scopes workflow
    if ($LASTEXITCODE -ne 0) {
        Stop-WithError "gh auth login завершился с ошибкой. Повторите вход вручную и запустите скрипт снова."
    }
} elseif ($authText -notmatch "workflow") {
    Write-Host "Текущей авторизации gh не хватает scope 'workflow' (он нужен для отправки .github/workflows)." -ForegroundColor Yellow
    $refreshAnswer = Read-Host "Обновить авторизацию GitHub с scope workflow? (y/N)"
    if ($refreshAnswer -match "^[Yy]$") {
        & gh auth refresh --hostname github.com --scopes workflow
        if ($LASTEXITCODE -ne 0) {
            Stop-WithError "gh auth refresh завершился с ошибкой."
        }
    } else {
        Write-Host "Предупреждение: без scope workflow GitHub может отклонить push файлов .github/workflows." -ForegroundColor Yellow
    }
} else {
    Write-Host "GitHub CLI авторизован."
}

Write-Host ""
Write-Host "Внимание: скрипт создаст НОВЫЙ ПУБЛИЧНЫЙ репозиторий GitHub." -ForegroundColor Yellow
Write-Host "Публичный репозиторий нужен для бесплатных macOS-минут GitHub Actions."
Write-Host "Проект содержит исходники и модели под GPL-3.0-or-later (TinyASR): репозиторий должен"
Write-Host "оставаться публичным, а уведомления и соответствующий исходный код — доступными."
Write-Host "Apple ID, пароли и секреты не используются; локальная сборка не запускается."
Write-Host ""

$name = (Read-Host "Имя нового публичного репозитория (например, MobileTranscribeAction-iOS)").Trim()
if ($name -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$') {
    Stop-WithError "Недопустимое имя репозитория. Используйте латинские буквы, цифры, точку, '_' или '-' (до 100 символов, первый символ — буква или цифра)."
}

$confirm = (Read-Host "Для продолжения введите YES (заглавными буквами)").Trim()
if ($confirm -cne "YES") {
    Write-Host "Отменено. Ничего не изменено."
    exit 0
}

$userOutput = & gh api user 2>$null
$userExit = $LASTEXITCODE
$userText = ($userOutput | Out-String)
if ($userExit -ne 0 -or [string]::IsNullOrWhiteSpace($userText)) {
    Stop-WithError "Не удалось получить данные аккаунта GitHub через 'gh api user'. Проверьте авторизацию gh."
}

$user = $userText | ConvertFrom-Json
$login = [string]$user.login
if ([string]::IsNullOrWhiteSpace($login)) {
    Stop-WithError "GitHub не вернул имя пользователя."
}
$email = "$($user.id)+$($user.login)@users.noreply.github.com"

Write-Host "Инициализирую git-репозиторий (ветка main)..."
& git init
if ($LASTEXITCODE -ne 0) {
    Stop-WithError "git init завершился с ошибкой."
}
& git symbolic-ref HEAD refs/heads/main
if ($LASTEXITCODE -ne 0) {
    Stop-WithError "Не удалось задать ветку main."
}

Write-Host "Добавляю файлы в коммит (модели и артефакты исключены через .gitignore)..."
& git add -A
if ($LASTEXITCODE -ne 0) {
    Stop-WithError "git add завершился с ошибкой."
}

& git -c "user.name=$login" -c "user.email=$email" commit -m "Initial MobileTranscribeAction iOS project"
if ($LASTEXITCODE -ne 0) {
    Stop-WithError "git commit завершился с ошибкой. Проверьте, что в папке есть файлы, а .gitignore корректен."
}

# Локальный (не глобальный) credential helper: git push использует авторизацию gh.
& git config --local credential.helper "!gh auth git-credential"
if ($LASTEXITCODE -ne 0) {
    Stop-WithError "Не удалось настроить локальный credential helper для gh."
}

Write-Host "Создаю публичный репозиторий $login/$name и отправляю ветку main..."
& gh repo create $name --public --source . --remote origin --push
if ($LASTEXITCODE -ne 0) {
    Stop-WithError "gh repo create завершился с ошибкой. Если push не прошёл из-за авторизации git, выполните 'gh auth setup-git' и 'git push -u origin main' вручную. Учтите, что репозиторий мог уже создаться."
}

$repoUrl = "https://github.com/$login/$name"
$actionsUrl = "$repoUrl/actions"
Write-Host ""
Write-Host "Готово. Репозиторий: $repoUrl"
Write-Host "GitHub Actions: $actionsUrl"
Write-Host "Откройте Actions -> 'Build iOS IPA' -> Run workflow (или дождитесь сборки по push в main)."
Start-Process $actionsUrl
exit 0
