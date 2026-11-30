BEGIN;

-- Relaciona cada integración acumulada con su versión anterior.
CREATE TABLE halley.integracion_padre (
    integracion_id BIGINT PRIMARY KEY
        REFERENCES halley.integracion(id),
    padre_id BIGINT NOT NULL
        REFERENCES halley.integracion(id),
    CHECK (integracion_id <> padre_id)
);

-- Punto de publicación compartido.
-- El procesador bloqueará esta fila al publicar una actualización.
CREATE TABLE halley.estado_investigacion (
    id SMALLINT PRIMARY KEY CHECK (id = 1),
    integracion_id BIGINT NOT NULL
        REFERENCES halley.integracion(id),
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1)
);

INSERT INTO halley.estado_investigacion (id, integracion_id)
SELECT 1, id
FROM halley.integracion
WHERE estado = 'completada'
ORDER BY id DESC
LIMIT 1;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM halley.estado_investigacion WHERE id = 1
    ) THEN
        RAISE EXCEPTION 'Se requiere una integración histórica completada';
    END IF;
END;
$$;

GRANT SELECT, INSERT ON halley.integracion_padre TO halley_app;
GRANT SELECT ON halley.estado_investigacion TO halley_app;
GRANT UPDATE (integracion_id, version)
ON halley.estado_investigacion TO halley_app;

COMMIT;