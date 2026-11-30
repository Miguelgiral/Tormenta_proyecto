package halley;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;

import java.io.Console;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.Arrays;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;

public final class LiveWorker {

    private static final ObjectMapper JSON = new ObjectMapper();

    private final Path executable;
    private final String password;

    private record Job(
            UUID id,
            UUID token,
            long sourceId,
            byte[] content
    ) {
        String sourceKey() {
            return "live:" + id;
        }
    }

    private LiveWorker(Path executable, String password) {
        this.executable = executable.toAbsolutePath();
        this.password = password;
    }

    public static void main(String[] args) throws Exception {
        if (args.length < 1 || args.length > 2
                || (args.length == 2 && !"--drain".equals(args[1]))) {
            throw new IllegalArgumentException(
                    "Uso: LiveWorker RUTA_HALLEY_LIVE [--drain]"
            );
        }

        Path executable = Path.of(args[0]);

        if (!Files.isRegularFile(executable)) {
            throw new IOException("No existe halley-live: " + executable);
        }

        Console console = System.console();

        if (console == null) {
            throw new IOException("Ejecuta Java directamente en la terminal.");
        }

        char[] secret = console.readPassword(
                "Contraseña PostgreSQL de halley_java: "
        );

        if (secret == null) {
            throw new IOException("No se recibió contraseña.");
        }

        try {
            LiveWorker worker = new LiveWorker(
                    executable, new String(secret)
            );
            worker.run(args.length == 2);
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

    private void run(boolean drain) throws Exception {
        try (Connection connection = connect();
             PreparedStatement statement = connection.prepareStatement("""
                     SELECT integracion_id
                     FROM halley.estado_investigacion
                     WHERE id = 1
                     """);
             ResultSet result = statement.executeQuery()) {

            if (!result.next()) {
                throw new SQLException(
                        "Falta el punto de publicación. Revisar SQL 010."
                );
            }
        }

        int completed = 0;

        while (true) {
            Job job = claim();

            if (job == null) {
                if (drain) {
                    System.out.println(
                            "Sin trabajos disponibles. Procesados: " + completed
                    );
                    return;
                }

                Thread.sleep(1000);
                continue;
            }

            try {
                JsonNode normalized = normalize(job);
                publish(job, normalized);
                completed++;
            } catch (Exception exception) {
                try {
                    requeue(job, exception);
                } catch (SQLException retryError) {
                    exception.addSuppressed(retryError);
                }

                if (exception instanceof InterruptedException) {
                    Thread.currentThread().interrupt();
                    throw exception;
                }

                if (drain) {
                    throw exception;
                }

                System.err.println(
                        "Lectura conservada para reintento: "
                                + job.id() + " — " + exception.getMessage()
                );
                Thread.sleep(2000);
            }
        }
    }

    private Job claim() throws SQLException {
        try (Connection connection = connect()) {
            connection.setAutoCommit(false);

            try {
                Job job;

                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             SELECT l.id, l.fuente_id, f.contenido
                             FROM halley.procesamiento_vivo p
                             JOIN halley.lectura_vivo l
                               ON l.id = p.lectura_id
                             JOIN halley.fuente f
                               ON f.id = l.fuente_id
                             WHERE (
                                 p.estado = 'pendiente'
                                 AND p.reintentar_desde <= clock_timestamp()
                             ) OR (
                                 p.estado = 'procesando'
                                 AND p.lease_hasta <= clock_timestamp()
                             )
                             ORDER BY l.recibida_en, l.id
                             LIMIT 1
                             FOR UPDATE OF p SKIP LOCKED
                             """);
                     ResultSet result = statement.executeQuery()) {

                    if (!result.next()) {
                        connection.commit();
                        return null;
                    }

                    job = new Job(
                            result.getObject("id", UUID.class),
                            UUID.randomUUID(),
                            result.getLong("fuente_id"),
                            result.getBytes("contenido")
                    );
                }

                ReferenceRepository.execute(connection, """
                        UPDATE halley.procesamiento_vivo
                        SET estado = 'procesando',
                            intentos = intentos + 1,
                            lease_token = ?,
                            lease_hasta =
                                clock_timestamp() + interval '5 minutes'
                        WHERE lectura_id = ?
                        """, job.token(), job.id());

                connection.commit();
                return job;

            } catch (SQLException | RuntimeException exception) {
                connection.rollback();
                throw exception;
            }
        }
    }

    private JsonNode normalize(Job job) throws Exception {
        Path temporary = Files.createTempFile("halley-live-", ".json");
        Process process = null;

        try {
            Files.write(temporary, job.content());

            process = new ProcessBuilder(
                    executable.toString(),
                    temporary.toString(),
                    job.sourceKey()
            ).redirectError(ProcessBuilder.Redirect.INHERIT).start();

            process.getOutputStream().close();

            Process running = process;

            CompletableFuture<byte[]> output =
                    CompletableFuture.supplyAsync(() -> {
                        try {
                            return running.getInputStream().readAllBytes();
                        } catch (IOException exception) {
                            throw new java.io.UncheckedIOException(exception);
                        }
                    });

            if (!process.waitFor(60, TimeUnit.SECONDS)) {
                throw new IOException("El normalizador agotó su tiempo.");
            }

            JsonNode result = JSON.readTree(
                    output.get(5, TimeUnit.SECONDS)
            );

            if (process.exitValue() != 0
                    || result == null
                    || !"ok".equals(result.path("status").asText())
                    || result.path("protocol_version").asInt(-1) != 1
                    || !result.path("sources").isArray()
                    || result.path("sources").size() != 1
                    || !result.path("issues").isArray()) {
                throw new IOException("Respuesta inválida de halley-live.");
            }

            JsonNode source = result.path("sources").get(0);

            if (!job.sourceKey().equals(source.path("source_id").asText())
                    || !source.path("records").isArray()
                    || source.path("records").isEmpty()
                    || !source.path("events").isArray()) {
                throw new IOException("Fuente normalizada inconsistente.");
            }

            for (JsonNode record : source.path("records")) {
                JsonNode start = record.path("byte_start");
                JsonNode end = record.path("byte_end");

                if (!start.isIntegralNumber()
                        || !start.canConvertToLong()
                        || !end.isIntegralNumber()
                        || !end.canConvertToLong()
                        || start.longValue() < 0
                        || end.longValue() <= start.longValue()
                        || end.longValue() > job.content().length) {
                    throw new IOException(
                            "Rango de origen fuera de la lectura."
                    );
                }
            }

            return result;

        } finally {
            if (process != null && process.isAlive()) {
                process.destroyForcibly();
                process.waitFor(5, TimeUnit.SECONDS);
            }
            Files.deleteIfExists(temporary);
        }
    }

    private void publish(Job job, JsonNode normalized)
            throws SQLException {

        try (Connection connection = connect()) {
            connection.setAutoCommit(false);

            try {
                // Impide que un trabajador publique con una reserva vencida.
                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             SELECT lectura_id
                             FROM halley.procesamiento_vivo
                             WHERE lectura_id = ?
                               AND estado = 'procesando'
                               AND lease_token = ?
                               AND lease_hasta > clock_timestamp()
                             FOR UPDATE
                             """)) {

                    statement.setObject(1, job.id());
                    statement.setObject(2, job.token());

                    try (ResultSet result = statement.executeQuery()) {
                        if (!result.next()) {
                            throw new SQLException(
                                    "La reserva del trabajo venció o cambió."
                            );
                        }
                    }
                }

                long parentId;
                long referenceVersion;

                // Serializa la publicación, no la recepción de lecturas.
                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             SELECT s.integracion_id,
                                    i.version_referencia_id
                             FROM halley.estado_investigacion s
                             JOIN halley.integracion i
                               ON i.id = s.integracion_id
                             WHERE s.id = 1
                             FOR UPDATE OF s
                             """);
                     ResultSet result = statement.executeQuery()) {

                    if (!result.next()) {
                        throw new SQLException("Falta la publicación activa.");
                    }

                    parentId = result.getLong("integracion_id");
                    referenceVersion =
                            result.getLong("version_referencia_id");
                }

                long childId = NormalizedRepository.save(
                        connection,
                        normalized,
                        referenceVersion,
                        Map.of(job.sourceKey(), job.sourceId())
                );

                SnapshotRepository.inherit(
                        connection, parentId, childId
                );

                ReferenceRepository.execute(connection, """
                        UPDATE halley.estado_investigacion
                        SET integracion_id = ?, version = version + 1
                        WHERE id = 1
                        """, childId);

                ReferenceRepository.execute(connection, """
                        UPDATE halley.procesamiento_vivo
                        SET estado = 'completada',
                            integracion_id = ?,
                            lease_token = NULL,
                            lease_hasta = NULL,
                            ultimo_error = NULL
                        WHERE lectura_id = ?
                        """, childId, job.id());

                long count;

                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             SELECT count(*) FROM halley.evento
                             WHERE integracion_id = ?
                             """)) {

                    statement.setLong(1, childId);

                    try (ResultSet result = statement.executeQuery()) {
                        result.next();
                        count = result.getLong(1);
                    }
                }

                connection.commit();

                System.out.println(
                        "PUBLICADA: integración " + childId
                                + " · lectura " + job.id()
                                + " · eventos acumulados " + count
                );

            } catch (SQLException | RuntimeException exception) {
                connection.rollback();
                throw exception;
            }
        }
    }

    private void requeue(Job job, Exception exception)
            throws SQLException {

        String message = exception.toString();

        if (message.length() > 2000) {
            message = message.substring(0, 2000);
        }

        try (Connection connection = connect()) {
            ReferenceRepository.execute(connection, """
                    UPDATE halley.procesamiento_vivo
                    SET estado = 'pendiente',
                        lease_token = NULL,
                        lease_hasta = NULL,
                        ultimo_error = ?,
                        reintentar_desde =
                            clock_timestamp() + interval '5 seconds'
                    WHERE lectura_id = ?
                      AND estado = 'procesando'
                      AND lease_token = ?
                    """, message, job.id(), job.token());
        }
    }
}