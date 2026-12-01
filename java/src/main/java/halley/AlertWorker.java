package halley;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;

import java.io.Console;
import java.io.IOException;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.UUID;

public final class AlertWorker {

    private static final ObjectMapper JSON = new ObjectMapper();

    private final String password;
    private final QueryService queries;

    private AlertWorker(String password) {
        this.password = password;
        this.queries = new QueryService(password);
    }

    public static void main(String[] args) throws Exception {
        if (args.length > 1
                || (args.length == 1 && !"--once".equals(args[0]))) {
            throw new IllegalArgumentException("Uso: AlertWorker [--once]");
        }

        Console console = System.console();

        if (console == null) {
            throw new IOException("Ejecuta Java desde la terminal.");
        }

        char[] secret = console.readPassword(
                "Contraseña PostgreSQL de halley_java: "
        );

        if (secret == null) {
            throw new IOException("No se recibió contraseña.");
        }

        try {
            new AlertWorker(new String(secret)).run(args.length == 1);
        } finally {
            Arrays.fill(secret, '\0');
        }
    }

    private Connection connect() throws SQLException {
        return DriverManager.getConnection(
                "jdbc:postgresql://127.0.0.1:5432/halley7",
                "halley_java",
                password
        );
    }

    private void run(boolean once) throws Exception {
        // Un único evaluador activo evita evaluaciones duplicadas.
        // PostgreSQL libera este bloqueo si el proceso se desconecta.
        try (Connection lockConnection = connect();
             PreparedStatement lock = lockConnection.prepareStatement(
                     "SELECT pg_try_advisory_lock(260026)"
             );
             ResultSet result = lock.executeQuery()) {

            result.next();

            if (!result.getBoolean(1)) {
                throw new IOException("Ya hay un evaluador de alertas activo.");
            }

            do {
                int evaluated = 0;

                for (UUID subscription : subscriptions()) {
                    // Procesar en orden las publicaciones aún no evaluadas.
                    while (evaluateNext(subscription)) {
                        evaluated++;
                    }
                }

                System.out.println("Evaluaciones completadas: " + evaluated);

                if (!once) {
                    Thread.sleep(2000);
                }
            } while (!once);
        }
    }

    private List<UUID> subscriptions() throws SQLException {
        List<UUID> ids = new ArrayList<>();

        try (Connection connection = connect();
             PreparedStatement statement = connection.prepareStatement("""
                     SELECT id FROM halley.suscripcion
                     WHERE activa
                     ORDER BY creada_en, id
                     """);
             ResultSet result = statement.executeQuery()) {

            while (result.next()) {
                ids.add(result.getObject(1, UUID.class));
            }
        }

        return ids;
    }

    private boolean evaluateNext(UUID subscription) throws Exception {
        try (Connection connection = connect()) {
            connection.setAutoCommit(false);

            try {
                UUID investigator;
                JsonNode originalRequest;

                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             SELECT s.investigador_id, q.solicitud
                             FROM halley.suscripcion s
                             JOIN halley.consulta_ejecucion q
                               ON q.id = s.consulta_id
                             WHERE s.id = ? AND s.activa
                             FOR UPDATE OF s
                             """)) {

                    statement.setObject(1, subscription);

                    try (ResultSet result = statement.executeQuery()) {
                        if (!result.next()) {
                            connection.commit();
                            return false;
                        }

                        investigator = result.getObject(
                                "investigador_id", UUID.class
                        );
                        originalRequest = JSON.readTree(
                                result.getString("solicitud")
                        );
                    }
                }

                long previousIntegration;
                UUID previousQuery;
                JsonNode previousResponse;

                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             SELECT e.integracion_id,
                                    e.consulta_evaluada_id,
                                    r.respuesta
                             FROM halley.evaluacion_suscripcion e
                             JOIN halley.respuesta_ejecucion r
                               ON r.consulta_id = e.consulta_evaluada_id
                             WHERE e.suscripcion_id = ?
                             ORDER BY e.integracion_id DESC
                             LIMIT 1
                             """)) {

                    statement.setObject(1, subscription);

                    try (ResultSet result = statement.executeQuery()) {
                        if (!result.next()) {
                            throw new SQLException(
                                    "La suscripción no tiene evaluación inicial."
                            );
                        }

                        previousIntegration =
                                result.getLong("integracion_id");
                        previousQuery = result.getObject(
                                "consulta_evaluada_id", UUID.class
                        );
                        previousResponse = JSON.readTree(
                                result.getString("respuesta")
                        );
                    }
                }

                Long nextIntegration = nextIntegration(
                        connection, previousIntegration
                );

                if (nextIntegration == null) {
                    connection.commit();
                    return false;
                }

                JsonNode question = originalRequest
                        .path("payload").path("question");

                JsonNode parameters = question.path("parameters");
                JsonNode currentResponse;

                switch (question.path("type").asText()) {
                    case "route_possible" ->
                        currentResponse = queries.route(
                                nextIntegration,
                                parameters.path("from").asText(),
                                parameters.path("to").asText(),
                                parameters.path("available_seconds").asInt(),
                                investigator
                        );

                    case "temperature_below" ->
                        currentResponse =
                                new TemperatureQueryService(password).below(
                                        nextIntegration,
                                        parameters.path("sensor").asText(),
                                        parameters.path("at_epoch").asLong(),
                                        parameters.path("threshold").asDouble(),
                                        investigator
                                );

                    default -> {
                        String type = question.path("type").asText();

                        if (!ForensicQueryService.TYPES.contains(type)) {
                            throw new IOException(
                                    "Tipo de pregunta no soportado por el evaluador.");
                        }

                        currentResponse =
                                new ForensicQueryService(password).evaluate(
                                        nextIntegration,
                                        type,
                                        parameters,
                                        investigator
                                );
                    }
                }

                UUID currentQuery = UUID.fromString(
                        currentResponse.path("payload")
                                .path("query_id").asText()
                );

                boolean changed = !semantic(previousResponse)
                        .equals(semantic(currentResponse));

                ReferenceRepository.execute(connection, """
                        INSERT INTO halley.evaluacion_suscripcion
                            (suscripcion_id, integracion_id, consulta_evaluada_id)
                        VALUES (?, ?, ?)
                        """, subscription, nextIntegration, currentQuery);

                if (changed) {
                    ReferenceRepository.execute(connection, """
                            INSERT INTO halley.alerta (
                                suscripcion_id,
                                integracion_anterior,
                                integracion_nueva,
                                consulta_anterior_id,
                                consulta_nueva_id,
                                motivo
                            )
                            VALUES (?, ?, ?, ?, ?, ?)
                            """, subscription, previousIntegration,
                            nextIntegration, previousQuery, currentQuery,
                            "Cambió el resultado, su evidencia, sus supuestos o sus límites.");
                }

                connection.commit();

                System.out.println(
                        "Suscripción " + subscription
                                + " · integración " + nextIntegration
                                + " · alerta " + changed
                );

                return true;

            } catch (Exception exception) {
                try {
                    connection.rollback();
                } catch (SQLException rollbackError) {
                    exception.addSuppressed(rollbackError);
                }
                throw exception;
            }
        }
    }

    private static Long nextIntegration(
            Connection connection, long previous
    ) throws SQLException {

        try (PreparedStatement statement = connection.prepareStatement("""
                WITH RECURSIVE camino(id, nivel, visitados) AS (
                    SELECT integracion_id, 0,
                           ARRAY[integracion_id]::bigint[]
                    FROM halley.estado_investigacion
                    WHERE id = 1

                    UNION ALL

                    SELECT p.padre_id, c.nivel + 1,
                           c.visitados || p.padre_id
                    FROM camino c
                    JOIN halley.integracion_padre p
                      ON p.integracion_id = c.id
                    WHERE c.id <> ?
                      AND NOT (p.padre_id = ANY(c.visitados))
                )
                SELECT id
                FROM camino
                WHERE id <> ?
                  AND EXISTS (
                      SELECT 1 FROM camino WHERE id = ?
                  )
                ORDER BY nivel DESC
                LIMIT 1
                """)) {

            statement.setLong(1, previous);
            statement.setLong(2, previous);
            statement.setLong(3, previous);

            try (ResultSet result = statement.executeQuery()) {
                return result.next() ? result.getLong(1) : null;
            }
        }
    }

    private static ObjectNode semantic(JsonNode response) {
        JsonNode payload = response.path("payload");
        ObjectNode comparable = JSON.createObjectNode();

        for (String field : new String[]{
                "outcome", "findings", "evidence_ids",
                "assumptions", "limitations"
        }) {
            comparable.set(field, payload.path(field));
        }

        return comparable;
    }
}