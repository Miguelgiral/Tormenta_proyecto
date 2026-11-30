package halley;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ArrayNode;
import com.fasterxml.jackson.databind.node.ObjectNode;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.UUID;

public final class SubscriptionService {

    private static final ObjectMapper JSON = new ObjectMapper();

    private final String password;

    public static final class Forbidden extends RuntimeException {
        public Forbidden() {
            super("El recurso no pertenece al investigador.");
        }
    }

    public SubscriptionService(String password) {
        this.password = password;
    }

    private Connection connect() throws SQLException {
        return DriverManager.getConnection(
                "jdbc:postgresql://127.0.0.1:5432/halley7",
                "halley_java",
                password
        );
    }

    public ObjectNode subscribe(UUID investigator, UUID query)
            throws SQLException {

        try (Connection connection = connect()) {
            connection.setAutoCommit(false);

            try {
                long integrationId;

                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             SELECT q.integracion_id
                             FROM halley.consulta_ejecucion q
                             JOIN halley.consulta_investigador propietario
                               ON propietario.consulta_id = q.id
                             JOIN halley.respuesta_ejecucion r
                               ON r.consulta_id = q.id
                             WHERE q.id = ?
                               AND propietario.investigador_id = ?
                             """)) {

                    statement.setObject(1, query);
                    statement.setObject(2, investigator);

                    try (ResultSet result = statement.executeQuery()) {
                        if (!result.next()) {
                            throw new Forbidden();
                        }
                        integrationId = result.getLong(1);
                    }
                }

                UUID proposedId = UUID.randomUUID();

                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             INSERT INTO halley.suscripcion
                                 (id, investigador_id, consulta_id)
                             VALUES (?, ?, ?)
                             ON CONFLICT (investigador_id, consulta_id)
                             DO NOTHING
                             """)) {

                    statement.setObject(1, proposedId);
                    statement.setObject(2, investigator);
                    statement.setObject(3, query);
                    statement.executeUpdate();
                }

                UUID subscriptionId;

                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             SELECT id
                             FROM halley.suscripcion
                             WHERE investigador_id = ? AND consulta_id = ?
                             """)) {

                    statement.setObject(1, investigator);
                    statement.setObject(2, query);

                    try (ResultSet result = statement.executeQuery()) {
                        if (!result.next()) {
                            throw new SQLException(
                                    "No se encontró la suscripción."
                            );
                        }
                        subscriptionId = result.getObject(1, UUID.class);
                    }
                }

                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             UPDATE halley.suscripcion
                             SET activa = true
                             WHERE id = ? AND investigador_id = ?
                             """)) {

                    statement.setObject(1, subscriptionId);
                    statement.setObject(2, investigator);
                    statement.executeUpdate();
                }

                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             INSERT INTO halley.evaluacion_suscripcion (
                                 suscripcion_id,
                                 integracion_id,
                                 consulta_evaluada_id
                             )
                             VALUES (?, ?, ?)
                             ON CONFLICT DO NOTHING
                             """)) {

                    statement.setObject(1, subscriptionId);
                    statement.setLong(2, integrationId);
                    statement.setObject(3, query);
                    statement.executeUpdate();
                }

                connection.commit();

                ObjectNode response = JSON.createObjectNode();
                response.put("subscription_id", subscriptionId.toString());
                response.put("query_id", query.toString());
                response.put("active", true);
                return response;

            } catch (SQLException | RuntimeException exception) {
                connection.rollback();
                throw exception;
            }
        }
    }

    public ObjectNode alerts(UUID investigator, long afterId)
            throws SQLException {

        if (afterId < 0) {
            throw new IllegalArgumentException(
                    "El cursor de alertas no puede ser negativo."
            );
        }

        ArrayNode alerts = JSON.createArrayNode();
        long nextCursor = afterId;

        try (Connection connection = connect();
             PreparedStatement statement = connection.prepareStatement("""
                     SELECT a.id, a.suscripcion_id,
                            a.integracion_anterior, a.integracion_nueva,
                            a.consulta_anterior_id, a.consulta_nueva_id,
                            a.motivo, a.creada_en,
                            lectura.alerta_id IS NOT NULL AS leida
                     FROM halley.alerta a
                     JOIN halley.suscripcion s
                       ON s.id = a.suscripcion_id
                     LEFT JOIN halley.alerta_lectura lectura
                       ON lectura.alerta_id = a.id
                     WHERE s.investigador_id = ? AND a.id > ?
                     ORDER BY a.id
                     LIMIT 100
                     """)) {

            statement.setObject(1, investigator);
            statement.setLong(2, afterId);

            try (ResultSet result = statement.executeQuery()) {
                while (result.next()) {
                    long id = result.getLong("id");
                    nextCursor = id;

                    ObjectNode item = alerts.addObject();
                    item.put("id", id);
                    item.put(
                            "subscription_id",
                            result.getObject(
                                    "suscripcion_id", UUID.class
                            ).toString()
                    );
                    item.put(
                            "previous_integration",
                            result.getLong("integracion_anterior")
                    );
                    item.put(
                            "new_integration",
                            result.getLong("integracion_nueva")
                    );
                    item.put(
                            "previous_query_id",
                            result.getObject(
                                    "consulta_anterior_id", UUID.class
                            ).toString()
                    );
                    item.put(
                            "new_query_id",
                            result.getObject(
                                    "consulta_nueva_id", UUID.class
                            ).toString()
                    );
                    item.put("reason", result.getString("motivo"));
                    item.put("read", result.getBoolean("leida"));
                    item.put(
                            "created_at",
                            result.getObject(
                                    "creada_en",
                                    java.time.OffsetDateTime.class
                            ).toInstant().toString()
                    );
                }
            }
        }

        ObjectNode response = JSON.createObjectNode();
        response.set("alerts", alerts);
        response.put("next_cursor", nextCursor);
        return response;
    }

    public ObjectNode markRead(UUID investigator, long alertId)
            throws SQLException {

        if (alertId <= 0) {
            throw new IllegalArgumentException("Alerta inválida.");
        }

        try (Connection connection = connect()) {
            try (PreparedStatement statement =
                         connection.prepareStatement("""
                         SELECT a.id
                         FROM halley.alerta a
                         JOIN halley.suscripcion s
                           ON s.id = a.suscripcion_id
                         WHERE a.id = ? AND s.investigador_id = ?
                         """)) {

                statement.setLong(1, alertId);
                statement.setObject(2, investigator);

                try (ResultSet result = statement.executeQuery()) {
                    if (!result.next()) {
                        throw new Forbidden();
                    }
                }
            }

            try (PreparedStatement statement =
                         connection.prepareStatement("""
                         INSERT INTO halley.alerta_lectura (alerta_id)
                         VALUES (?)
                         ON CONFLICT DO NOTHING
                         """)) {

                statement.setLong(1, alertId);
                statement.executeUpdate();
            }
        }

        ObjectNode response = JSON.createObjectNode();
        response.put("alert_id", alertId);
        response.put("read", true);
        return response;
    }
}