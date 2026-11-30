-- Publicación activa y contenido acumulado.
SELECT
    s.integracion_id,
    s.version AS version_publicacion,
    (SELECT count(*)
     FROM halley.evento e
     WHERE e.integracion_id = s.integracion_id) AS eventos,
    (SELECT count(*)
     FROM halley.anomalia a
     WHERE a.integracion_id = s.integracion_id) AS anomalias
FROM halley.estado_investigacion s
WHERE s.id = 1;

-- Estado de todas las lecturas.
SELECT estado, count(*) AS lecturas
FROM halley.procesamiento_vivo
GROUP BY estado
ORDER BY estado;

-- La integración histórica debe permanecer con sus 56 eventos.
SELECT count(*) AS eventos_historicos
FROM halley.evento
WHERE integracion_id = 1;

-- Ningún evento publicado debe perder su vínculo al original.
SELECT count(*) AS publicados_sin_origen
FROM halley.evento e
WHERE e.integracion_id = (
    SELECT integracion_id
    FROM halley.estado_investigacion
    WHERE id = 1
)
AND NOT EXISTS (
    SELECT 1
    FROM halley.evento_origen o
    WHERE o.evento_id = e.id
);