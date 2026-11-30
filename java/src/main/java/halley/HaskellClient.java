package halley;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

public final class HaskellClient {

    private static final ObjectMapper JSON = new ObjectMapper();

    private final Path executable;

    public HaskellClient(Path executable) throws IOException {
        this.executable = executable.toAbsolutePath();

        if (!Files.isRegularFile(this.executable)) {
            throw new IOException(
                    "No existe el integrador Haskell: " + this.executable
            );
        }
    }

    public JsonNode integrate(Path directory, String date)
            throws IOException {

        ProcessBuilder builder = new ProcessBuilder(
                executable.toString(),
                directory.toAbsolutePath().toString(),
                date
        );

        builder.redirectError(ProcessBuilder.Redirect.INHERIT);
        Process process = builder.start();

        CompletableFuture<byte[]> output =
                CompletableFuture.supplyAsync(() -> {
                    try {
                        return process.getInputStream().readAllBytes();
                    } catch (IOException exception) {
                        throw new java.io.UncheckedIOException(exception);
                    }
                });

        try {
            // Este ejecutable recibe argumentos, no solicitudes por stdin.
            process.getOutputStream().close();

            if (!process.waitFor(60, TimeUnit.SECONDS)) {
                throw new IOException(
                        "Haskell superó el límite de 60 segundos."
                );
            }

            byte[] bytes = output.get(5, TimeUnit.SECONDS);
            JsonNode result = JSON.readTree(bytes);

            if (result == null || !result.isObject()) {
                throw new IOException(
                        "Haskell no devolvió un objeto JSON."
                );
            }

            if (process.exitValue() != 0
                    || !"ok".equals(result.path("status").asText())) {
                throw new IOException(
                        "Falló el integrador: " + result
                );
            }

            if (result.path("protocol_version").asInt(-1) != 1) {
                throw new IOException(
                        "Versión de protocolo Haskell no soportada."
                );
            }

            requireArray(result, "sources");
            requireArray(result, "timeline");
            requireArray(result, "undated");
            requireArray(result, "issues");

            JsonNode references = result.path("references");
            requireArray(references, "personnel");
            requireArray(references, "doors");

            return result;

        } catch (InterruptedException exception) {
            Thread.currentThread().interrupt();
            throw new IOException(
                    "Integración Haskell interrumpida.", exception
            );

        } catch (ExecutionException | TimeoutException exception) {
            throw new IOException(
                    "No se pudo recuperar la salida de Haskell.", exception
            );

        } finally {
            if (process.isAlive()) {
                process.destroyForcibly();
            }
        }
    }

    private static void requireArray(JsonNode node, String field)
            throws IOException {

        if (!node.path(field).isArray()) {
            throw new IOException(
                    "Falta un arreglo obligatorio en el JSON: " + field
            );
        }
    }

    public static void main(String[] args) throws IOException {
        if (args.length != 1) {
            throw new IllegalArgumentException(
                    "Indica la ruta del ejecutable Haskell."
            );
        }

        HaskellClient client = new HaskellClient(Path.of(args[0]));

        JsonNode result = client.integrate(
                Path.of("datos/originales"),
                "2041-06-14"
        );

        System.out.println(
                "Personas: " + result.path("references")
                        .path("personnel").size()
        );
        System.out.println(
                "Puertas: " + result.path("references").path("doors").size()
        );
        System.out.println(
                "Fuentes: " + result.path("sources").size()
        );
        System.out.println(
                "Fechados: " + result.path("timeline").size()
        );
        System.out.println(
                "Sin fecha: " + result.path("undated").size()
        );
        System.out.println(
                "Anomalías: " + result.path("issues").size()
        );
    }
}