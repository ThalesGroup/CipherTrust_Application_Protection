import com.example.ThalesGCPSnowCRDPBulkFPE;
import com.google.cloud.functions.HttpRequest;
import com.google.cloud.functions.HttpResponse;
import com.google.gson.*;
import com.sun.net.httpserver.HttpServer;
import java.io.*;
import java.lang.reflect.Proxy;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.*;

/** Standalone test: local fake CRDP only, no real credentials or cloud calls. */
class CrdpHeadersSmoke {
    static final List<JsonObject> payloads = new ArrayList<>();
    static final List<String> routes = new ArrayList<>();
    static int headerPort;
    static JsonObject connectionLog;

    public static void main(String[] args) throws Exception {
        HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        headerPort = server.getAddress().getPort();
        com.sun.net.httpserver.HttpContext context = server.createContext("/v1/", exchange -> {
            JsonObject input = JsonParser.parseString(new String(
                    exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8)).getAsJsonObject();
            payloads.add(input);
            String route = exchange.getRequestURI().getPath();
            routes.add(route);
            boolean protect = route.endsWith("protectbulk");
            JsonArray values = input.getAsJsonArray(protect ? "data_array" : "protected_data_array");
            JsonArray results = new JsonArray();
            for (JsonElement value : values) {
                JsonObject result = new JsonObject();
                result.addProperty(protect ? "protected_data" : "data", protect ? "1234567ciphertext" : "plaintext");
                results.add(result);
            }
            JsonObject output = new JsonObject();
            output.addProperty("status", "success");
            output.addProperty("success_count", results.size());
            output.addProperty("error_count", 0);
            output.add(protect ? "protected_data_array" : "data_array", results);
            byte[] bytes = output.toString().getBytes(StandardCharsets.UTF_8);
            exchange.sendResponseHeaders(200, bytes.length);
            exchange.getResponseBody().write(bytes);
            exchange.close();
        });
        HttpServer fallbackServer = HttpServer.create(new InetSocketAddress("127.0.0.1", 8090), 0);
        fallbackServer.createContext("/v1/", context.getHandler());
        fallbackServer.start();
        server.start();
        try {
            for (String mode : List.of("protectbulk", "revealbulk")) {
                Map<String, List<String>> headers = headers(mode);
                String output = call(headers, 200);
                check(connectionLog.get("crdpHost").getAsString().equals("127.0.0.1"), "logged effective host");
                check(connectionLog.get("crdpPort").getAsInt() == headerPort, "logged effective port");
                check(connectionLog.get("hostSource").getAsString().equals("header"), "host header source");
                check(connectionLog.get("portSource").getAsString().equals("header"), "port header source");
                check(connectionLog.get("snowflakeBatchId").getAsString().equals("test-query:1:0"), "batch correlation");
                check(!connectionLog.toString().contains("ABCD"), "payload not logged");
                check(routes.equals(List.of("/v1/" + mode, "/v1/" + mode)), "mode routing");
                String arrayKey = mode.equals("protectbulk") ? "data_array" : "protected_data_array";
                check(payloads.get(0).getAsJsonArray(arrayKey).size() == 2, "header batch size");
                check(payloads.get(1).getAsJsonArray(arrayKey).size() == 1, "last partial batch");
                if (mode.equals("revealbulk")) {
                    for (JsonObject payload : payloads)
                        check(payload.get("username").getAsString().equals("casesensitiveuser"), "CURRENT_USER normalized in each batch");
                } else check(!payloads.get(0).has("username"), "protect does not require username");
                check(payloads.get(0).get("protection_policy_name").getAsString().equals("CaseSensitive\"Policy"), "profile case and JSON escaping");
                check(JsonParser.parseString(output).getAsJsonObject().getAsJsonArray("data").size() == 3, "all rows returned");
                System.out.println("PASS " + mode + " header overrides and batch boundaries");
            }
            Map<String, List<String>> legacy = headers("protectbulk");
            legacy.put("sf-custom-protection_profile", legacy.remove("sf-custom-protection-profile"));
            call(legacy, 200);
            check(payloads.get(0).get("protection_policy_name").getAsString().equals("CaseSensitive\"Policy"), "legacy profile spelling");
            Map<String, List<String>> conflictingAliases = headers("protectbulk");
            conflictingAliases.put("sf-custom-protection_profile", List.of("other-policy"));
            call(conflictingAliases, 400);

            Map<String, List<String>> stripped = headers("protectbulk");
            stripped.put("sf-custom-showrevealinternalkey", List.of("no"));
            check(call(stripped, 200).contains("\"ciphertext\""), "metadata stripping flag");

            Map<String, List<String>> external = headers("revealbulk");
            external.put("sf-custom-keymetadatalocation", List.of("external"));
            call(external, 200);
            check(payloads.get(0).getAsJsonArray("protected_data_array").get(0).getAsJsonObject().has("external_version"), "external metadata header");
            check(payloads.get(0).getAsJsonArray("protected_data_array").get(0).getAsJsonObject()
                    .get("external_version").getAsString().equals("1001001"), "keymetadata environment fallback");
            external.put("SF-CUSTOM-KEYMETADATA", List.of("  CaseSensitiveVersion  "));
            call(external, 200);
            for (JsonObject payload : payloads) {
                for (JsonElement row : payload.getAsJsonArray("protected_data_array")) {
                    check(row.getAsJsonObject().get("external_version").getAsString()
                            .equals("CaseSensitiveVersion"), "keymetadata header precedence in all batches");
                }
            }
            external.put("SF-CUSTOM-KEYMETADATA", List.of(" "));
            call(external, 400);
            external.put("SF-CUSTOM-KEYMETADATA", List.of("one", "two"));
            call(external, 400);
            external.put("SF-CUSTOM-KEYMETADATA", List.of("fallback-version"));
            String versionRows = "{\"data\":[[0,\"ABCD\",\"VersionA\"],[1,\"EFGH\",\"VersionB\"],[2,\"IJKL\",\"VersionC\"]]}";
            String versionOutput = call(external, 200, versionRows);
            List<String> actualVersions = new ArrayList<>();
            for (JsonObject payload : payloads) for (JsonElement row : payload.getAsJsonArray("protected_data_array"))
                actualVersions.add(row.getAsJsonObject().get("external_version").getAsString());
            check(actualVersions.equals(List.of("VersionA", "VersionB", "VersionC")), "per-row versions override header across batches");
            check(JsonParser.parseString(versionOutput).getAsJsonObject().getAsJsonArray("data").size() == 3, "two-argument rows returned");
            external.remove("SF-CUSTOM-KEYMETADATA");
            call(external, 200, versionRows);
            for (String invalidVersion : List.of("null", "\" \"", "42", "{}"))
                call(external, 400, "{\"data\":[[0,\"ABCD\",\"valid\"],[1,\"EFGH\"," + invalidVersion + "]]}");
            call(headers("protectbulk"), 400, versionRows);
            call(headers("revealbulk"), 400, versionRows);
            System.out.println("PASS per-row external versions, precedence and validation before CRDP calls");

            for (String name : List.of("mode", "datatype", "keymetadatalocation", "showrevealinternalkey",
                    "returnciphertextforuserwithnokeyaccess", "usersetlookup", "BATCHSIZE", "protection_profile")) {
                Map<String, List<String>> invalid = headers("protectbulk");
                // Replace the uppercase batch header rather than adding a duplicate.
                invalid.remove("SF-CUSTOM-BATCHSIZE");
                invalid.put("sf-custom-BATCHSIZE", List.of("2"));
                invalid.put("sf-custom-" + name.replace('_', '-'), List.of(name.equals("protection_profile") ? " " : "invalid"));
                call(invalid, 400);
            }
            for (String size : List.of("0", "-1", "1.5", "2147483648")) {
                Map<String, List<String>> invalid = headers("protectbulk");
                invalid.put("SF-CUSTOM-BATCHSIZE", List.of(size));
                call(invalid, 400);
            }
            Map<String, List<String>> duplicate = headers("protectbulk");
            duplicate.put("sf-custom-mode", List.of("protectbulk", "revealbulk"));
            call(duplicate, 400);

            Map<String, List<String>> capped = headers("protectbulk");
            capped.put("SF-CUSTOM-BATCHSIZE", List.of("20000"));
            call(capped, 200);
            check(payloads.size() == 1, "positive large batch accepted and capped");

            for (String host : List.of("", "http://127.0.0.1", "127.0.0.1:8090", "127.0.0.1/path",
                    "user@127.0.0.1", "127.0.0.1?x=1", "127.0.0.1#fragment")) {
                Map<String, List<String>> invalidHost = headers("protectbulk");
                invalidHost.put("Sf-Custom-Crdpip", List.of(host));
                call(invalidHost, 400);
            }
            for (String port : List.of("", "0", "-1", "65536", "1.5", "invalid")) {
                Map<String, List<String>> invalidPort = headers("protectbulk");
                invalidPort.put("sf-custom-crdpport", List.of(port));
                call(invalidPort, 400);
            }
            Map<String, List<String>> fallbackPort = headers("protectbulk");
            fallbackPort.remove("sf-custom-crdpport");
            call(fallbackPort, 200);
            check(connectionLog.get("crdpPort").getAsInt() == 8090, "logged fallback port");
            String savedHost = System.getenv("CRDPIP");
            check(savedHost != null, "test runner CRDPIP environment");
            // The runner uses a different loopback hostname for the fallback.
            check(!savedHost.equals("127.0.0.1"), "use a different fallback host for precedence test");

            // The runner supplies valid environment fallbacks, deliberately differing
            // from the header values above to prove header precedence.
            call(Map.of("sf-context-current-user", List.of("EnvironmentUser")), 200);
            check(connectionLog.get("hostSource").getAsString().equals("environment"), "host environment source");
            check(connectionLog.get("crdpHost").getAsString().equals(savedHost), "logged environment host");
            check(routes.equals(List.of("/v1/revealbulk")), "environment mode fallback");
            check(payloads.get(0).get("protection_policy_name").getAsString().equals("environment-policy"), "environment profile fallback");
            Map<String, List<String>> missingUser = headers("revealbulk");
            missingUser.remove("Sf-Context-Current-User");
            missingUser.put("sf-custom-current-user", List.of("must-not-be-used"));
            call(missingUser, 400);
            for (List<String> invalidUser : List.of(List.of(" "), List.of("one", "two"))) {
                Map<String, List<String>> invalid = headers("revealbulk");
                invalid.put("Sf-Context-Current-User", invalidUser);
                call(invalid, 400);
            }
            Map<String, List<String>> uppercaseUser = headers("revealbulk");
            uppercaseUser.put("Sf-Context-Current-User", List.of("  MWARNERTHALESGROUP  "));
            call(uppercaseUser, 200);
            for (JsonObject payload : payloads)
                check(payload.get("username").getAsString().equals("mwarnerthalesgroup"), "uppercase Snowflake user trimmed and lowercased");
            Locale previousLocale = Locale.getDefault();
            try {
                Locale.setDefault(Locale.forLanguageTag("tr-TR"));
                uppercaseUser.put("Sf-Context-Current-User", List.of("MIXEDUSER"));
                call(uppercaseUser, 200);
                check(payloads.get(0).get("username").getAsString().equals("mixeduser"), "username lowercase independent of server locale");
            } finally {
                Locale.setDefault(previousLocale);
            }
            System.out.println("PASS CURRENT_USER context, lowercase normalization, missing/blank/duplicate rejection");
            System.out.println("PASS flags, validation, mixed-case names and environment fallbacks");
        } finally {
            server.stop(0);
            fallbackServer.stop(0);
        }
    }

    static Map<String, List<String>> headers(String mode) {
        Map<String, List<String>> headers = new HashMap<>();
        if (mode.equals("revealbulk")) headers.put("Sf-Context-Current-User", List.of("CaseSensitiveUser"));
        headers.put("Sf-Custom-Crdpip", List.of("127.0.0.1"));
        headers.put("sf-custom-crdpport", List.of(Integer.toString(headerPort)));
        headers.put("sf-external-function-query-batch-id", List.of("test-query:1:0"));
        headers.put("sf-custom-mode", List.of(" " + mode.toUpperCase(Locale.ROOT) + " "));
        headers.put("sf-custom-datatype", List.of("CHAR"));
        headers.put("sf-custom-protection-profile", List.of("CaseSensitive\"Policy"));
        headers.put("sf-custom-keymetadatalocation", List.of("internal"));
        headers.put("sf-custom-showrevealinternalkey", List.of("yes"));
        headers.put("sf-custom-returnciphertextforuserwithnokeyaccess", List.of("no"));
        headers.put("sf-custom-usersetlookup", List.of("no"));
        headers.put("SF-CUSTOM-BATCHSIZE", List.of("2"));
        return headers;
    }

    static String call(Map<String, List<String>> headers, int expectedStatus) throws Exception {
        return call(headers, expectedStatus, "{\"data\":[[0,\"ABCD\"],[1,\"EFGH\"],[2,\"IJKL\"]]}");
    }

    static String call(Map<String, List<String>> headers, int expectedStatus, String requestBody) throws Exception {
        payloads.clear(); routes.clear();
        StringWriter output = new StringWriter();
        BufferedWriter writer = new BufferedWriter(output);
        int[] status = {200};
        HttpRequest request = (HttpRequest) Proxy.newProxyInstance(HttpRequest.class.getClassLoader(),
                new Class[]{HttpRequest.class}, (p, method, args) -> {
            if (method.getName().equals("getHeaders")) return headers;
            if (method.getName().equals("getReader")) return new BufferedReader(new StringReader(
                    requestBody));
            throw new UnsupportedOperationException(method.getName());
        });
        HttpResponse response = (HttpResponse) Proxy.newProxyInstance(HttpResponse.class.getClassLoader(),
                new Class[]{HttpResponse.class}, (p, method, args) -> {
            if (method.getName().equals("getWriter")) return writer;
            if (method.getName().equals("setStatusCode")) status[0] = (Integer) args[0];
            return null;
        });
        ByteArrayOutputStream captured = new ByteArrayOutputStream();
        PrintStream previousOutput = System.out;
        try {
            System.setOut(new PrintStream(captured));
            new ThalesGCPSnowCRDPBulkFPE().service(request, response);
        } finally {
            System.setOut(previousOutput);
        }
        connectionLog = null;
        for (String line : captured.toString(StandardCharsets.UTF_8).split("\\R")) {
            if (line.startsWith("{\"message\":\"CRDP connection target\"")) {
                connectionLog = JsonParser.parseString(line).getAsJsonObject();
            }
        }
        if (expectedStatus == 200) check(connectionLog != null, "connection log present");
        else check(connectionLog == null, "invalid target not logged as a connection");
        writer.flush();
        check(status[0] == expectedStatus, "HTTP status: " + output);
        if (expectedStatus == 400) check(payloads.isEmpty(), "invalid request must not call CRDP");
        return output.toString();
    }

    static void check(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
    }
}
