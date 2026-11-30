package halley;

import com.fasterxml.jackson.databind.JsonNode;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.Map;

public final class ReferenceRepository {

    private ReferenceRepository() {
    }

    // Participa en la transacción del importador; no hace commit.
    public static long save(
            Connection connection,
            JsonNode references,
            Map<String, Long> sources
    ) throws SQLException {

        long version;

        try (PreparedStatement statement = connection.prepareStatement("""
                INSERT INTO halley.version_referencia (descripcion)
                VALUES (?)
                RETURNING id
                """)) {

            statement.setString(1, "Referencias importadas mediante Haskell");

            try (ResultSet result = statement.executeQuery()) {
                if (!result.next()) {
                    throw new SQLException("No se creó la versión.");
                }
                version = result.getLong(1);
            }
        }

        for (String filename : new String[]{
                "personal.csv", "estacion.csv"
        }) {
            Long source = sources.get(filename);

            if (source == null) {
                throw new SQLException(
                        "Falta la fuente de referencia: " + filename
                );
            }

            execute(connection, """
                    INSERT INTO halley.version_referencia_fuente
                        (version_id, fuente_id)
                    VALUES (?, ?)
                    """, version, source);
        }

        String[][] modules = {
                {"COM", "Comedor"},
                {"DOR", "Dormitorios"},
                {"LAB-A", "Laboratorio A"},
                {"LAB-B", "Laboratorio B"},
                {"GEN", "Generadores"},
                {"RAD", "Sala de radio"},
                {"ALM", "Almacén"},
                {"EXT", "Exterior"}
        };

        for (String[] module : modules) {
            execute(connection, """
                    INSERT INTO halley.modulo (version_id, codigo, nombre)
                    VALUES (?, ?, ?)
                    """, version, module[0], module[1]);
        }

        for (JsonNode person : references.path("personnel")) {
            String card = text(person, "card");

            // Clave interna del titular en esta versión.
            String personId = "titular:" + card;

            execute(connection, """
                    INSERT INTO halley.persona
                        (version_id, id, nombre, cargo)
                    VALUES (?, ?, ?, ?)
                    """, version, personId,
                    text(person, "name"), text(person, "role"));

            execute(connection, """
                    INSERT INTO halley.tarjeta
                        (version_id, id, persona_id)
                    VALUES (?, ?, ?)
                    """, version, card, personId);
        }

        for (JsonNode door : references.path("doors")) {
            if (!door.path("reader").isBoolean()) {
                throw new SQLException("Lector de puerta inválido.");
            }

            execute(connection, """
                    INSERT INTO halley.puerta
                        (version_id, codigo, modulo_1, modulo_2, lector_tarjeta)
                    VALUES (?, ?, ?, ?, ?)
                    """, version, text(door, "code"),
                    text(door, "from"), text(door, "to"),
                    door.path("reader").asBoolean());
        }

        for (JsonNode person : references.path("personnel")) {
            if (!person.path("access").isArray()) {
                throw new SQLException("Lista de permisos inválida.");
            }

            for (JsonNode door : person.path("access")) {
                if (!door.isTextual() || door.asText().isBlank()) {
                    throw new SQLException("Permiso de puerta inválido.");
                }

                execute(connection, """
                        INSERT INTO halley.autorizacion
                            (version_id, tarjeta_id, puerta_codigo)
                        VALUES (?, ?, ?)
                        """, version, text(person, "card"), door.asText());
            }
        }

        return version;
    }

    static String text(JsonNode node, String field) throws SQLException {
        JsonNode value = node.path(field);

        if (!value.isTextual() || value.asText().isBlank()) {
            throw new SQLException("Campo textual inválido: " + field);
        }

        return value.asText();
    }

    static void execute(
            Connection connection, String sql, Object... parameters
    ) throws SQLException {

        try (PreparedStatement statement =
                     connection.prepareStatement(sql)) {
            for (int index = 0; index < parameters.length; index++) {
                statement.setObject(index + 1, parameters[index]);
            }

            statement.executeUpdate();
        }
    }
}