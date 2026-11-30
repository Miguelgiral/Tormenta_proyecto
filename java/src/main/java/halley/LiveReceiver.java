package halley;

import com.fasterxml.jackson.databind.DeserializationFeature;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;

import java.io.IOException;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.OffsetDateTime;
import java.util.Arrays;
import java.util.HexFormat;
import java.util.Set;
import java.util.UUID;

public final class LiveReceiver {

    private static final ObjectMapper JSON = new ObjectMapper()
            .enable(DeserializationFeature.FAIL_ON_TRAILING_TOKENS)
            .enable(
                    com.fasterxml.jackson.core.JsonParser.Feature
                            .STRICT_DUPLICATE_DETECTION
            );

    private final String password;

    public static final class Conflict extends IllegalArgumentException {
        public Conflict() {
            super("El identificador ya existe con otro contenido.");
        }
    }

    public LiveReceiver(String password) {
        this.password = password;
    }

    public ObjectNode receive(byte[] original)
            throws IOException, SQLException {

        JsonNode reading = JSON.readTree(original);

        if (reading == null || !reading.isObject()
                || !reading.path("reading_id").isTextual()
                || !reading.path("type").isTextual()
                || !reading.path("payload").isObject()) {
            throw new IllegalArgumentException(
                    "Se requieren reading_id, type y payload."
            );
        }

        UUID id = UUID.fromString(reading.path("reading_id").asText());
        String type = reading.path("type").asText();

        if (!Set.of("tarjetas", "presencia", "temperatura").contains(type)) {
            throw new IllegalArgumentException(
                    "Tipo de lectura no admitido."
            );
        }

        try (Connection connection = DriverManager.getConnection(
                "jdbc:postgresql://127.0.0.1:5432/halley7",
                "halley_java",
                password)) {

            connection.setAutoCommit(false);

            try {
                ObjectNode existing = findExisting(
                        connection, id, type, original
                );

                if (existing != null) {
                    connection.commit();
                    return existing;
                }

                long sourceId = insertSource(
                        connection, id, original
                );

                OffsetDateTime receivedAt;

                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             INSERT INTO halley.lectura_vivo
                                 (id, fuente_id, tipo)
                             VALUES (?, ?, ?)
                             RETURNING recibida_en
                             """)) {

                    statement.setObject(1, id);
                    statement.setLong(2, sourceId);
                    statement.setString(3, type);

                    try (ResultSet result = statement.executeQuery()) {
                        if (!result.next()) {
                            throw new SQLException(
                                    "No se obtuvo confirmación de inserción."
                            );
                        }

                        receivedAt = result.getObject(
                                1, OffsetDateTime.class
                        );
                    }
                }

                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             INSERT INTO halley.procesamiento_vivo
                                 (lectura_id)
                             VALUES (?)
                             """)) {

                    statement.setObject(1, id);
                    statement.executeUpdate();
                }

                connection.commit();

                return acknowledgement(
                        id, sourceId, receivedAt, false
                );

            } catch (SQLException exception) {
                connection.rollback();

                // Dos solicitudes concurrentes podrían intentar insertar
                // el mismo UUID. Tras revertir, comprobar el ganador.
                if ("23505".equals(exception.getSQLState())) {
                    ObjectNode existing = findExisting(
                            connection, id, type, original
                    );

                    if (existing != null) {
                        connection.commit();
                        return existing;
                    }
                }

                throw exception;

            } catch (RuntimeException exception) {
                connection.rollback();
                throw exception;
            }
        }
    }

    private static ObjectNode findExisting(
            Connection connection,
            UUID id,
            String type,
            byte[] original
    ) throws SQLException {

        try (PreparedStatement statement = connection.prepareStatement("""
                SELECT l.fuente_id, l.tipo, l.recibida_en, f.contenido
                FROM halley.lectura_vivo l
                JOIN halley.fuente f ON f.id = l.fuente_id
                WHERE l.id = ?
                """)) {

            statement.setObject(1, id);

            try (ResultSet result = statement.executeQuery()) {
                if (!result.next()) {
                    return null;
                }

                if (!type.equals(result.getString("tipo"))
                        || !Arrays.equals(
                                original, result.getBytes("contenido"))) {
                    throw new Conflict();
                }

                return acknowledgement(
                        id,
                        result.getLong("fuente_id"),
                        result.getObject(
                                "recibida_en", OffsetDateTime.class
                        ),
                        true
                );
            }
        }
    }

    private static long insertSource(
            Connection connection,
            UUID id,
            byte[] content
    ) throws SQLException {

        String hash;

        try {
            hash = HexFormat.of().formatHex(
                    MessageDigest.getInstance("SHA-256").digest(content)
            );
        } catch (NoSuchAlgorithmException exception) {
            throw new IllegalStateException(
                    "SHA-256 no está disponible.", exception
            );
        }

        try (PreparedStatement statement = connection.prepareStatement("""
                INSERT INTO halley.fuente
                    (nombre, tipo, contenido, sha256)
                VALUES (?, 'evidencia', ?, ?)
                RETURNING id
                """)) {

            statement.setString(1, "live-" + id + ".json");
            statement.setBytes(2, content);
            statement.setString(3, hash);

            try (ResultSet result = statement.executeQuery()) {
                if (!result.next()) {
                    throw new SQLException(
                            "No se obtuvo el identificador de la fuente."
                    );
                }

                return result.getLong(1);
            }
        }
    }

    private static ObjectNode acknowledgement(
            UUID id,
            long sourceId,
            OffsetDateTime receivedAt,
            boolean duplicate
    ) {
        ObjectNode result = JSON.createObjectNode();
        result.put("status", "stored");
        result.put("reading_id", id.toString());
        result.put("source_id", sourceId);
        result.put("received_at", receivedAt.toInstant().toString());
        result.put("duplicate", duplicate);
        return result;
    }
}