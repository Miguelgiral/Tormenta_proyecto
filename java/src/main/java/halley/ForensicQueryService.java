package halley;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ArrayNode;
import com.fasterxml.jackson.databind.node.ObjectNode;

import java.io.IOException;
import java.nio.file.Path;
import java.sql.Array;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.OffsetDateTime;
import java.util.HashSet;
import java.util.Set;
import java.util.UUID;


public final class ForensicQueryService {

    private static final ObjectMapper JSON = new ObjectMapper();

    public static final Set<String> TYPES = Set.of(
            "who_in_module",
            "where_person",
            "who_used_card",
            "door_opened",
            "testimony_check"
    );

    // Tipos de evento que Prolog sabe interpretar.
    private static final String[] EVENT_TYPES = {
            "card_access", "power_cut", "power_restored",
            "presence_reading", "presence_unavailable",
            "temperature_reading", "radio_message", "logbook_entry"
    };

    private static final long MAX_INTERVAL = 259200;
    private static final long MAX_EPOCH = 253402300799L;

    private final String password;

    public ForensicQueryService(String password) {
        this.password = password;
    }

    public JsonNode evaluate(
            long integrationId,
            String type,
            JsonNode rawParameters,
            UUID investigator
    ) throws SQLException, IOException {

        if (integrationId <= 0 || investigator == null
                || type == null || !TYPES.contains(type)) {
            throw new IllegalArgumentException(
                    "Integración, investigador o tipo de pregunta inválidos."
            );
        }

        // Solo se reenvían los parámetros conocidos y validados.
        ObjectNode parameters = validParameters(type, rawParameters);

        try (Connection connection = DriverManager.getConnection(
                "jdbc:postgresql://127.0.0.1:5432/halley7",
                "halley_java",
                password)) {


            connection.setTransactionIsolation(
                    Connection.TRANSACTION_REPEATABLE_READ
            );
            connection.setReadOnly(true);
            connection.setAutoCommit(false);

            try {
                long referenceVersion = referenceVersion(
                        connection, integrationId
                );

                ObjectNode snapshot = JSON.createObjectNode();
                snapshot.set("doors", loadDoors(connection, referenceVersion));
                snapshot.set(
                        "personnel",
                        loadPersonnel(connection, referenceVersion)
                );
                snapshot.set("events", loadEvents(connection, integrationId));

                connection.commit();

                UUID queryId = UUID.randomUUID();
                UUID requestId = UUID.randomUUID();

                ObjectNode request = JSON.createObjectNode();
                request.put("protocol_version", 1);
                request.put("request_id", requestId.toString());
                request.put("operation", "evaluate_query");

                ObjectNode payload = request.putObject("payload");
                payload.put("query_id", queryId.toString());
                payload.put("revision_id", "integration:" + integrationId);
                payload.put("view", "original");

                ObjectNode question = payload.putObject("question");
                question.put("type", type);
                question.set("parameters", parameters);

                payload.set("snapshot", snapshot);

                String requestText = JSON.writeValueAsString(request);
                String responseText;

                try (PrologClient client = new PrologClient(
                        Path.of("C:/Program Files/swipl/bin/swipl.exe"),
                        Path.of("prolog/src/servidor.pl"))) {

                    responseText = client.request(requestText, 8);
                }

                JsonNode response = validate(request, responseText, snapshot);

                connection.setReadOnly(false);

                ReferenceRepository.execute(connection, """
                        INSERT INTO halley.consulta_ejecucion (
                            id, request_id, integracion_id,
                            version_referencia_id, vista,
                            solicitud_texto, solicitud
                        )
                        VALUES (?, ?, ?, ?, 'original', ?, ?::jsonb)
                        """, queryId, requestId, integrationId,
                        referenceVersion, requestText, requestText);

                ReferenceRepository.execute(connection, """
                        INSERT INTO halley.respuesta_ejecucion
                            (consulta_id, respuesta_texto, respuesta)
                        VALUES (?, ?, ?::jsonb)
                        """, queryId, responseText, responseText);

                ReferenceRepository.execute(connection, """
                        INSERT INTO halley.consulta_investigador
                            (consulta_id, investigador_id)
                        VALUES (?, ?)
                        """, queryId, investigator);

                connection.commit();

                // Se entrega solo después de confirmar el guardado.
                return response;

            } catch (SQLException | IOException | RuntimeException exception) {
                try {
                    connection.rollback();
                } catch (SQLException rollbackError) {
                    exception.addSuppressed(rollbackError);
                }
                throw exception;
            }
        }
    }


    static ObjectNode validParameters(String type, JsonNode raw) {
        if (raw == null || !raw.isObject()) {
            throw new IllegalArgumentException(
                    "parameters debe ser un objeto JSON."
            );
        }

        ObjectNode clean = JSON.createObjectNode();

        switch (type) {
            case "who_in_module" -> {
                clean.put("module", code(raw, "module"));
                interval(raw, clean);
            }
            case "where_person" -> {
                clean.put("card", code(raw, "card"));
                clean.put("at_epoch", epoch(raw, "at_epoch"));
            }
            case "who_used_card" -> {
                clean.put("card", code(raw, "card"));
                interval(raw, clean);
            }
            case "door_opened" -> {
                clean.put("door", code(raw, "door"));
                interval(raw, clean);
            }
            case "testimony_check" -> interval(raw, clean);
            default -> throw new IllegalArgumentException(
                    "Tipo de pregunta no soportado."
            );
        }

        return clean;
    }

    private static String code(JsonNode raw, String field) {
        JsonNode value = raw.path(field);

        if (!value.isTextual()
                || !value.asText().matches("[A-Za-z0-9_-]{1,32}")) {
            throw new IllegalArgumentException(
                    "Código inválido en " + field + "."
            );
        }

        return value.asText();
    }

    private static long epoch(JsonNode raw, String field) {
        JsonNode value = raw.path(field);

        if (!value.isIntegralNumber() || !value.canConvertToLong()
                || value.longValue() < 0 || value.longValue() > MAX_EPOCH) {
            throw new IllegalArgumentException(
                    field + " debe ser un epoch UTC entero."
            );
        }

        return value.longValue();
    }

    private static void interval(JsonNode raw, ObjectNode clean) {
        long from = epoch(raw, "from_epoch");
        long to = epoch(raw, "to_epoch");

        if (from > to || to - from > MAX_INTERVAL) {
            throw new IllegalArgumentException(
                    "El intervalo debe ser creciente y durar como máximo tres días."
            );
        }

        clean.put("from_epoch", from);
        clean.put("to_epoch", to);
    }



    private static long referenceVersion(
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

    private static ArrayNode loadDoors(
            Connection connection, long version
    ) throws SQLException {

        ArrayNode doors = JSON.createArrayNode();

        try (PreparedStatement statement = connection.prepareStatement("""
                SELECT codigo, modulo_1, modulo_2, lector_tarjeta
                FROM halley.puerta
                WHERE version_id = ?
                ORDER BY codigo
                """)) {

            statement.setLong(1, version);

            try (ResultSet result = statement.executeQuery()) {
                while (result.next()) {
                    String code = result.getString("codigo");
                    ObjectNode door = doors.addObject();
                    door.put("code", code);
                    door.put("from", result.getString("modulo_1"));
                    door.put("to", result.getString("modulo_2"));
                    door.put("reader", result.getBoolean("lector_tarjeta"));
                    door.put("evidence_id",
                            "db:halley.puerta:" + version + ":" + code);
                }
            }
        }

        if (doors.isEmpty()) {
            throw new SQLException("La integración no contiene puertas.");
        }

        return doors;
    }

    private static ArrayNode loadPersonnel(
            Connection connection, long version
    ) throws SQLException {

        ArrayNode people = JSON.createArrayNode();

        try (PreparedStatement statement = connection.prepareStatement("""
                SELECT t.id AS tarjeta, p.nombre, p.cargo,
                       COALESCE(
                           array_agg(a.puerta_codigo ORDER BY a.puerta_codigo)
                               FILTER (WHERE a.puerta_codigo IS NOT NULL),
                           ARRAY[]::text[]
                       ) AS accesos
                FROM halley.tarjeta t
                JOIN halley.persona p
                  ON p.version_id = t.version_id AND p.id = t.persona_id
                LEFT JOIN halley.autorizacion a
                  ON a.version_id = t.version_id AND a.tarjeta_id = t.id
                WHERE t.version_id = ?
                GROUP BY t.id, p.nombre, p.cargo
                ORDER BY t.id
                """)) {

            statement.setLong(1, version);

            try (ResultSet result = statement.executeQuery()) {
                while (result.next()) {
                    String card = result.getString("tarjeta");
                    ObjectNode person = people.addObject();
                    person.put("card", card);
                    person.put("name", result.getString("nombre"));
                    person.put("role", result.getString("cargo"));

                    ArrayNode accesses = person.putArray("accesses");
                    Array array = result.getArray("accesos");

                    for (Object door : (Object[]) array.getArray()) {
                        accesses.add(door.toString());
                    }

                    person.put("evidence_id",
                            "db:halley.tarjeta:" + version + ":" + card);
                }
            }
        }

        if (people.isEmpty()) {
            throw new SQLException("La integración no contiene personal.");
        }

        return people;
    }

    private static ArrayNode loadEvents(
            Connection connection, long integrationId
    ) throws SQLException, IOException {

        Integer contextYear = contextYear(connection, integrationId);
        ArrayNode events = JSON.createArrayNode();

        try (PreparedStatement statement = connection.prepareStatement("""
                SELECT clave_normalizador, tipo, tiempo_inicio, tiempo_fin,
                       precision_temporal, texto_temporal_original, datos
                FROM halley.evento
                WHERE integracion_id = ?
                  AND tipo = ANY (?)
                ORDER BY tiempo_inicio NULLS LAST, clave_normalizador
                """)) {

            statement.setLong(1, integrationId);
            statement.setArray(
                    2, connection.createArrayOf("text", EVENT_TYPES)
            );

            try (ResultSet result = statement.executeQuery()) {
                while (result.next()) {
                    JsonNode data = JSON.readTree(result.getString("datos"));

                    if (data == null || !data.isObject()) {
                        throw new IOException("Evento almacenado inválido.");
                    }

                    ObjectNode event = ((ObjectNode) data).deepCopy();
                    event.put("evidence_id",
                            "event:" + result.getString("clave_normalizador"));
                    event.put("type", result.getString("tipo"));
                    event.put("precision",
                            result.getString("precision_temporal"));

                    OffsetDateTime start = result.getObject(
                            "tiempo_inicio", OffsetDateTime.class);
                    OffsetDateTime end = result.getObject(
                            "tiempo_fin", OffsetDateTime.class);

                    if (start == null) {
                        event.putNull("start");
                        event.putNull("end");

                        String original =
                                result.getString("texto_temporal_original");

                        if (original != null && contextYear != null) {
                            event.put("original_time", original);
                            event.put("context_year", contextYear);
                        }
                    } else {
                        event.put("start", start.toEpochSecond());
                        event.put("end", end.toEpochSecond());
                    }

                    events.add(event);
                }
            }
        }

        return events;
    }

    // Año de contexto: el de la primera hora exacta de la integración.
    private static Integer contextYear(
            Connection connection, long integrationId
    ) throws SQLException {

        try (PreparedStatement statement = connection.prepareStatement("""
                SELECT EXTRACT(YEAR FROM MIN(tiempo_inicio) AT TIME ZONE 'UTC')::int
                FROM halley.evento
                WHERE integracion_id = ? AND precision_temporal = 'exacta'
                """)) {

            statement.setLong(1, integrationId);

            try (ResultSet result = statement.executeQuery()) {
                result.next();
                int year = result.getInt(1);
                return result.wasNull() ? null : year;
            }
        }
    }


    private static JsonNode validate(
            ObjectNode request,
            String responseText,
            ObjectNode snapshot
    ) throws IOException {

        JsonNode response = JSON.readTree(responseText);

        if (response == null
                || !response.isObject()
                || response.path("protocol_version").asInt(-1) != 1
                || !request.path("request_id")
                        .equals(response.path("request_id"))) {
            throw new IOException("Respuesta Prolog inválida.");
        }

        if (!"ok".equals(response.path("status").asText())) {
            String code = response.path("error").path("code").asText();

            if ("INVALID_REQUEST".equals(code)) {
                throw new IllegalArgumentException(
                        "Prolog rechazó la pregunta: "
                                + response.path("error")
                                        .path("message").asText()
                );
            }

            throw new IOException("Prolog no completó la consulta: " + code);
        }

        JsonNode sent = request.path("payload");
        JsonNode received = response.path("payload");

        for (String field : new String[]{
                "query_id", "revision_id", "view"
        }) {
            if (!sent.path(field).equals(received.path(field))) {
                throw new IOException("Contexto de respuesta incorrecto.");
            }
        }

        if (!Set.of("supported", "contradicted", "undetermined")
                        .contains(received.path("outcome").asText())
                || !received.path("findings").isArray()
                || !received.path("evidence_ids").isArray()
                || !received.path("assumptions").isArray()
                || !received.path("limitations").isArray()
                || !received.path("inference_version").isTextual()) {
            throw new IOException("Resultado forense mal formado.");
        }

        Set<String> knownEvidence = new HashSet<>();

        for (String section : new String[]{"doors", "personnel", "events"}) {
            for (JsonNode item : snapshot.path(section)) {
                knownEvidence.add(item.path("evidence_id").asText());
            }
        }

        for (JsonNode evidence : received.path("evidence_ids")) {
            if (!evidence.isTextual()
                    || !knownEvidence.contains(evidence.asText())) {
                throw new IOException(
                        "Prolog citó evidencia ajena a la instantánea."
                );
            }
        }

        return response;
    }
}