package halley;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;

import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.nio.charset.StandardCharsets;
import java.util.HexFormat;
import java.util.UUID;

// HAL-028: registra correcciones sin alterar la evidencia original,
// materializa la vista corregida como una integración hija y publica
// revisiones inmutables. La evidencia original nunca se modifica: la
// corrección vive aparte y la vista corregida es una integración nueva
// que hereda los eventos y aplica el cambio declarado.
public final class CorrectionService {

    private static final ObjectMapper JSON = new ObjectMapper();

    private final String password;

    public CorrectionService(String password) {
        this.password = password;
    }

    private Connection connect() throws SQLException {
        return DriverManager.getConnection(
                "jdbc:postgresql://127.0.0.1:5432/halley7",
                "halley_java",
                password
        );
    }

    // Registra una corrección y construye la vista corregida a partir
    // de una integración original completada. Devuelve el identificador
    // de la corrección, la integración corregida y la revisión publicada.
    public ObjectNode apply(
            long originalIntegrationId,
            String agency,
            String reason,
            String target,
            JsonNode applicationData
    ) throws SQLException {

        if (agency == null || agency.isBlank() || agency.length() > 120) {
            throw new IllegalArgumentException("Agencia inválida.");
        }
        if (reason == null || reason.isBlank() || reason.length() > 500) {
            throw new IllegalArgumentException("Motivo inválido.");
        }
        if (!java.util.Set.of(
                "reloj_lector", "identidad_tarjeta",
                "temperatura_sensor", "otro").contains(target)) {
            throw new IllegalArgumentException("Objetivo inválido.");
        }
        if (applicationData == null || !applicationData.isObject()) {
            throw new IllegalArgumentException(
                    "Los datos de aplicación deben ser un objeto JSON."
            );
        }

        try (Connection connection = connect()) {
            connection.setAutoCommit(false);

            try {
                long referenceVersion = completedReferenceVersion(
                        connection, originalIntegrationId
                );

                // 1) Registrar la corrección (fila inmutable).
                long correctionId = insertCorrection(
                        connection, agency, reason, target, applicationData
                );

                // 2) Crear la integración corregida como hija de la
                //    original. Hereda eventos, orígenes y anomalías sin
                //    tocar la original.
                long correctedId = createIntegration(
                        connection, referenceVersion
                );

                SnapshotRepository.inherit(
                        connection, originalIntegrationId, correctedId
                );

                // 3) Aplicar el cambio declarado sobre la copia corregida.
                //    La original queda intacta.
                int affected = applyToEvents(
                        connection, correctedId, target, applicationData
                );

                completeIntegration(connection, correctedId);

                // 4) Registrar la aplicación de la corrección.
                ReferenceRepository.execute(connection, """
                        INSERT INTO halley.aplicacion_correccion
                            (correccion_id, integracion_corregida_id,
                             integracion_original_id)
                        VALUES (?, ?, ?)
                        """, correctionId, correctedId, originalIntegrationId);

                // 5) Publicar la revisión corregida inmutable, sellada
                //    con un hash de su contenido.
                UUID revisionId = publishRevision(
                        connection, correctedId, referenceVersion,
                        "corrected", correctionId
                );

                connection.commit();

                ObjectNode response = JSON.createObjectNode();
                response.put("correction_id", correctionId);
                response.put("original_integration_id", originalIntegrationId);
                response.put("corrected_integration_id", correctedId);
                response.put("revision_id", revisionId.toString());
                response.put("events_adjusted", affected);
                response.put("view", "corrected");
                return response;

            } catch (SQLException | RuntimeException exception) {
                connection.rollback();
                throw exception;
            }
        }
    }

    // Publica una revisión original para una integración completada,
    // de modo que la vista original también sea una revisión formal e
    // inmutable, no solo la etiqueta integration:N.
    public ObjectNode publishOriginal(long integrationId)
            throws SQLException {

        try (Connection connection = connect()) {
            connection.setAutoCommit(false);

            try {
                long referenceVersion = completedReferenceVersion(
                        connection, integrationId
                );

                UUID revisionId = publishRevision(
                        connection, integrationId, referenceVersion,
                        "original", 0
                );

                connection.commit();

                ObjectNode response = JSON.createObjectNode();
                response.put("revision_id", revisionId.toString());
                response.put("integration_id", integrationId);
                response.put("view", "original");
                return response;

            } catch (SQLException | RuntimeException exception) {
                connection.rollback();
                throw exception;
            }
        }
    }

    private static long completedReferenceVersion(
            Connection connection, long integrationId
    ) throws SQLException {

        try (PreparedStatement statement = connection.prepareStatement("""
                SELECT version_referencia_id
                FROM halley.integracion
                WHERE id = ? AND estado = 'completada'
                """)) {

            statement.setLong(1, integrationId);

            try (ResultSet result = statement.executeQuery()) {
                if (!result.next()) {
                    throw new IllegalArgumentException(
                            "La integración completada no existe."
                    );
                }
                return result.getLong(1);
            }
        }
    }

    private long insertCorrection(
            Connection connection, String agency, String reason,
            String target, JsonNode applicationData
    ) throws SQLException {

        try (PreparedStatement statement = connection.prepareStatement("""
                INSERT INTO halley.correccion
                    (agencia, motivo, objetivo, datos_aplicacion)
                VALUES (?, ?, ?, ?::jsonb)
                RETURNING id
                """)) {

            statement.setString(1, agency.strip());
            statement.setString(2, reason.strip());
            statement.setString(3, target);
            statement.setString(4, applicationData.toString());

            try (ResultSet result = statement.executeQuery()) {
                if (!result.next()) {
                    throw new SQLException("No se registró la corrección.");
                }
                return result.getLong(1);
            }
        }
    }

    private long createIntegration(
            Connection connection, long referenceVersion
    ) throws SQLException {

        try (PreparedStatement statement = connection.prepareStatement("""
                INSERT INTO halley.integracion
                    (version_referencia_id, version_normalizador, estado)
                VALUES (?, 'correccion-hal028', 'procesando')
                RETURNING id
                """)) {

            statement.setLong(1, referenceVersion);

            try (ResultSet result = statement.executeQuery()) {
                if (!result.next()) {
                    throw new SQLException(
                            "No se creó la integración corregida."
                    );
                }
                return result.getLong(1);
            }
        }
    }

    private void completeIntegration(
            Connection connection, long integrationId
    ) throws SQLException {

        ReferenceRepository.execute(connection, """
                UPDATE halley.integracion
                SET estado = 'completada',
                    finalizada_en = CURRENT_TIMESTAMP
                WHERE id = ?
                """, integrationId);
    }

    // Aplica la corrección a los eventos de la integración corregida.
    // Hoy se implementa el desfase de reloj de un lector: desplaza el
    // tiempo de los eventos de tarjeta de ese lector. Devuelve cuántos
    // eventos se ajustaron. Otros objetivos se registran, pero no
    // desplazan tiempos hasta que su interpretación esté definida.
    private int applyToEvents(
            Connection connection, long correctedId,
            String target, JsonNode applicationData
    ) throws SQLException {

        if (!"reloj_lector".equals(target)) {
            // La corrección queda registrada y la vista corregida existe;
            // el ajuste concreto de este objetivo se definirá con el
            // colaborador 1 para sus inferencias.
            return 0;
        }

        JsonNode readerNode = applicationData.path("lector");
        JsonNode offsetNode = applicationData.path("desfase_segundos");

        if (!readerNode.isTextual()
                || !offsetNode.isIntegralNumber()) {
            throw new IllegalArgumentException(
                    "reloj_lector requiere 'lector' y 'desfase_segundos'."
            );
        }

        String reader = readerNode.asText();
        long offsetSeconds = offsetNode.asLong();

        if (offsetSeconds < -86400 || offsetSeconds > 86400) {
            throw new IllegalArgumentException(
                    "El desfase está fuera de rango."
            );
        }

        // Los eventos de tarjeta guardan la puerta usada en datos->>'door'.
        // Solo se ajustan los eventos de esa puerta en la copia corregida.
        try (PreparedStatement statement = connection.prepareStatement("""
                UPDATE halley.evento
                SET tiempo_inicio =
                        tiempo_inicio + make_interval(secs => ?),
                    tiempo_fin =
                        tiempo_fin + make_interval(secs => ?),
                    supuestos = supuestos || ?::jsonb
                WHERE integracion_id = ?
                  AND tipo = 'card_access'
                  AND datos->>'door' = ?
                  AND tiempo_inicio IS NOT NULL
                """)) {

            ObjectNode note = JSON.createObjectNode();
            note.put(
                    "correccion",
                    "reloj_lector " + reader
                            + " desplazado " + offsetSeconds + "s"
            );

            statement.setLong(1, offsetSeconds);
            statement.setLong(2, offsetSeconds);
            statement.setString(3,
                    JSON.createArrayNode().add(note).toString());
            statement.setLong(4, correctedId);
            statement.setString(5, reader);

            return statement.executeUpdate();
        }
    }

    // Publica una revisión inmutable. El sello es el hash SHA-256 del
    // contenido observable de la revisión (integración, versión, vista
    // y la secuencia ordenada de sus eventos). Dos publicaciones del
    // mismo contenido producen el mismo sello; cualquier alteración lo
    // cambiaría, de modo que la revisión es comprobable además de
    // protegida por los triggers de inmutabilidad.
    private UUID publishRevision(
            Connection connection, long integrationId,
            long referenceVersion, String view, long correctionId
    ) throws SQLException {

        UUID revisionId = UUID.randomUUID();
        String label = "revision:" + view + ":" + integrationId
                + ":" + revisionId;
        String seal = sealOf(connection, integrationId, view);

        try (PreparedStatement statement = connection.prepareStatement("""
                INSERT INTO halley.revision
                    (id, etiqueta, integracion_id,
                     version_referencia_id, vista, sello_sha256)
                VALUES (?, ?, ?, ?, ?, ?)
                """)) {

            statement.setObject(1, revisionId);
            statement.setString(2, label);
            statement.setLong(3, integrationId);
            statement.setLong(4, referenceVersion);
            statement.setString(5, view);
            statement.setString(6, seal);
            statement.executeUpdate();
        }

        if (correctionId > 0) {
            ReferenceRepository.execute(connection, """
                    INSERT INTO halley.revision_correccion
                        (revision_id, correccion_id)
                    VALUES (?, ?)
                    """, revisionId, correctionId);
        }

        return revisionId;
    }

    private String sealOf(
            Connection connection, long integrationId, String view
    ) throws SQLException {

        StringBuilder material = new StringBuilder();
        material.append(view).append('|')
                .append(integrationId).append('\n');

        try (PreparedStatement statement = connection.prepareStatement("""
                SELECT clave_normalizador, tipo,
                       COALESCE(tiempo_inicio::text, ''),
                       COALESCE(tiempo_fin::text, ''),
                       datos::text
                FROM halley.evento
                WHERE integracion_id = ?
                ORDER BY clave_normalizador
                """)) {

            statement.setLong(1, integrationId);

            try (ResultSet result = statement.executeQuery()) {
                while (result.next()) {
                    material.append(result.getString(1)).append('|')
                            .append(result.getString(2)).append('|')
                            .append(result.getString(3)).append('|')
                            .append(result.getString(4)).append('|')
                            .append(result.getString(5)).append('\n');
                }
            }
        }

        try {
            return HexFormat.of().formatHex(
                    MessageDigest.getInstance("SHA-256").digest(
                            material.toString().getBytes(
                                    StandardCharsets.UTF_8
                            )
                    )
            );
        } catch (NoSuchAlgorithmException exception) {
            throw new IllegalStateException(
                    "SHA-256 no disponible.", exception
            );
        }
    }
}
