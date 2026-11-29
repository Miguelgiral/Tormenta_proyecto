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

## Estado actual

## Estado actual

- HAL-001: estructura inicial integrada.
- HAL-002: arquitectura, contratos iniciales y modelo conceptual documentados.
- HAL-003: ocho archivos del anexo incorporados y procedencia documentada.
- HAL-004: esquema inicial de PostgreSQL creado y ejecutado.
  Incluye referencias, fuentes, registros, integración, eventos y anomalías.
  Se comprobaron dos restricciones con datos de prueba revertidos.

Todavía no se han cargado los datos del caso en PostgreSQL
ni se ha implementado la conexión con Java.

El sistema completo todavía no es ejecutable.
El comando de arranque se documentará cuando estén integrados
los componentes.

Las instrucciones de preparación de PostgreSQL están en
[database/README.md](database/README.md).