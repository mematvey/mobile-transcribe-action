# Скачивает модели TinyASR с Hugging Face, проверяет размеры и SHA-256
# и распаковывает их в Vendor/Models (аналог scripts/download-models.sh для Windows).
$ErrorActionPreference = "Stop"

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {
    # На старых версиях .NET значение уже может быть выставлено системой.
}

$RootDir = Split-Path -Parent $PSScriptRoot
Set-Location $RootDir

$TinyAsrPin = "39021c5372df3d311c9968583c60331e03ab097b"
$HfModelsBase = "https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models"
$ModelsDir = Join-Path $RootDir "Vendor\Models"
$CacheDir = Join-Path $RootDir ".build\model-cache"
$NoticesDir = Join-Path $RootDir "Vendor\Notices"

$Models = @(
    @{
        File = "en-ru-uk.tzf"
        GzSize = 33400935
        GzSha256 = "5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53"
        Size = 38257705
        Sha256 = "78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69"
        IsTzf = $true
    },
    @{
        File = "silero_vad.onnx"
        GzSize = 1936861
        GzSha256 = "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13"
        Size = 2204103
        Sha256 = "f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31"
        IsTzf = $false
    }
)

function Get-FileSize {
    param([string]$Path)
    return (Get-Item -LiteralPath $Path).Length
}

function Get-Sha256Lower {
    param([string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Assert-File {
    param([string]$Path, [long]$ExpectedSize, [string]$ExpectedSha256, [string]$Label)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Файл не найден: $Path"
    }
    $actualSize = Get-FileSize $Path
    if ($actualSize -ne $ExpectedSize) {
        throw "Размер $Label не совпал: ожидалось $ExpectedSize, получено $actualSize"
    }
    $actualSha = Get-Sha256Lower $Path
    if ($actualSha -ne $ExpectedSha256.ToLowerInvariant()) {
        throw "SHA-256 $Label не совпал: ожидалось $ExpectedSha256, получено $actualSha"
    }
    Write-Host "Проверено: $Label ($actualSize байт, $actualSha)"
}

function Test-OutputValid {
    param([string]$Path, [long]$ExpectedSize, [string]$ExpectedSha256)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    if ((Get-FileSize $Path) -ne $ExpectedSize) { return $false }
    if ((Get-Sha256Lower $Path) -ne $ExpectedSha256.ToLowerInvariant()) { return $false }
    return $true
}

function Download-Gz {
    param([string]$FileName, [long]$GzSize, [string]$GzSha256)
    $gzPath = Join-Path $CacheDir ($FileName + ".gz")
    $url = "$HfModelsBase/$FileName.gz"

    if ((Test-Path -LiteralPath $gzPath -PathType Leaf) -and
        ((Get-FileSize $gzPath) -eq $GzSize) -and
        ((Get-Sha256Lower $gzPath) -eq $GzSha256.ToLowerInvariant())) {
        Write-Host "Кэш: $gzPath уже скачан и проверен."
        return $gzPath
    }

    if (Test-Path -LiteralPath $gzPath) { Remove-Item -LiteralPath $gzPath -Force }

    Write-Host "Скачивание: $url"
    $downloaded = $false
    $lastError = $null
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            $oldProgress = $ProgressPreference
            $ProgressPreference = "SilentlyContinue"
            Invoke-WebRequest -Uri $url -OutFile $gzPath -UseBasicParsing
            $ProgressPreference = $oldProgress
            $downloaded = $true
            break
        } catch {
            $lastError = $_.Exception.Message
            if (Test-Path -LiteralPath $gzPath) { Remove-Item -LiteralPath $gzPath -Force }
            Write-Host "Попытка $attempt из 3 не удалась: $lastError" -ForegroundColor Yellow
            Start-Sleep -Seconds 2
        }
    }
    if (-not $downloaded) {
        throw "Не удалось скачать $url после 3 попыток: $lastError"
    }

    $actualSize = Get-FileSize $gzPath
    if ($actualSize -ne $GzSize) {
        throw "Размер $FileName.gz не совпал: ожидалось $GzSize, получено $actualSize"
    }
    $actualSha = Get-Sha256Lower $gzPath
    if ($actualSha -ne $GzSha256.ToLowerInvariant()) {
        throw "SHA-256 $FileName.gz не совпал: ожидалось $GzSha256, получено $actualSha"
    }
    Write-Host "Проверено gzip: $FileName.gz ($actualSize байт, $actualSha)"
    return $gzPath
}

function Expand-GzModel {
    param([hashtable]$Model)
    $fileName = $Model.File
    $outPath = Join-Path $ModelsDir $fileName
    $gzPath = Join-Path $CacheDir ($fileName + ".gz")

    if (Test-OutputValid -Path $outPath -ExpectedSize $Model.Size -ExpectedSha256 $Model.Sha256) {
        Write-Host "Модель уже распакована и проверена: $outPath"
    } else {
        $gzPath = Download-Gz -FileName $fileName -GzSize $Model.GzSize -GzSha256 $Model.GzSha256
        if (Test-Path -LiteralPath $outPath) { Remove-Item -LiteralPath $outPath -Force }

        $inputStream = $null
        $gzipStream = $null
        $outputStream = $null
        try {
            $inputStream = [System.IO.File]::OpenRead($gzPath)
            $gzipStream = New-Object System.IO.Compression.GZipStream($inputStream, [System.IO.Compression.CompressionMode]::Decompress)
            $outputStream = [System.IO.File]::Create($outPath)
            $gzipStream.CopyTo($outputStream)
        } catch {
            if (Test-Path -LiteralPath $outPath) { Remove-Item -LiteralPath $outPath -Force }
            throw "Не удалось распаковать $fileName.gz: $($_.Exception.Message)"
        } finally {
            if ($null -ne $outputStream) { $outputStream.Dispose() }
            if ($null -ne $gzipStream) { $gzipStream.Dispose() }
            if ($null -ne $inputStream) { $inputStream.Dispose() }
        }

        Assert-File -Path $outPath -ExpectedSize $Model.Size -ExpectedSha256 $Model.Sha256 -Label $fileName
    }

    if ($Model.IsTzf) {
        $bytes = New-Object byte[] 3
        $stream = [System.IO.File]::OpenRead($outPath)
        try {
            $read = $stream.Read($bytes, 0, 3)
        } finally {
            $stream.Dispose()
        }
        $magic = ($bytes | ForEach-Object { $_.ToString("x2") }) -join ""
        if ($read -ne 3 -or $magic -ne "545a46") {
            throw "Файл $fileName не начинается с сигнатуры TZF (получено: $magic)"
        }
    } else {
        if ((Get-FileSize $outPath) -le 0) {
            throw "Файл $fileName пустой"
        }
    }

    return $outPath
}

New-Item -ItemType Directory -Force -Path $ModelsDir, $CacheDir, $NoticesDir | Out-Null

$expandedPaths = @{}
foreach ($model in $Models) {
    $expandedPaths[$model.File] = Expand-GzModel -Model $model
}

$enRuUkPath = $expandedPaths["en-ru-uk.tzf"]
$vadPath = $expandedPaths["silero_vad.onnx"]
$enRuUkSize = Get-FileSize $enRuUkPath
$enRuUkSha = Get-Sha256Lower $enRuUkPath
$vadSize = Get-FileSize $vadPath
$vadSha = Get-Sha256Lower $vadPath

$notice = @"
Модели TinyASR — фактические размеры и SHA-256
==============================================

TinyASR upstream: https://github.com/dkaraush/tinyasr
Закреплённый commit: $TinyAsrPin
API version: 10
Источники моделей (Hugging Face, TelegramMessenger/TinyASR):
  $HfModelsBase/en-ru-uk.tzf.gz
    gzip: $($Models[0].GzSize) байт
      SHA-256: $($Models[0].GzSha256)
  $HfModelsBase/silero_vad.onnx.gz
    gzip: $($Models[1].GzSize) байт
      SHA-256: $($Models[1].GzSha256)

Распакованные файлы в Vendor/Models/ и в бандле приложения (Models/):
  en-ru-uk.tzf: $enRuUkSize байт
    SHA-256: $enRuUkSha
  silero_vad.onnx: $vadSize байт
    SHA-256: $vadSha

Файл сгенерирован scripts/download-models.ps1 при сборке.
"@

$noticePath = Join-Path $NoticesDir "Model-SHA256.txt"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($noticePath, $notice + "`n", $utf8NoBom)
Write-Host "Готово. Уведомление о хешах: $noticePath"
