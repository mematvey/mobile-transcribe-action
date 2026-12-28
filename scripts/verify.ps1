# Запускает scripts/verify.py на Windows, пробрасывая код возврата.
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$python = Get-Command python -ErrorAction SilentlyContinue
if ($null -ne $python) {
    & $python.Source -X utf8 "scripts/verify.py" @args
    exit $LASTEXITCODE
}

$py = Get-Command py -ErrorAction SilentlyContinue
if ($null -ne $py) {
    & $py.Source -3 -X utf8 "scripts/verify.py" @args
    exit $LASTEXITCODE
}

Write-Host "ОШИБКА: Python 3 не найден. Установите Python 3 с https://www.python.org/downloads/ и повторите." -ForegroundColor Red
exit 1
