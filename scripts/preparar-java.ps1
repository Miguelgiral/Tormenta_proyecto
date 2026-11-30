$ErrorActionPreference = "Stop"

$raizProyecto = Split-Path -Parent $PSScriptRoot
$directorioLib = Join-Path $raizProyecto "java/lib"

New-Item -ItemType Directory -Force -Path $directorioLib | Out-Null

$dependencias = @(
    @{
        Nombre = "jackson-annotations-2.18.2.jar"
        Ruta = "com/fasterxml/jackson/core/jackson-annotations/2.18.2/jackson-annotations-2.18.2.jar"
    },
    @{
        Nombre = "jackson-core-2.18.2.jar"
        Ruta = "com/fasterxml/jackson/core/jackson-core/2.18.2/jackson-core-2.18.2.jar"
    },
    @{
        Nombre = "jackson-databind-2.18.2.jar"
        Ruta = "com/fasterxml/jackson/core/jackson-databind/2.18.2/jackson-databind-2.18.2.jar"
    },
    @{
        Nombre = "postgresql-42.7.5.jar"
        Ruta = "org/postgresql/postgresql/42.7.5/postgresql-42.7.5.jar"
    }
)

foreach ($dependencia in $dependencias) {
    $destino = Join-Path $directorioLib $dependencia.Nombre

    if (-not (Test-Path -LiteralPath $destino)) {
        $temporal = "$destino.download"

        try {
            Write-Host "Descargando $($dependencia.Nombre)..."
            Invoke-WebRequest `
                -Uri "https://repo.maven.apache.org/maven2/$($dependencia.Ruta)" `
                -OutFile $temporal

            Move-Item -LiteralPath $temporal -Destination $destino
        }
        finally {
            if (Test-Path -LiteralPath $temporal) {
                Remove-Item -LiteralPath $temporal
            }
        }
    }
}

Write-Host "Dependencias Java preparadas."