# Bitácora de decisiones técnicas

Cada entrada registra el problema, las alternativas consideradas,
la decisión y la evidencia que la respalda.

## HAL-001 — Estructura inicial del proyecto

Fecha de registro: 2026-11-28
Rama: feature/HAL-001-estructura-proyecto
Estado: en preparación

### Problema

Organizar un sistema que integra Haskell, Prolog, Java y Elm,
junto con fuentes de evidencia y documentación.

### Alternativas consideradas

1. Colocar todos los archivos en la raíz del repositorio.
2. Separar el código por lenguaje y mantener carpetas compartidas
   para datos, documentación y scripts.

### Decisión

Elegir la segunda alternativa:

- haskell/src
- prolog/src
- java/src/main/java/halley
- elm/src
- datos/originales
- docs
- scripts

Mantener main para versiones estables, develop para integración
y ramas feature/HAL-XXX-descripcion para cada tarea.

### Justificación

La separación permite identificar la responsabilidad de cada componente
y facilita revisar cambios sin mezclar archivos de distintos lenguajes.

Se descarta colocar todo en la raíz porque dificulta localizar
el código y distinguirlo de los datos y la documentación.

### Evidencia disponible

Se crearon las carpetas iniciales y se consultó git status para
identificar los archivos nuevos y la eliminación del archivo provisional.

La integración y el arranque del sistema todavía no se han comprobado.

### Pendientes

- Definir la arquitectura y los contratos entre componentes en HAL-002.
- Seleccionar y justificar la base de datos.
- Incorporar los archivos originales en HAL-003.