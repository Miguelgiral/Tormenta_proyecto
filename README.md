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

## Tecnologías

| Tecnología | Responsabilidad propuesta |
|---|---|
| Haskell | Integración, validación y normalización |
| Prolog | Inferencias y consultas justificadas |
| Java | Recepción en vivo, simulador y custodia |
| Elm | Aplicación de investigadores e informe |
| Base de datos | Pendiente de selección |

La arquitectura se definirá en la etapa HAL-002.

## Estructura del proyecto

- haskell/src: integración de fuentes.
- prolog/src: hechos, reglas y consultas.
- java/src/main/java/halley: recepción y custodia.
- elm/src: aplicación de investigadores.
- datos/originales: fuentes originales sin modificaciones.
- docs: arquitectura y bitácora de decisiones.
- scripts: herramientas de arranque.

## Trabajo con Git

- main: versiones estables.
- develop: integración del equipo.
- feature/HAL-XXX-descripcion: desarrollo de una tarea.

Cada rama se incorpora a develop mediante un pull request.
La bitácora se actualiza durante el desarrollo.

## Estado actual

HAL-001: preparación de la estructura inicial.

El sistema todavía no es ejecutable. El comando de arranque
se documentará cuando estén integrados los componentes.