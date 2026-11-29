-- Verificación del esquema: todos los datos se revierten.
BEGIN;

DO $$
DECLARE
    version_prueba BIGINT;
BEGIN
    INSERT INTO halley.version_referencia (descripcion)
    VALUES ('Verificacion temporal')
    RETURNING id INTO version_prueba;

    INSERT INTO halley.modulo (version_id, codigo, nombre)
    VALUES (version_prueba, 'PRUEBA', 'Modulo temporal');

    -- Una puerta no puede conectar un módulo consigo mismo.
    BEGIN
        INSERT INTO halley.puerta (
            version_id, codigo, modulo_1, modulo_2, lector_tarjeta
        )
        VALUES (
            version_prueba, 'PUERTA-PRUEBA',
            'PRUEBA', 'PRUEBA', false
        );

        RAISE EXCEPTION 'FALLO: se permitio una puerta al mismo modulo';
    EXCEPTION
        WHEN check_violation THEN
            RAISE NOTICE 'OK: puerta al mismo modulo rechazada';
    END;

    -- Una tarjeta no puede referenciar una persona inexistente.
    BEGIN
        INSERT INTO halley.tarjeta (version_id, id, persona_id)
        VALUES (version_prueba, 'TARJETA-PRUEBA', 'PERSONA-INEXISTENTE');

        RAISE EXCEPTION 'FALLO: se permitio una persona inexistente';
    EXCEPTION
        WHEN foreign_key_violation THEN
            RAISE NOTICE 'OK: persona inexistente rechazada';
    END;
END;
$$;

ROLLBACK;