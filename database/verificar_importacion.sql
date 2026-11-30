SELECT
    i.id AS integracion,
    i.estado,
    (SELECT count(*)
     FROM halley.integracion_fuente f
     WHERE f.integracion_id = i.id) AS fuentes,
    (SELECT count(*)
     FROM halley.persona p
     WHERE p.version_id = i.version_referencia_id) AS personas,
    (SELECT count(*)
     FROM halley.puerta p
     WHERE p.version_id = i.version_referencia_id) AS puertas,
    (SELECT count(*)
     FROM halley.evento e
     WHERE e.integracion_id = i.id) AS eventos,
    (SELECT count(*)
     FROM halley.anomalia a
     WHERE a.integracion_id = i.id) AS anomalias
FROM halley.integracion i
ORDER BY i.id DESC
LIMIT 1;

-- Debe devolver cero: ningún evento de esta integración carece de origen.
SELECT count(*) AS eventos_sin_origen
FROM halley.evento e
WHERE e.integracion_id = (
    SELECT max(id) FROM halley.integracion
)
AND NOT EXISTS (
    SELECT 1
    FROM halley.evento_origen o
    WHERE o.evento_id = e.id
);

-- Debe devolver cero: todos los hashes coinciden con sus bytes.
SELECT count(*) AS fuentes_con_hash_incorrecto
FROM halley.fuente
WHERE sha256 <> encode(pg_catalog.sha256(contenido), 'hex');