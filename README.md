# Halley-7: lo que pasó durante la tormenta

Proyecto final de Paradigmas del Lenguaje.

Sistema forense para integrar la evidencia de la estación Halley-7,
responder consultas justificadas y conservar la trazabilidad de los datos.

## Capacidades

- C1: integrar y validar las fuentes de evidencia.
- C2: responder consultas indicando la evidencia que las sostiene.
- C3: recibir lecturas en vivo sin perderlas ante fallas.
- C4: atender investigadores simultáneos y gestionar alertas.
- C5: custodiar originales, registrar correcciones y reconstruir respuestas.
- C6: generar el informe del caso.

## Tecnologías y responsabilidades

| Tecnología | Capacidad y responsabilidad |
|---|---|
| Haskell | C1: integración, validación y normalización de evidencia |
| Prolog | C2: consultas e inferencias justificadas |
| Java | C3, C4 y C5: recepción en vivo, concurrencia y custodia |
| Elm | C6: composición del informe e interfaz de investigación |
| PostgreSQL | Persistencia de evidencia, versiones, consultas y respuestas |

Java coordinará los componentes y será el único con acceso directo
a PostgreSQL.

Elm se comunicará con Java mediante HTTP y JSON.
Java se comunicará con Haskell y Prolog mediante mensajes JSON
delimitados por líneas.

## Documentación técnica

- [Arquitectura](docs/arquitectura.md)
- [Protocolo de comunicación](docs/protocolo.md)
- [Modelo conceptual de datos](docs/modelo-datos.md)
- [Bitácora de decisiones](docs/bitacora-decisiones.md)

## Estructura del proyecto

- haskell/src: integración de fuentes.
- prolog/src: hechos, reglas y consultas.
- java/src/main/java/halley: recepción y custodia.
- elm/src: aplicación de investigadores.
- datos/originales: fuentes originales sin modificaciones.
- docs: arquitectura y bitácora de decisiones.
- scripts: herramientas de arranque.
- database: scripts SQL e instrucciones de PostgreSQL.

## Trabajo con Git

- main: versiones estables.
- develop: integración del equipo.
- feature/HAL-XXX-descripcion: desarrollo de una tarea.

Cada rama se incorpora a develop mediante un pull request.
La bitácora se actualiza durante el desarrollo.

## Arranque local en Windows

Requisitos previos:

- JDK 21 o superior con `java` y `javac` en `PATH`.
- GHC y Cabal en `PATH`. La primera compilación puede requerir `cabal update`.
- SWI-Prolog. Si `swipl` no está en `PATH`, el script busca la instalación de Windows bajo `Program Files` o acepta `-Swipl` con la ruta del ejecutable.
- Node.js 18 o superior con `npm.cmd` en `PATH`.
- Una instancia local en ejecución de PostgreSQL 18. Para inicializar el esquema se requiere `psql` y una cuenta administradora. [Preparación de PostgreSQL](database/README.md).
- Acceso a los repositorios de dependencias para la primera compilación.

Desde la raíz de `Tormenta_proyecto`, para inicializar una instalación nueva:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\iniciar.ps1 -InitializeDatabase -Psql 'C:\Program Files\PostgreSQL\18\bin\psql.exe'
```

El script solicita la contraseña de `halley_java` y, al inicializar, la administrativa. Crea la base si hace falta, aplica SQL 001–009, importa los ocho archivos con Haskell y Java y después aplica SQL 010–012. En una base inicializada, usa el mismo comando sin `-InitializeDatabase` ni `-Psql`:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\iniciar.ps1
```

Abre [http://127.0.0.1:3000](http://127.0.0.1:3000). El comando compila los componentes, inicia la API, los trabajadores y Elm, y lanza el simulador. Java invoca Haskell y Prolog automáticamente. Detén los procesos con **Ctrl+C**. Los registros de cada arranque quedan en `datos/runtime/arranque-*/`.

| Ajuste | Parámetro o variable | Valor inicial |
| --- | --- | --- |
| Servidor, puerto y base PostgreSQL | `-DbHost`, `-DbPort`, `-Database` | `127.0.0.1`, `5432`, `halley7` |
| Cuenta inicializadora | `-AdminUser` | `postgres` |
| Ejecutables locales | `-Psql`, `-Swipl` | Búsqueda en `PATH` y ruta de respaldo para Prolog |
| Puertos de API e interfaz | `-ApiPort`, `-WebPort` | `8080`, `3000` |
| Número e intervalo de lecturas | `-Readings`, `-IntervalMs` | 9 lecturas, 2000 ms |
| Contraseñas del proceso | `HALLEY_DB_PASSWORD`, `PGPASSWORD` | Entrada oculta cuando se requieren |
| Cola del simulador | `HALLEY_SIMULATOR_QUEUE` | `datos/runtime/simulador` |

`-Readings 0` permite vaciar una cola previa sin generar lecturas. Con `-SmokeTest`, el script verifica la API mediante Elm, comprueba que la interfaz responde, espera la confirmación de la cola y detiene los procesos.

## Prueba de robustez

Requiere Python 3.9 o superior y una base aislada ya inicializada. Ejecuta el arranque con `-Readings 0 -SmokeTest` para compilar y comprobar la instalación sin lecturas de demostración. Detén cualquier arranque que está conectado a la misma base antes de la prueba.

```powershell
$psql = 'C:\Program Files\PostgreSQL\18\bin\psql.exe'
$secret = Read-Host 'Contraseña de halley_java para la base de prueba' -AsSecureString
$env:HALLEY_DB_PASSWORD = [System.Net.NetworkCredential]::new('', $secret).Password
$env:HALLEY_SWIPL = 'C:\Program Files\swipl\bin\swipl.exe'
Push-Location haskell
try {
    $live = cabal --store-dir=dist-newstyle/store list-bin exe:halley-live
} finally {
    Pop-Location
}
try {
    python .\scripts\verificar-robustez.py --database halley_pruebas --psql $psql --live $live
} finally {
    Remove-Item Env:HALLEY_DB_PASSWORD
    $secret.Dispose()
}
```

La prueba registra usuarios y lecturas sintéticas en la base indicada. Comprueba la recuperación de la cola, los reenvíos idempotentes, una caída con reserva activa, la recuperación de la reserva vencida y la publicación con dos trabajadores. Compara consultas térmicas simultáneas con el mismo `integration_id`. Ese ID fija su contexto compartido mientras se publican nuevas integraciones. La comparación incluye hallazgos y evidencia, y cada consulta conserva su identificador individual. La prueba acepta `--db-port`, `--db-host` y `--api-port`.

## Entrega

- [Informe académico](docs/informe-academico.md)
- [Guion de demostración y revisión del PDF del caso](docs/demostracion.md)
