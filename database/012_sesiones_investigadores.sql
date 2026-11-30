BEGIN;

CREATE TABLE halley.sesion_investigador (
    token_sha256 TEXT PRIMARY KEY
        CHECK (token_sha256 ~ '^[0-9a-f]{64}$'),
    investigador_id UUID NOT NULL
        REFERENCES halley.investigador(id),
    creada_en TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    vence_en TIMESTAMPTZ NOT NULL,
    CHECK (vence_en > creada_en)
);

CREATE TABLE halley.consulta_investigador (
    consulta_id UUID PRIMARY KEY
        REFERENCES halley.consulta_ejecucion(id),
    investigador_id UUID NOT NULL
        REFERENCES halley.investigador(id)
);

CREATE INDEX consulta_investigador_idx
ON halley.consulta_investigador (investigador_id, consulta_id);

GRANT SELECT, INSERT ON
    halley.sesion_investigador,
    halley.consulta_investigador
TO halley_app;

COMMIT;