BEGIN;

-- La lectura original reside en halley.fuente.
-- El UUID estable permite reconocer reintentos.
CREATE TABLE halley.lectura_vivo (
    id UUID PRIMARY KEY,
    fuente_id BIGINT NOT NULL UNIQUE
        REFERENCES halley.fuente(id),
    tipo TEXT NOT NULL CHECK (
        tipo IN ('tarjetas', 'presencia', 'temperatura')
    ),
    recibida_en TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Estado operativo separado de la evidencia original.
CREATE TABLE halley.procesamiento_vivo (
    lectura_id UUID PRIMARY KEY
        REFERENCES halley.lectura_vivo(id),
    estado TEXT NOT NULL DEFAULT 'pendiente' CHECK (
        estado IN ('pendiente', 'procesando', 'completada')
    ),
    intentos INTEGER NOT NULL DEFAULT 0 CHECK (intentos >= 0),
    ultimo_error TEXT,
    reintentar_desde TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    lease_token UUID,
    lease_hasta TIMESTAMPTZ,
    integracion_id BIGINT REFERENCES halley.integracion(id),

    CHECK (
        (
            estado = 'procesando'
            AND lease_token IS NOT NULL
            AND lease_hasta IS NOT NULL
        )
        OR
        (
            estado <> 'procesando'
            AND lease_token IS NULL
            AND lease_hasta IS NULL
        )
    ),

    CHECK (
        (estado = 'completada' AND integracion_id IS NOT NULL)
        OR
        (estado <> 'completada' AND integracion_id IS NULL)
    )
);

CREATE INDEX procesamiento_vivo_pendientes_idx
ON halley.procesamiento_vivo (estado, reintentar_desde);

GRANT SELECT, INSERT ON halley.lectura_vivo TO halley_app;
GRANT SELECT, INSERT, UPDATE ON halley.procesamiento_vivo TO halley_app;

CREATE TRIGGER lectura_vivo_no_modificar
BEFORE UPDATE OR DELETE ON halley.lectura_vivo
FOR EACH ROW
EXECUTE FUNCTION halley.rechazar_modificacion_original();

CREATE TRIGGER lectura_vivo_no_truncar
BEFORE TRUNCATE ON halley.lectura_vivo
FOR EACH STATEMENT
EXECUTE FUNCTION halley.rechazar_modificacion_original();

COMMIT;