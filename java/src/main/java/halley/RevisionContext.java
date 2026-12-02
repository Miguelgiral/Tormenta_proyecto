package halley;

import com.fasterxml.jackson.databind.node.ObjectNode;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.UUID;

public record RevisionContext(UUID id, String view) {

    public static RevisionContext ensure(
            String password, long integrationId
    ) throws SQLException {

        try (Connection connection = LocalConfig.connect(password)) {
            connection.setAutoCommit(false);

            try {
                // Serializa la creación automática de revisiones.
                try (PreparedStatement lock = connection.prepareStatement(
                        "SELECT pg_advisory_xact_lock(320032)"
                )) {
                    lock.execute();
                }

                long referenceVersion;

                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             SELECT version_referencia_id
                             FROM halley.integracion
                             WHERE id = ? AND estado = 'completada'
                             """)) {

                    statement.setLong(1, integrationId);

                    try (ResultSet result = statement.executeQuery()) {
                        if (!result.next()) {
                            throw new IllegalArgumentException(
                                    "Integración completada inexistente."
                            );
                        }
                        referenceVersion = result.getLong(1);
                    }
                }

                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             SELECT id, vista
                             FROM halley.revision
                             WHERE integracion_id = ?
                             ORDER BY publicada_en DESC, id
                             LIMIT 1
                             """)) {

                    statement.setLong(1, integrationId);

                    try (ResultSet result = statement.executeQuery()) {
                        if (result.next()) {
                            RevisionContext context = new RevisionContext(
                                    result.getObject(1, UUID.class),
                                    result.getString(2)
                            );
                            connection.commit();
                            return context;
                        }
                    }
                }

                long correctionId = 0;

                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             SELECT COALESCE(max(correccion_id), 0)
                             FROM halley.aplicacion_correccion
                             WHERE integracion_corregida_id = ?
                             """)) {

                    statement.setLong(1, integrationId);

                    try (ResultSet result = statement.executeQuery()) {
                        result.next();
                        correctionId = result.getLong(1);
                    }
                }

                String view = correctionId == 0 ? "original" : "corrected";

                UUID revisionId = CorrectionService.publishRevision(
                        connection,
                        integrationId,
                        referenceVersion,
                        view,
                        correctionId
                );

                connection.commit();
                return new RevisionContext(revisionId, view);

            } catch (SQLException | RuntimeException exception) {
                connection.rollback();
                throw exception;
            }
        }
    }

    public void apply(ObjectNode request) {
        ObjectNode payload = (ObjectNode) request.path("payload");
        payload.put("revision_id", id.toString());
        payload.put("view", view);
    }

    public static void link(
            Connection connection, ObjectNode request
    ) throws SQLException {

        UUID queryId = UUID.fromString(
                request.path("payload").path("query_id").asText()
        );

        UUID revisionId = UUID.fromString(
                request.path("payload").path("revision_id").asText()
        );

        try (PreparedStatement statement = connection.prepareStatement("""
                INSERT INTO halley.consulta_revision
                    (consulta_id, revision_id)
                SELECT q.id, r.id
                FROM halley.consulta_ejecucion q
                JOIN halley.revision r
                  ON r.integracion_id = q.integracion_id
                 AND r.version_referencia_id = q.version_referencia_id
                 AND r.vista = q.vista
                WHERE q.id = ? AND r.id = ?
                """)) {

            statement.setObject(1, queryId);
            statement.setObject(2, revisionId);

            if (statement.executeUpdate() != 1) {
                throw new SQLException(
                        "La consulta no coincide con su revisión."
                );
            }
        }
    }

    public static String viewOf(
            Connection connection, long integrationId
    ) throws SQLException {

        try (PreparedStatement statement = connection.prepareStatement("""
                SELECT CASE WHEN EXISTS (
                    SELECT 1
                    FROM halley.aplicacion_correccion
                    WHERE integracion_corregida_id = ?
                ) THEN 'corrected' ELSE 'original' END
                """)) {

            statement.setLong(1, integrationId);

            try (ResultSet result = statement.executeQuery()) {
                result.next();
                return result.getString(1);
            }
        }
    }
}