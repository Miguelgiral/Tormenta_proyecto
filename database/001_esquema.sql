-- HAL-004: esquema inicial de Halley-7.
-- Ejecutar conectado a la base halley7.

BEGIN;

CREATE SCHEMA IF NOT EXISTS halley;

CREATE TABLE halley.version_referencia (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    descripcion TEXT NOT NULL,
    creada_en TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE halley.persona (
    version_id BIGINT NOT NULL
        REFERENCES halley.version_referencia(id),
    id TEXT NOT NULL,
    nombre TEXT NOT NULL,
    cargo TEXT NOT NULL,
    PRIMARY KEY (version_id, id)
);

CREATE TABLE halley.tarjeta (
    version_id BIGINT NOT NULL,
    id TEXT NOT NULL,
    persona_id TEXT NOT NULL,
    PRIMARY KEY (version_id, id),
    FOREIGN KEY (version_id, persona_id)
        REFERENCES halley.persona(version_id, id)
);

CREATE TABLE halley.modulo (
    version_id BIGINT NOT NULL
        REFERENCES halley.version_referencia(id),
    codigo TEXT NOT NULL,
    nombre TEXT NOT NULL,
    PRIMARY KEY (version_id, codigo)
);

CREATE TABLE halley.puerta (
    version_id BIGINT NOT NULL,
    codigo TEXT NOT NULL,
    modulo_1 TEXT NOT NULL,
    modulo_2 TEXT NOT NULL,
    lector_tarjeta BOOLEAN NOT NULL,
    PRIMARY KEY (version_id, codigo),
    FOREIGN KEY (version_id, modulo_1)
        REFERENCES halley.modulo(version_id, codigo),
    FOREIGN KEY (version_id, modulo_2)
        REFERENCES halley.modulo(version_id, codigo),
    CHECK (modulo_1 <> modulo_2)
);

CREATE TABLE halley.autorizacion (
    version_id BIGINT NOT NULL,
    tarjeta_id TEXT NOT NULL,
    puerta_codigo TEXT NOT NULL,
    PRIMARY KEY (version_id, tarjeta_id, puerta_codigo),
    FOREIGN KEY (version_id, tarjeta_id)
        REFERENCES halley.tarjeta(version_id, id),
    FOREIGN KEY (version_id, puerta_codigo)
        REFERENCES halley.puerta(version_id, codigo)
);

COMMIT;