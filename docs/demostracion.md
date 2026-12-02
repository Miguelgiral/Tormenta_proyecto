# Demostración de Halley-7

## Demostración · 10 minutos

1. Arrancar desde una base aislada y vacía según el [README](../README.md). Usar `-IntervalMs 15000` para dejar tiempo de suscribirse entre lecturas. Mostrar la publicación histórica y distinguir las ocho entradas de sus seis fuentes de evidencia.
2. Abrir la cronología. Mostrar el duplicado de `IV-07`, el registro corrupto y la discrepancia sobre el apagón con sus fuentes.
3. Registrar dos investigadores en perfiles separados del navegador. Seleccionar el mismo ID de integración y formular la misma consulta térmica. Mostrar la conclusión, la evidencia y los límites.
4. Suscribirse desde una sesión a una consulta térmica y observar la cronología conforme ingresa evidencia. Para que llegue una alerta, la lectura publicada debe cambiar un resultado o su evidencia. Seleccionar la integración vigente al crear la suscripción.
5. Abrir el informe de la integración consultada. Mostrar cronología, anomalías y preguntas con su evidencia. Cuando se habilite el botón **Imprimir / Guardar PDF**, guardar en formato A4 y revisar la primera página, una intermedia y la última. Verificar los encabezados, los bloques JSON y que la sección de respuestas aparezca completa.

## Robustez · 5 minutos

Ejecutar la prueba del [README](../README.md#prueba-de-robustez) antes de la sustentación y conservar su salida. El escenario termina un simulador con tres archivos pendientes, reinicia la cola, reenvía las lecturas, interrumpe un trabajador con una reserva activa y recupera el trabajo con dos trabajadores. Dos investigadores envían la misma consulta térmica sobre un ID de integración fijo durante la publicación. Se comparan los campos forenses y se comprueba que los tres UUID tengan exactamente un evento en la integración activa.

En la sustentación, mostrar la prueba de caída y concurrencia, o la corrección del reloj de P7. Con un ajuste de −60 segundos, el acceso pasa de 01:39:47 UTC en el original a 01:38:47 UTC en la copia. La modificación de la fecha de vencimiento en la prueba automatizada abrevia la espera de cinco minutos y solo se aplica en la base aislada.

## Preguntas individuales · 10 minutos

Cada integrante debe poder ubicar el parser de una fuente, una regla de Prolog, la transacción de publicación y la composición del informe. Preparar la explicación de por qué una tarjeta observada no confirma la identidad del portador, cómo se distingue incertidumbre de contradicción y qué contexto necesita una consulta histórica.
