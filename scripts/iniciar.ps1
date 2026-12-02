[CmdletBinding()]
param(
    [switch]$InitializeDatabase,
    [switch]$SmokeTest,
    [string]$DbHost = '127.0.0.1',
    [ValidateRange(1, 65535)][int]$DbPort = 5432,
    [ValidatePattern('^[a-z_][a-z_0-9]*$')][string]$Database = 'halley7',
    [string]$AdminUser = 'postgres',
    [string]$Psql = 'psql',
    [string]$Swipl = $env:HALLEY_SWIPL,
    [ValidateRange(1, 65535)][int]$ApiPort = 8080,
    [ValidateRange(1, 65535)][int]$WebPort = 3000,
    [ValidateRange(0, 2147483647)][int]$Readings = 9,
    [ValidateRange(1, 2147483647)][int]$IntervalMs = 2000
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$children = @()
$saved = @{}
foreach ($name in 'HALLEY_JDBC_URL', 'HALLEY_DB_USER', 'HALLEY_DB_PASSWORD',
                  'HALLEY_SWIPL', 'HALLEY_API_PORT', 'HALLEY_WEB_PORT', 'PGPASSWORD') {
    $saved[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}

function Invoke-Checked {
    param([string]$Executable, [string[]]$Arguments)
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Executable terminó con código $LASTEXITCODE."
    }
}

function Read-Secret {
    param([string]$Prompt)
    $secret = Read-Host $Prompt -AsSecureString
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secret)
    try {
        [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
        $secret.Dispose()
    }
}

function Resolve-Application {
    param([string]$Name)
    (Get-Command $Name -CommandType Application | Select-Object -First 1).Source
}

function Start-Component {
    param([string]$Name, [string]$Executable, [string[]]$Arguments)
    $options = @{
        FilePath = $Executable
        ArgumentList = @($Arguments | ForEach-Object { '"' + $_ + '"' })
        WorkingDirectory = $root
        WindowStyle = 'Hidden'
        PassThru = $true
        RedirectStandardOutput = Join-Path $logs "$Name.log"
        RedirectStandardError = Join-Path $logs "$Name-error.log"
    }
    $child = Start-Process @options
    # PowerShell 5 necesita conservar el handle para leer ExitCode tras la salida.
    $null = $child.Handle
    $script:children += $child
    $child
}

function Wait-Endpoint {
    param([string]$Url, [Diagnostics.Process]$Process)
    $deadline = (Get-Date).AddSeconds(30)
    do {
        if ($Process.HasExited) {
            throw "El proceso $($Process.Id) terminó antes de responder. Revisa $logs."
        }
        try {
            $result = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 2
            if ($result.StatusCode -eq 200) { return }
        } catch {
            Start-Sleep -Milliseconds 300
        }
    } while ((Get-Date) -lt $deadline)
    throw "No respondió $Url. Revisa $logs."
}

Push-Location $root
try {
    if ($ApiPort -eq $WebPort) { throw 'Usa puertos distintos para API y web.' }

    $java = Resolve-Application java
    $javac = Resolve-Application javac
    $cabal = Resolve-Application cabal
    $node = Resolve-Application node
    $npm = Resolve-Application npm.cmd
    if (-not $Swipl) {
        $swiplCommand = Get-Command swipl -CommandType Application -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if ($swiplCommand) {
            $Swipl = $swiplCommand.Source
        } else {
            $Swipl = Join-Path $env:ProgramFiles 'swipl/bin/swipl.exe'
        }
    }
    $env:HALLEY_SWIPL = (Resolve-Path -LiteralPath $Swipl).Path
    Invoke-Checked $env:HALLEY_SWIPL @('--version')
    $env:HALLEY_API_PORT = "$ApiPort"
    $env:HALLEY_WEB_PORT = "$WebPort"
    $env:HALLEY_JDBC_URL = 'jdbc:postgresql://{0}:{1}/{2}' -f $DbHost, $DbPort, $Database
    $env:HALLEY_DB_USER = 'halley_java'

    & (Join-Path $PSScriptRoot 'preparar-java.ps1')
    New-Item -ItemType Directory -Path 'java/out' -Force | Out-Null
    $classpath = 'java/out;java/lib/*'
    $sources = @(Get-ChildItem java/src/main/java/halley -Filter '*.java' |
        ForEach-Object FullName)
    Invoke-Checked $javac (@('-encoding', 'UTF-8', '-cp', 'java/lib/*', '-d', 'java/out') + $sources)

    Push-Location haskell
    try {
        $store = '--store-dir=dist-newstyle/store'
        Invoke-Checked $cabal @($store, 'build', 'all')
        $integrator = Invoke-Checked $cabal @($store, 'list-bin', 'exe:halley-integrador')
        $live = Invoke-Checked $cabal @($store, 'list-bin', 'exe:halley-live')
        $integrator = (Resolve-Path -LiteralPath $integrator).Path
        $live = (Resolve-Path -LiteralPath $live).Path
    } finally {
        Pop-Location
    }

    Push-Location elm
    try {
        Invoke-Checked $npm @('ci')
        Invoke-Checked $npm @('run', 'build')
    } finally {
        Pop-Location
    }

    if (-not $env:HALLEY_DB_PASSWORD) {
        $env:HALLEY_DB_PASSWORD = Read-Secret 'Contraseña de halley_java'
    }
    if (-not $env:HALLEY_DB_PASSWORD) { throw 'Se requiere una contraseña.' }

    if ($InitializeDatabase) {
        if ($Database -in 'postgres', 'template0', 'template1') {
            throw 'Selecciona una base dedicada a Halley-7.'
        }
        $psqlExe = Resolve-Application $Psql
        if (-not $env:PGPASSWORD) {
            $env:PGPASSWORD = Read-Secret "Contraseña administrativa de $AdminUser"
        }

        $connectionArgs = @('-X', '-w', '-h', $DbHost, '-p', "$DbPort", '-U', $AdminUser,
                            '-v', 'ON_ERROR_STOP=1')
        $adminArgs = $connectionArgs + @('-d', 'postgres')
        $dbArgs = $connectionArgs + @('-d', $Database)
        $roleCheck = "SELECT EXISTS (SELECT FROM pg_roles WHERE rolname IN ('halley_app', 'halley_java'))"
        $existing = Invoke-Checked $psqlExe ($adminArgs + @('-Atc', $roleCheck))
        if ($existing -ne 'f') {
            throw 'La inicialización requiere roles halley_app/halley_java nuevos en la instancia.'
        }
        $databaseCheck = "SELECT EXISTS (SELECT FROM pg_database WHERE datname = '$Database')"
        if ((Invoke-Checked $psqlExe ($adminArgs + @('-Atc', $databaseCheck))) -eq 'f') {
            Invoke-Checked $psqlExe ($adminArgs + @('-c', "CREATE DATABASE $Database ENCODING 'UTF8' TEMPLATE template0"))
        }
        $existing = Invoke-Checked $psqlExe ($dbArgs + @('-Atc', "SELECT to_regnamespace('halley') IS NOT NULL"))
        if ($existing -ne 'f') {
            throw 'La base ya contiene el esquema halley.'
        }

        $migrations = Get-ChildItem database -Filter '*.sql' |
            Where-Object Name -Match '^00[1-9]_' | Sort-Object Name
        foreach ($migration in $migrations) {
            Invoke-Checked $psqlExe ($dbArgs + @('-f', $migration.FullName))
        }
        @'
\getenv password HALLEY_DB_PASSWORD
ALTER ROLE halley_java PASSWORD :'password';
'@ | & $psqlExe @dbArgs
        if ($LASTEXITCODE -ne 0) { throw 'No se configuró el usuario halley_java.' }

        $adminPassword = $env:PGPASSWORD
        Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
        Invoke-Checked $java @('-cp', $classpath, 'halley.EvidenceImporter', $integrator)

        $env:PGPASSWORD = $adminPassword
        $migrations = Get-ChildItem database -Filter '*.sql' |
            Where-Object { $_.Name -match '^(\d{3})_' -and [int]$Matches[1] -ge 10 } | Sort-Object Name
        foreach ($migration in $migrations) {
            Invoke-Checked $psqlExe ($dbArgs + @('-f', $migration.FullName))
        }
        Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
        $adminPassword = $null
    }

    $logs = Join-Path $root ('datos/runtime/arranque-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
    New-Item -ItemType Directory -Path $logs -Force | Out-Null

    $api = Start-Component 'api' $java @('-cp', $classpath, 'halley.ApiServer')
    Wait-Endpoint "http://127.0.0.1:$ApiPort/api/health" $api
    $integrations = Invoke-RestMethod "http://127.0.0.1:$ApiPort/api/integrations" -TimeoutSec 5
    if (-not $integrations.integrations) {
        throw 'No hay evidencia publicada. Prepara la base con -InitializeDatabase.'
    }

    $worker = Start-Component 'vivo' $java @('-cp', $classpath, 'halley.LiveWorker', $live)
    $alerts = Start-Component 'alertas' $java @('-cp', $classpath, 'halley.AlertWorker')
    $web = Start-Component 'web' $node @('elm/dev-server.cjs')
    Wait-Endpoint "http://127.0.0.1:$WebPort/api/health" $web
    Wait-Endpoint "http://127.0.0.1:$WebPort/" $web
    $simulator = Start-Component 'simulador' $java @('-cp', $classpath, 'halley.StationSimulator',
                                                     "$Readings", "$IntervalMs")

    if ($SmokeTest) {
        $timeout = [int][Math]::Min(2147483647L, 30000L + [long]$Readings * $IntervalMs)
        if (-not $simulator.WaitForExit($timeout) -or $simulator.ExitCode -ne 0) {
            throw "El simulador no confirmó la cola de la prueba. Revisa $logs."
        }
        if ($worker.HasExited -or $alerts.HasExited) {
            throw "Un trabajador terminó durante la prueba. Revisa $logs."
        }
        Write-Host "Arranque comprobado. Registros: $logs"
        return
    }

    Write-Host "Halley-7: http://127.0.0.1:$WebPort"
    Write-Host "Registros: $logs"
    Write-Host 'Ctrl+C para detener el sistema.'
    while ($true) {
        foreach ($process in @($api, $web)) {
            if ($process.HasExited) {
                throw "Un componente terminó (PID $($process.Id)). Revisa $logs."
            }
        }
        if ($worker.HasExited) {
            Write-Warning "LiveWorker terminó (PID $($worker.Id)). Reiniciando."
            $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
            $worker = Start-Component "vivo-$stamp" $java @('-cp', $classpath, 'halley.LiveWorker', $live)
        }
        if ($alerts.HasExited) {
            Write-Warning "AlertWorker terminó (PID $($alerts.Id)). Reiniciando."
            $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
            $alerts = Start-Component "alertas-$stamp" $java @('-cp', $classpath, 'halley.AlertWorker')
        }
        if ($simulator.HasExited -and $simulator.ExitCode -ne 0) {
            throw "El simulador terminó con un error. Revisa $logs."
        }
        Start-Sleep -Seconds 1
    }
} finally {
    foreach ($process in $children) {
        if (-not $process.HasExited) {
            & taskkill.exe /PID "$($process.Id)" /T /F 2>$null | Out-Null
        }
        $process.Dispose()
    }
    foreach ($name in $saved.Keys) {
        [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process')
    }
    Pop-Location
}
