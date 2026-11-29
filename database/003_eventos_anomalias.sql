-- HAL-004: eventos interpretados y problemas de integración.
BEGIN;

CREATE TABLE halley.evento (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    integracion_id BIGINT NOT NULL REFERENCES halley.integracion(id),
    clave_normalizador TEXT NOT NULL,
    tipo TEXT NOT NULL,
    tiempo_inicio TIMESTAMPTZ,
    tiempo_fin TIMESTAMPTZ,
    precision_temporal TEXT NOT NULL CHECK (
        precision_temporal IN (
            'exacta', 'minuto', 'aproximada', 'desconocida'
        )
    ),
    texto_temporal_original TEXT,
    supuestos JSONB NOT NULL DEFAULT '[]'::jsonb,
    datos JSONB NOT NULL,
    UNIQUE (integracion_id, clave_normalizador),
    CHECK (jsonb_typeof(supuestos) = 'array'),
    CHECK (jsonb_typeof(datos) = 'object'),
    CHECK (
        (tiempo_inicio IS NULL AND tiempo_fin IS NULL)
        OR
        (tiempo_inicio IS NOT NULL AND tiempo_fin IS NOT NULL
         AND tiempo_fin >= tiempo_inicio)
    ),
    CHECK (
        (precision_temporal = 'desconocida' AND tiempo_inicio IS NULL)
        OR
        (precision_temporal <> 'desconocida' AND tiempo_inicio IS NOT NULL)
    ),
    CHECK (
        precision_temporal <> 'exacta'
        OR tiempo_inicio = tiempo_fin
    )
);

CREATE TABLE halley.evento_origen (
    evento_id BIGINT NOT NULL REFERENCES halley.evento(id),
    registro_id BIGINT NOT NULL REFERENCES halley.registro_original(id),
    PRIMARY KEY (evento_id, registro_id)
);

CREATE TABLE halley.anomalia (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    integracion_id BIGINT NOT NULL REFERENCES halley.integracion(id),
    categoria TEXT NOT NULL CHECK (
        categoria IN (
            'corrupcion', 'duplicacion', 'ambiguedad',
            'inconsistencia', 'contradiccion', 'formato'
        )
    ),
    descripcion TEXT NOT NULL,
    tratamiento TEXT NOT NULL,
    creada_en TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE halley.anomalia_registro (
    anomalia_id BIGINT NOT NULL REFERENCES halley.anomalia(id),
    registro_id BIGINT NOT NULL REFERENCES halley.registro_original(id),
    PRIMARY KEY (anomalia_id, registro_id)
);

CREATE TABLE halley.anomalia_evento (
    anomalia_id BIGINT NOT NULL REFERENCES halley.anomalia(id),
    evento_id BIGINT NOT NULL REFERENCES halley.evento(id),
    PRIMARY KEY (anomalia_id, evento_id)
);

CREATE INDEX evento_integracion_tiempo_idx
    ON halley.evento (integracion_id, tiempo_inicio);

CREATE INDEX registro_fuente_idx
    ON halley.registro_original (fuente_id);

CREATE INDEX evento_origen_registro_idx
    ON halley.evento_origen (registro_id);

COMMIT;