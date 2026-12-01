package halley;

import java.io.BufferedReader;
import java.io.BufferedWriter;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.OutputStreamWriter;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

public final class PrologClient implements AutoCloseable {

    private final Process process;
    private final BufferedWriter input;
    private final BufferedReader output;
    private final ExecutorService readerExecutor;

    private boolean closed;

    public PrologClient(Path executable, Path script) throws IOException {
        boolean searchPath = executable.getParent() == null;
        if (!searchPath && !Files.isRegularFile(executable)) {
            throw new IOException("No existe SWI-Prolog: " + executable);
        }

        if (!Files.isRegularFile(script)) {
            throw new IOException("No existe el servidor Prolog: " + script);
        }

        ProcessBuilder builder = new ProcessBuilder(
                searchPath ? executable.toString() : executable.toAbsolutePath().toString(),
                "-q",
                "-s",
                script.toAbsolutePath().toString()
        );

        // Los diagnósticos no se mezclan con el protocolo JSON.
        builder.redirectError(ProcessBuilder.Redirect.INHERIT);

        process = builder.start();

        input = new BufferedWriter(new OutputStreamWriter(
                process.getOutputStream(),
                StandardCharsets.UTF_8
        ));

        output = new BufferedReader(new InputStreamReader(
                process.getInputStream(),
                StandardCharsets.UTF_8
        ));

        readerExecutor = Executors.newSingleThreadExecutor();
    }

    public synchronized String request(String json, long timeoutSeconds)
            throws IOException {

        if (closed || !process.isAlive()) {
            throw new IOException("El proceso Prolog no está disponible.");
        }

        if (timeoutSeconds <= 0) {
            throw new IllegalArgumentException(
                    "El tiempo de espera debe ser positivo."
            );
        }

        if (json == null || json.isBlank()
                || json.contains("\n") || json.contains("\r")) {
            throw new IllegalArgumentException(
                    "La solicitud debe ocupar una sola línea no vacía."
            );
        }

        try {
            input.write(json);
            input.newLine();
            input.flush();
        } catch (IOException exception) {
            close();
            throw exception;
        }

        Future<String> pending = readerExecutor.submit(output::readLine);

        try {
            String response = pending.get(
                    timeoutSeconds,
                    TimeUnit.SECONDS
            );

            if (response == null) {
                close();
                throw new IOException(
                        "Prolog terminó sin entregar una respuesta."
                );
            }

            return response;

        } catch (TimeoutException exception) {
            close();
            throw new IOException(
                    "Se agotó el tiempo de espera de Prolog.",
                    exception
            );

        } catch (InterruptedException exception) {
            close();
            Thread.currentThread().interrupt();
            throw new IOException(
                    "Se interrumpió la solicitud a Prolog.",
                    exception
            );

        } catch (ExecutionException exception) {
            close();
            throw new IOException(
                    "No se pudo leer la respuesta de Prolog.",
                    exception.getCause()
            );
        }
    }

    @Override
    public synchronized void close() {
        if (closed) {
            return;
        }

        closed = true;

        // Destruir primero desbloquea una lectura pendiente.
        process.destroyForcibly();
        readerExecutor.shutdownNow();

        try {
            input.close();
        } catch (IOException ignored) {
            // El proceso puede haber cerrado ya la tubería.
        }

        try {
            output.close();
        } catch (IOException ignored) {
            // El proceso puede haber cerrado ya la tubería.
        }
    }

    public static void main(String[] args) throws IOException {
        Path executable = Path.of(
                "C:/Program Files/swipl/bin/swipl.exe"
        );

        Path script = Path.of("prolog/src/servidor.pl");

        try (PrologClient client = new PrologClient(executable, script)) {
            String ping = """
                    {"protocol_version":1,"request_id":"java-001","operation":"ping","payload":{}}
                    """.strip();

            System.out.println(client.request(ping, 5));
        }
    }
}
