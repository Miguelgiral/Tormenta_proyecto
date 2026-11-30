BEGIN;

CREATE TABLE halley.investigador (
    id UUID PRIMARY KEY,
    nombre TEXT NOT NULL CHECK (length(trim(nombre)) > 0),
    creado_en TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE halley.suscripcion (
    id UUID PRIMARY KEY,
    investigador_id UUID NOT NULL
        REFERENCES halley.investigador(id),
    consulta_id UUID NOT NULL
        REFERENCES halley.consulta_ejecucion(id),
    activa BOOLEAN NOT NULL DEFAULT true,
    creada_en TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (investigador_id, consulta_id)
);

CREATE TABLE halley.evaluacion_suscripcion (
    suscripcion_id UUID NOT NULL
        REFERENCES halley.suscripcion(id),
    integracion_id BIGINT NOT NULL
        REFERENCES halley.integracion(id),
    consulta_evaluada_id UUID NOT NULL
        REFERENCES halley.consulta_ejecucion(id),
    evaluada_en TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (suscripcion_id, integracion_id)
);

CREATE TABLE halley.alerta (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    suscripcion_id UUID NOT NULL
        REFERENCES halley.suscripcion(id),
    integracion_anterior BIGINT NOT NULL
        REFERENCES halley.integracion(id),
    integracion_nueva BIGINT NOT NULL
        REFERENCES halley.integracion(id),
    consulta_anterior_id UUID NOT NULL
        REFERENCES halley.consulta_ejecucion(id),
    consulta_nueva_id UUID NOT NULL
        REFERENCES halley.consulta_ejecucion(id),
    motivo TEXT NOT NULL,
    creada_en TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (suscripcion_id, integracion_nueva),
    CHECK (integracion_anterior <> integracion_nueva)
);

CREATE TABLE halley.alerta_lectura (
    alerta_id BIGINT PRIMARY KEY
        REFERENCES halley.alerta(id),
    leida_en TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX suscripcion_investigador_idx
ON halley.suscripcion (investigador_id, activa);

CREATE INDEX alerta_suscripcion_idx
ON halley.alerta (suscripcion_id, id);

GRANT SELECT, INSERT ON
    halley.investigador,
    halley.suscripcion,
    halley.evaluacion_suscripcion,
    halley.alerta,
    halley.alerta_lectura
TO halley_app;

GRANT UPDATE (activa) ON halley.suscripcion TO halley_app;
GRANT USAGE ON SEQUENCE halley.alerta_id_seq TO halley_app;

COMMIT;