BEGIN;

ALTER TABLE halley.evento
DROP CONSTRAINT evento_precision_temporal_check;

ALTER TABLE halley.evento
ADD CONSTRAINT evento_precision_temporal_check
CHECK (
    precision_temporal IN (
        'exacta', 'dia', 'minuto', 'aproximada', 'desconocida'
    )
);

CREATE TABLE halley.version_referencia_fuente (
    version_id BIGINT NOT NULL
        REFERENCES halley.version_referencia(id),
    fuente_id BIGINT NOT NULL
        REFERENCES halley.fuente(id),
    PRIMARY KEY (version_id, fuente_id)
);

GRANT SELECT, INSERT
ON halley.version_referencia_fuente
TO halley_app;

COMMIT;