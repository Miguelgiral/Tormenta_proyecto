package halley;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.channels.FileLock;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.UUID;
import java.util.stream.Stream;

public final class StationSimulator {

    private static final ObjectMapper JSON = new ObjectMapper();

    private static final Path QUEUE =
            Path.of(LocalConfig.value("HALLEY_SIMULATOR_QUEUE", "datos/runtime/simulador")).toAbsolutePath();

    private static final HttpClient HTTP = HttpClient.newBuilder()
            .connectTimeout(Duration.ofSeconds(2))
            .build();

    private static final URI ENDPOINT =
            URI.create("http://127.0.0.1:" + LocalConfig.apiPort() + "/api/readings");

    private StationSimulator() {
    }

    public static void main(String[] args) throws Exception {
        if (args.length != 2) {
            throw new IllegalArgumentException(
                    "Uso: StationSimulator CANTIDAD INTERVALO_MILISEGUNDOS"
            );
        }

        int count = Integer.parseInt(args[0]);
        long interval = Long.parseLong(args[1]);

        if (count < 0 || interval < 1) {
            throw new IllegalArgumentException(
                    "Cantidad >= 0 e intervalo >= 1."
            );
        }

        Files.createDirectories(QUEUE);

        try (FileChannel lockChannel = FileChannel.open(
                QUEUE.resolve(".lock"),
                StandardOpenOption.CREATE,
                StandardOpenOption.WRITE)) {

            FileLock lock = lockChannel.tryLock();

            if (lock == null) {
                throw new IOException(
                        "Otro simulador está usando esta cola."
                );
            }

            try (lock) {
                recoverTemporaryFiles();

                for (int index = 0; index < count; index++) {
                    ObjectNode reading = createReading(index);
                    persist(reading);

                    System.out.println(
                            "LECTURA GUARDADA: "
                                    + reading.path("reading_id").asText()
                                    + " (" + reading.path("type").asText() + ")"
                    );

                    drain();

                    if (index + 1 < count) {
                        Thread.sleep(interval);
                    }
                }

                while (!pendingFiles().isEmpty()) {
                    System.out.println(
                            "Pendientes: " + pendingFiles().size()
                                    + ". Reintentando..."
                    );
                    Thread.sleep(1000);
                    drain();
                }

                System.out.println("Cola vacía: todas las lecturas confirmadas.");
            }
        }
    }

    private static ObjectNode createReading(int index) {
        ObjectNode reading = JSON.createObjectNode();
        reading.put("reading_id", UUID.randomUUID().toString());

        ObjectNode payload = reading.putObject("payload");
        long epoch = 2254789260L + index * 60L;

        switch (index % 3) {
            case 0 -> {
                reading.put("type", "temperatura");
                payload.put("epoch", epoch);
                payload.put("sensor", "T-ALM");
                payload.put("celsius", -7.2 - (index % 5) * 0.1);
            }
            case 1 -> {
                reading.put("type", "presencia");
                payload.put(
                        "fecha_hora", Instant.ofEpochSecond(epoch).toString()
                );
                payload.put("modulo", "RAD");
                payload.put("personas", 2);
            }
            default -> {
                reading.put("type", "tarjetas");
                payload.put(
                        "fecha_hora", Instant.ofEpochSecond(epoch).toString()
                );
                payload.put("tarjeta", "IV-07");
                payload.put("puerta", "P4");
                payload.put("desde", "LAB-B");
                payload.put("hacia", "GEN");
                payload.put("resultado", "OK");
            }
        }

        return reading;
    }

    private static void persist(ObjectNode reading) throws IOException {
        String id = reading.path("reading_id").asText();
        Path temporary = QUEUE.resolve(id + ".json.tmp");
        Path destination = QUEUE.resolve(id + ".json");
        byte[] bytes = JSON.writeValueAsBytes(reading);

        try (FileChannel channel = FileChannel.open(
                temporary,
                StandardOpenOption.CREATE_NEW,
                StandardOpenOption.WRITE)) {

            ByteBuffer buffer = ByteBuffer.wrap(bytes);

            while (buffer.hasRemaining()) {
                channel.write(buffer);
            }

            channel.force(true);
        }

        Files.move(
                temporary, destination,
                StandardCopyOption.ATOMIC_MOVE
        );
    }

    private static void recoverTemporaryFiles() throws IOException {
        List<Path> temporaryFiles;

        try (Stream<Path> paths = Files.list(QUEUE)) {
            temporaryFiles = paths
                    .filter(path -> path.getFileName().toString()
                            .endsWith(".json.tmp"))
                    .toList();
        }

        for (Path temporary : temporaryFiles) {
            try {
                JsonNode reading = JSON.readTree(
                        Files.readAllBytes(temporary)
                );

                if (reading == null || !reading.isObject()) {
                    throw new IOException("JSON incompleto.");
                }

                UUID id = UUID.fromString(
                        reading.path("reading_id").asText()
                );

                if (!temporary.getFileName().toString()
                        .equals(id + ".json.tmp")) {
                    throw new IOException("Identificador inconsistente.");
                }

                Files.move(
                        temporary,
                        QUEUE.resolve(id + ".json"),
                        StandardCopyOption.ATOMIC_MOVE
                );

                System.out.println("Temporal recuperado: " + id);

            } catch (IOException | IllegalArgumentException exception) {
                // Se conserva para revisión; no se borra ni se confirma.
                throw new IOException(
                        "Revisar temporal conservado: " + temporary,
                        exception
                );
            }
        }
    }

    private static List<Path> pendingFiles() throws IOException {
        try (Stream<Path> paths = Files.list(QUEUE)) {
            return paths
                    .filter(path -> path.getFileName().toString()
                            .endsWith(".json"))
                    .sorted()
                    .toList();
        }
    }

    private static void drain()
            throws IOException, InterruptedException {

        for (Path file : pendingFiles()) {
            byte[] bytes = Files.readAllBytes(file);
            JsonNode reading = JSON.readTree(bytes);
            String expectedId = reading.path("reading_id").asText();

            HttpRequest request = HttpRequest.newBuilder(ENDPOINT)
                    .timeout(Duration.ofSeconds(5))
                    .header("Content-Type", "application/json")
                    .POST(HttpRequest.BodyPublishers.ofByteArray(bytes))
                    .build();

            HttpResponse<byte[]> response;

            try {
                response = HTTP.send(
                        request, HttpResponse.BodyHandlers.ofByteArray()
                );
            } catch (IOException exception) {
                System.out.println(
                        "API no disponible; lectura conservada: " + expectedId
                );
                return;
            }

            if (response.statusCode() == 409) {
                throw new IOException(
                        "Conflicto de contenido. Archivo conservado: " + file
                );
            }

            if (response.statusCode() != 200
                    && response.statusCode() != 201) {
                System.out.println(
                        "HTTP " + response.statusCode()
                                + "; lectura conservada: " + expectedId
                );
                return;
            }

            JsonNode receipt = JSON.readTree(response.body());

            if (receipt == null
                    || !"stored".equals(receipt.path("status").asText())
                    || !expectedId.equals(
                            receipt.path("reading_id").asText())) {
                throw new IOException(
                        "Confirmación inválida. Archivo conservado: " + file
                );
            }

            Files.delete(file);

            System.out.println("CONFIRMADA: " + expectedId);
        }
    }
}