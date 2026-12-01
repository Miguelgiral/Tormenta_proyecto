package halley;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ArrayNode;
import com.fasterxml.jackson.databind.node.ObjectNode;

import java.io.IOException;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.UUID;

// HAL-028: lee revisiones publicadas y reconstruye respuestas
// históricas. La reconstrucción no se limita a recuperar el texto
// guardado: vuelve a ejecutar la misma solicitud contra el motor sobre
// la misma instantánea y compara el resultado con el que se entregó,
// de modo que la respuesta histórica queda demostrada, no solo citada.
public final class RevisionQueryService {

    private static final ObjectMapper JSON = new ObjectMapper();

    private final String password;

    public RevisionQueryService(String password) {
        this.password = password;
    }

    private Connection connect() throws SQLException {
        return DriverManager.getConnection(
                "jdbc:postgresql://127.0.0.1:5432/halley7",
                "halley_java",
                password
        );
    }

    // Lista las revisiones publicadas, con su vista y, para las
    // corregidas, las correcciones que las componen.
    public ObjectNode listRevisions() throws SQLException {
        ObjectNode response = JSON.createObjectNode();
        ArrayNode items = response.putArray("revisions");

        try (Connection connection = connect();
             PreparedStatement statement = connection.prepareStatement("""
                     SELECT r.id, r.etiqueta, r.integracion_id,
                            r.vista, r.sello_sha256, r.publicada_en
                     FROM halley.revision r
                     ORDER BY r.publicada_en DESC, r.etiqueta
                     LIMIT 100
                     """);
             ResultSet result = statement.executeQuery()) {

            while (result.next()) {
                ObjectNode item = items.addObject();
                UUID revisionId = result.getObject("id", UUID.class);
                item.put("revision_id", revisionId.toString());
                item.put("label", result.getString("etiqueta"));
                item.put("integration_id", result.getLong("integracion_id"));
                item.put("view", result.getString("vista"));
                item.put("seal", result.getString("sello_sha256"));
                item.set(
                        "corrections",
                        correctionsOf(connection, revisionId)
                );
            }
        }

        return response;
    }

    private ArrayNode correctionsOf(
            Connection connection, UUID revisionId
    ) throws SQLException {

        ArrayNode corrections = JSON.createArrayNode();

        try (PreparedStatement statement = connection.prepareStatement("""
                SELECT c.id, c.agencia, c.motivo, c.objetivo,
                       c.datos_aplicacion
                FROM halley.revision_correccion rc
                JOIN halley.correccion c ON c.id = rc.correccion_id
                WHERE rc.revision_id = ?
                ORDER BY c.id
                """)) {

            statement.setObject(1, revisionId);

            try (ResultSet result = statement.executeQuery()) {
                while (result.next()) {
                    ObjectNode correction = corrections.addObject();
                    correction.put("correction_id", result.getLong("id"));
                    correction.put("agency", result.getString("agencia"));
                    correction.put("reason", result.getString("motivo"));
                    correction.put("target", result.getString("objetivo"));
                    correction.set(
                            "application",
                            JSON.readTree(
                                    result.getString("datos_aplicacion")
                            )
                    );
                }
            }
        } catch (IOException exception) {
            throw new SQLException(
                    "Datos de corrección ilegibles.", exception
            );
        }

        return corrections;
    }

    // Reconstruye una respuesta histórica. Recupera la solicitud exacta
    // y la respuesta guardada, vuelve a ejecutar la solicitud contra el
    // motor sobre la misma integración y compara ambos resultados.
    public ObjectNode reconstruct(UUID queryId)
            throws SQLException, IOException {

        String requestText;
        String storedResponseText;
        long integrationId;

        try (Connection connection = connect()) {
            connection.setReadOnly(true);

            try (PreparedStatement statement = connection.prepareStatement("""
                    SELECT c.integracion_id, c.solicitud_texto,
                           r.respuesta_texto
                    FROM halley.consulta_ejecucion c
                    JOIN halley.respuesta_ejecucion r
                      ON r.consulta_id = c.id
                    WHERE c.id = ?
                    """)) {

                statement.setObject(1, queryId);

                try (ResultSet result = statement.executeQuery()) {
                    if (!result.next()) {
                        throw new IllegalArgumentException(
                                "La consulta histórica no existe."
                        );
                    }
                    integrationId = result.getLong("integracion_id");
                    requestText = result.getString("solicitud_texto");
                    storedResponseText = result.getString("respuesta_texto");
                }
            }
        }

        // Volver a ejecutar la misma solicitud contra el motor.
        String replayedText;

        try (PrologClient client = new PrologClient(
                Path.of("C:/Program Files/swipl/bin/swipl.exe"),
                Path.of("prolog/src/servidor.pl"))) {

            replayedText = client.request(requestText, 5);
        }

        JsonNode stored = JSON.readTree(storedResponseText);
        JsonNode replayed = JSON.readTree(replayedText);

        // Se comparan los hallazgos y el desenlace, no los campos
        // volátiles como el identificador de solicitud, que cambian en
        // cada ejecución sin alterar la conclusión forense.
        boolean reproduced =
                stored.path("payload").path("outcome")
                        .equals(replayed.path("payload").path("outcome"))
                && stored.path("payload").path("findings")
                        .equals(replayed.path("payload").path("findings"))
                && stored.path("payload").path("evidence_ids")
                        .equals(replayed.path("payload").path("evidence_ids"));

        ObjectNode response = JSON.createObjectNode();
        response.put("query_id", queryId.toString());
        response.put("integration_id", integrationId);
        response.put("reproduced", reproduced);
        response.set("stored_response", stored);
        response.set("replayed_response", replayed);

        if (!reproduced) {
            // La evidencia histórica se conserva aunque el motor cambie;
            // la discrepancia se declara en lugar de ocultarse.
            response.put(
                    "note",
                    "El motor actual no reprodujo la conclusión histórica; "
                            + "se conserva la respuesta original entregada."
            );
        }

        return response;
    }
}
