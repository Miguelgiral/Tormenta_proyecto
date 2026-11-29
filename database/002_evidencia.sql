-- HAL-004: fuentes originales y ejecuciones de integración.
BEGIN;

CREATE TABLE halley.fuente (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nombre TEXT NOT NULL,
    tipo TEXT NOT NULL
        CHECK (tipo IN ('evidencia', 'referencia')),
    contenido BYTEA NOT NULL,
    sha256 TEXT NOT NULL
        CHECK (sha256 ~ '^[0-9a-f]{64}$'),
    recibida_en TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE halley.registro_original (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    fuente_id BIGINT NOT NULL REFERENCES halley.fuente(id),
    byte_inicio BIGINT NOT NULL CHECK (byte_inicio >= 0),
    byte_fin BIGINT NOT NULL,
    ruta_json TEXT,
    CHECK (byte_fin > byte_inicio),
    UNIQUE (fuente_id, byte_inicio, byte_fin)
);

COMMENT ON COLUMN halley.registro_original.byte_fin IS
    'Fin exclusivo: el rango incluye byte_inicio y excluye byte_fin.';

CREATE TABLE halley.integracion (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    version_referencia_id BIGINT NOT NULL
        REFERENCES halley.version_referencia(id),
    version_normalizador TEXT NOT NULL,
    estado TEXT NOT NULL
        CHECK (estado IN ('pendiente', 'procesando', 'completada', 'fallida')),
    iniciada_en TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    finalizada_en TIMESTAMPTZ,
    error_detalle TEXT,
    CHECK (finalizada_en IS NULL OR finalizada_en >= iniciada_en),
    CHECK (
        (estado IN ('pendiente', 'procesando') AND finalizada_en IS NULL)
        OR
        (estado IN ('completada', 'fallida') AND finalizada_en IS NOT NULL)
    )
);

CREATE TABLE halley.integracion_fuente (
    integracion_id BIGINT NOT NULL REFERENCES halley.integracion(id),
    fuente_id BIGINT NOT NULL REFERENCES halley.fuente(id),
    PRIMARY KEY (integracion_id, fuente_id)
);

COMMIT;